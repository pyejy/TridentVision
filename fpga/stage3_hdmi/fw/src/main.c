// ============================================================================
// main.c — TridentVision stage3_hdmi 固件（M5b 线 2 实时管线）
// 相对 M4D 的变化（M4D elf 已备份 fw/build/tv3h_fw_m4d.elf，供 134 点回归）：
//   1. 输入不再用预灌图：相机 bank 中心裁 480×480(x+80) + 5×5 均值池化
//      → 96×96 写引擎输入区(lane0/1/2=R/G/B uint8，lane3-15=0)
//   2. 实时循环：85 job（REARCH-v1：72 conv + 10 add + 2 ups + 1 pool）→ 后处理 → 画框，帧节率运行
//   3. bank 同步：轮询三 bank 帧尾字（614396B 偏移），变化=帧完成；
//      每次完成把最新 dets(×5+80) 戳进刚完成的 bank（=显示读的 bank），
//      相机 3 帧后覆盖旧框，每帧都有框、滞后=推理节率+≤1 相机帧
//   4. 帧率重叠：输入区仅 job0 读（REARCH prog_table 已核：仅 job0 in0=0），
//      job0 完成后立刻启动下一帧裁剪，分块插进 job1..138 等待环
//   5. 画框阈值 0.25（真实场景分数不会像合成图那么低）
//   6. fps 计数器 @0x8C300000：[0]=infer_cnt [1]=frame_cnt [2]=ndet [3]=shown
//      （JTAG 双采样计时，COM10 UART 掉线不依赖）
// ============================================================================
#include <stdint.h>
#include <stdlib.h>
#include "xil_printf.h"
#include "prog_table.h"
#include "lut_tables.h"

typedef int16_t i16;
typedef int32_t i32;
typedef int64_t i64;

#define CFG_BASE   0x44A00000u
// REARCH 移植：ROM_BLOB = 原始 sc 段（72×3072 u32，gen_stage3_assets_rearch.py 产物），
// 仅 DMA 回退逐字路径用；装载主路径 = rom_rle.bin @0x8A300000（85 字偏移表 + 流）。
#define ROM_BLOB   ((const volatile uint32_t*)0x8A200000u)
#define RLE_ADDR   0x8A300000u
#define DDR_MB     0x80000000u

#define REG(x)     (*(volatile uint32_t*)(CFG_BASE + (x)))
#define R_CTRL     REG(0x00)
#define R_CFG0     REG(0x04)
#define R_HW       REG(0x08)
#define R_HWO      REG(0x0C)
#define R_TILE     REG(0x10)
#define R_SH0      REG(0x14)
#define R_MULTY    REG(0x18)
#define R_FLAG     REG(0x1C)
#define R_SHAB     REG(0x20)
#define R_MULTA    REG(0x24)
#define R_MULTB    REG(0x28)
#define R_IN0      REG(0x2C)
#define R_IN1      REG(0x30)
#define R_WB       REG(0x34)
#define R_OUT      REG(0x38)
#define R_ROM_ADDR REG(0x3C)
#define R_ROM_DATA REG(0x40)
// P8-2：ROM DMA（engine_rom_dma，AXI-Lite @0x44A00100 段，顶层 AWADDR[8] demux）
#define RDMA_BASE_ 0x44A00100u
#define RDMA_SA    (*(volatile uint32_t*)(RDMA_BASE_ + 0x00u))  // 流起始 DDR 字节地址
#define RDMA_NW    (*(volatile uint32_t*)(RDMA_BASE_ + 0x04u))  // 流总字数
#define RDMA_RN    (*(volatile uint32_t*)(RDMA_BASE_ + 0x08u))  // rom_n 产出字数
#define RDMA_GO    (*(volatile uint32_t*)(RDMA_BASE_ + 0x0Cu))  // W bit0 启动；R bit0=busy bit1=err
#define RDMA_BASE  (*(volatile uint32_t*)(RDMA_BASE_ + 0x10u))  // cfg 写起始地址（=rom_base）
#define R_ATTN(i)  REG(0x5C + 4*(i))   // §17.1：attn_rom[0..8] 硅上回读（调试构建起）
#define R_CYC_MAC  REG(0x4C)   // Phase 1a: engine mac_valid 拍数（每 job start 自清）
#define R_CYC_TOT  REG(0x50)   // Phase 1a: engine start→done 总拍数

#define JOB_TIMEOUT_LOOPS  30000000u

// ---------------------------------------------------------------- M5b 相机 bank
#define CAM_W        640
#define CAM_H        480
#define CAM_BANK(n)  ((volatile uint16_t*)(0x8C000000u + (uint32_t)(n) * 0x100000u))
// 帧尾字（最后一行最后一个 32b 字）——g2d 行写顺序 0..479，尾字变化=帧完成
#define CAM_TAIL(n)  (*(volatile uint32_t*)(0x8C000000u + (uint32_t)(n) * 0x100000u + 614396u))
// fps/状态计数器（JTAG 双采样读）
#define SCRATCH      ((volatile uint32_t*)0x8C300000u)
// §34 自启修复：TF loader 状态寄存器（[31]done [25:22]state；state==9=S_FAIL_HOLD 终态）
#define TF_STAT      (*(volatile uint32_t*)0x44A00090u)
// REARCH：rom_rle 偏移表（@0x8A300000）在线标志：JTAG 烧板流 dow 灌入 / TF v3 镜像
// ROM 合并段载入后可用；首字=偏移表[0]=NJOBS(85)。缺席即响亮停转（每帧 ROM 装载全靠它）。
static int g_blob_ok = 0;
// Phase 1d：tick_acc 行计数累计时钟（69us/行 量级，差分免回卷；帧预算各段实测用）
static uint32_t tick_acc = 0, tick_prev_lc = 0;


// 每 job 等待环迭代计数表（139 字，JTAG dump 定位慢 job）
#define JOB_LOOPS    ((volatile uint32_t*)0x8C300100u)
// 每 job busy-cycle 表（Phase 1a 验证门④，JTAG dump 用）
#define JOB_MAC      ((volatile uint32_t*)0x8C300400u)
#define JOB_TOT      ((volatile uint32_t*)0x8C300600u)
// M5c GigE 调试总线（只读）：[25:17]=g2d 行计数 0..479（帧完成回卷，与画面内容无关的帧真值）
#define DBG48        (*(volatile uint32_t*)0x44A00048u)
#define DBG_LINE()   ((DBG48 >> 17) & 0x1FFu)

static uint32_t tail_seen[3];
static int      latest_bank = 0;     // 最近完成的 bank（显示正在读）
static int      dets_valid  = 0;
static uint32_t g_frame_cnt = 0;
static uint32_t g_infer_cnt = 0;
// 静态场景兜底状态（2026-07-24 遗留②修复）
static uint32_t wrap_prev_lc = 0;    // 上次观测的 g2d 行计数
static int      wrap_bank   = 2;     // 兜底推定的完成 bank（初值任意，尾字法首次命中即被校正相位）
static int      tail_hot    = 0;     // 本帧窗口内尾字法是否命中过（命中则兜底静默）

// ---------------------------------------------------------------- M5b 裁剪池化
#define IMG_N 96
static int crop_bank = 0, crop_oy = 0, crop_active = 0, crop_ox = 0;
static int s_crop_fetch = 0;   // P1-V2 遗留（PL 路径不用，留码）

// ---- P1-V2：AXI CDMA 驱动（简单模式，寄存器直写）+ AXI BRAM 暂存映射 ----
//   CDMA 配置段 0x44A10000（BD M04 口）；暂存 BRAM 0x40000000 起 64KB（BD M03 口）
//   对齐：SA/DA/BTT 全 8B 对齐（CDMA 无 DRE；968=121×8、3072=384×8、152=19×8 ✓）
//   ※ P3a 起被 pool_feed PL 直灌取代，通路留码不删（回滚/对照用）
#define CDMA_BASE   0x44A10000u
#define CDMA_SA     (*(volatile uint32_t*)(CDMA_BASE + 0x18u))
#define CDMA_DA     (*(volatile uint32_t*)(CDMA_BASE + 0x20u))
#define CDMA_BTT    (*(volatile uint32_t*)(CDMA_BASE + 0x28u))
#define CDMA_SR     (*(volatile uint32_t*)(CDMA_BASE + 0x04u))
#define STG_BASE    0x40000000u
#define STG_SRC     ((volatile uint16_t*)(STG_BASE))            // 5 行 × 484 u16（列 76..559）
#define STG_DST     ((volatile uint32_t*)(STG_BASE + 0x8000u))  // 96px × 32B 出行缓冲

static __attribute__((unused)) void cdma_xfer(uint32_t sa, uint32_t da, uint32_t btt)
{
    CDMA_SA = sa; CDMA_DA = da; CDMA_BTT = btt;   // 写 BTT 即启动（简单模式）
    while (!(CDMA_SR & 2u)) { }                    // 轮询 Idle（~5-35us/次，有界）
}

// ---- P3a：pool_feed PL 直灌（AXI-Lite 配置段 0x44A20000，BD M05 口） ----
//   语义与 V2 crop_step 逐位等价（accel/rtl/pool_feed.v，单测 9216 字×2 bank bit-exact）
#define PF_BASE     0x44A20000u
#define PF_CTRL     (*(volatile uint32_t*)(PF_BASE + 0x00u))   // W:bit0 start  R:bit0 busy bit1 done bit2 err
#define PF_BANK     (*(volatile uint32_t*)(PF_BASE + 0x04u))
#define PF_CAM_BASE (*(volatile uint32_t*)(PF_BASE + 0x08u))
#define PF_DST_BASE (*(volatile uint32_t*)(PF_BASE + 0x0Cu))
#define PF_STRIDE   (*(volatile uint32_t*)(PF_BASE + 0x10u))
#define PF_OY       (*(volatile uint32_t*)(PF_BASE + 0x14u))
#define PF_CYC      (*(volatile uint32_t*)(PF_BASE + 0x18u))   // busy 拍计数 @50M（P3a 计时探针）

static void crop_start(int b)
{
    crop_bank = b; crop_oy = 0; crop_ox = 0; s_crop_fetch = 0;
    PF_BANK = (uint32_t)b;
    PF_CTRL = 1u;                                   // start（done_sticky 自清，busy 拉起）
    crop_active = 1;
}

// P3a：PL 一次性整帧池化（单测下界 ~6.2ms@50M，GAP 气泡无关真实 MIG）。
// 断点续传语义自然保留：ck=1（等待环内）只查一次 done，未完即退下槽再查；
// ck=0（blocking/保险段）旋到完成。完成时把 PF_CYC 落 SCRATCH[13] 供 host 折算 ms。
static void crop_step(int ck)
{
    uint32_t c;
    if (!crop_active) return;
    c = PF_CTRL;
    if (c & 4u) {                                   // err_sticky：防挂死，退激活
        crop_active = 0; crop_oy = IMG_N;
        xil_printf("[PF] ERR sticky\r\n");
        return;
    }
    if ((c & 2u) || !(c & 1u)) {                    // done_sticky 或 busy 已落
        crop_oy = IMG_N; crop_active = 0;
        SCRATCH[31] = PF_CYC;                       // crop 段 PL 拍数（新老口径对比用；[13] 让位 snapshot tick）
    } else {
        crop_oy = (int)PF_OY;                       // 进度归因（SCRATCH[11] 保险量沿用）
    }
    (void)ck;
}

// ---- P3b：snap_pp PL 快照（AXI-Lite 配置段 0x44A28000，BD M06 口，⑤ 组合口径） ----
//   语义与 V2 pp_snapshot 的 CLS→sigmoid→g_zall 路径逐位等价
//   （accel/rtl/snap_pp.v，单测 GZ 7560 字 + AMAX 95 字全 bit-exact，GAP=0/2/3）
#define SN_BASE      0x44A28000u
#define SN_CTRL      (*(volatile uint32_t*)(SN_BASE + 0x00u))   // W:bit0 start  R:bit0 busy bit1 done bit2 err
#define SN_GZ_BASE   (*(volatile uint32_t*)(SN_BASE + 0x04u))
#define SN_AMAX_BASE (*(volatile uint32_t*)(SN_BASE + 0x08u))
#define SN_LUT_BASE  (*(volatile uint32_t*)(SN_BASE + 0x0Cu))
#define SN_CLS0_BASE (*(volatile uint32_t*)(SN_BASE + 0x10u))   // REARCH：RTL 默认=旧模型地址，必须下发
#define SN_CLS1_BASE (*(volatile uint32_t*)(SN_BASE + 0x14u))
#define SN_CLS2_BASE (*(volatile uint32_t*)(SN_BASE + 0x18u))
#define SN_CYC       (*(volatile uint32_t*)(SN_BASE + 0x1Cu))   // busy 拍计数 @50M（P3b 计时探针，JTAG 直读 0x44A2801C，不占 SCRATCH）

// P3c topk_pp：top-K 堆选择协处理器 @0x44A30000（accel/rtl/topk_pp.v，
//   单测 GAP=0/2/3 × RUN0/RUN1 全 300 字 bit-exact，cyc≈87.7K-89.1K≈1.75-1.78ms@50M 包络）。
//   输入：g_zall（P3b 已备）+ amseq（case2 qsort 后 anchor id 序，fw 写 189×i32+pad=760B）；
//   输出：s_top_ddr 300×{v,i}（2400B），fw memcpy 进 LMB s_top 后 case6 不变。
#define TK_BASE      0x44A30000u
#define TK_CTRL      (*(volatile uint32_t*)(TK_BASE + 0x00u))   // W:bit0 start  R:bit0 busy bit1 done bit2 err
#define TK_GZ_BASE   (*(volatile uint32_t*)(TK_BASE + 0x04u))
#define TK_AM_BASE   (*(volatile uint32_t*)(TK_BASE + 0x08u))
#define TK_TOP_BASE  (*(volatile uint32_t*)(TK_BASE + 0x0Cu))
#define TK_CYC       (*(volatile uint32_t*)(TK_BASE + 0x1Cu))   // busy 拍计数 @50M（JTAG 直读 0x44A3001C）

// P1-V2 fw 池化（留码不删，回滚/对照用）：源行 CDMA 取暂存 + fw 算术 + CDMA 出行
// 每次调用处理一个输出行（5 个源行 × 480 源列 → 96 像素），96 次完成一帧
// Phase 1d：源像素 u32 成对读（25 次 i16 → 15 次 u32，偶对齐覆盖取 5），数值逐位等价
// Phase 1d-B：ck=1（等待环内）断点续传——R_CTRL done 即退存 crop_ox，下槽续做，
//             crop 永不在 engine done 路径上挡 fw（crop 267ms → 全藏进 engine 等待）
// P1-V2：源行改 CDMA 突发取到 AXI BRAM 暂存（5 行×484 u16，列 76..559 含对齐余量），
//        池化算术/顺序/数值一行不改（仅 row 指针换暂存）；出行缓冲聚满 96px 后 CDMA 一次写出。
static __attribute__((unused)) void crop_step_v2(int ck)
{
    if (!crop_active) return;
    if (!s_crop_fetch) {                        // 本行 5 源行 CDMA 取入 STG_SRC（每行一次）
        volatile uint16_t* src = CAM_BANK(crop_bank);
        int by0 = crop_oy * 5;
        for (int dy = 0; dy < 5; dy++)
            cdma_xfer((uint32_t)&src[(by0 + dy) * CAM_W + 76],
                      STG_BASE + (uint32_t)dy * 968u, 968u);
        s_crop_fetch = 1;
    }
    for (int ox = crop_ox; ox < IMG_N; ox++) {
        if (ck && (ox & 15) == 15 && (R_CTRL & 1)) { crop_ox = ox + 1; return; }   // busy(R_CTRL&1=1) 时限量 16 像素即退——done 延迟有界 ≤0.45ms
        uint32_t sr = 0, sg = 0, sb = 0;
        int sx0 = 80 + ox * 5;                      // 中心裁偏移 x=80
        int sb0 = sx0 & ~1;                         // u32 偶对齐基址
        int skip = sx0 - sb0;                       // 0/1：丢弃前 skip 像素
        for (int dy = 0; dy < 5; dy++) {
            volatile uint32_t* row = (volatile uint32_t*)&STG_SRC[dy * 484 + (sb0 - 76)];
            uint32_t w0 = row[0], w1 = row[1], w2 = row[2];
            uint16_t px0 = (uint16_t)w0,        px1 = (uint16_t)(w0 >> 16);
            uint16_t px2 = (uint16_t)w1,        px3 = (uint16_t)(w1 >> 16);
            uint16_t px4 = (uint16_t)w2,        px5 = (uint16_t)(w2 >> 16);
            uint16_t pv[6]; pv[0]=px0; pv[1]=px1; pv[2]=px2; pv[3]=px3; pv[4]=px4; pv[5]=px5;
            for (int dx = 0; dx < 5; dx++) {
                uint16_t px = pv[skip + dx];
                sr += (px >> 11) & 31;
                sg += (px >> 5) & 63;
                sb += px & 31;
            }
        }
        // 5×5 均值（(sum+12)/25，与 PC 定点实验一致）→ 扩到 uint8
        uint32_t r5 = (sr + 12) / 25;
        uint32_t g6 = (sg + 12) / 25;
        uint32_t b5 = (sb + 12) / 25;
        uint32_t r8 = (r5 << 3) | (r5 >> 2);
        uint32_t g8 = (g6 << 2) | (g6 >> 4);
        uint32_t b8 = (b5 << 3) | (b5 >> 2);
        // 写出行缓冲：每像素 256b 字，lane0/1/2 = R/G/B (i16)，lane3-15 = 0；行末 CDMA 整行出
        volatile uint32_t* dst = &STG_DST[ox * 8];
        dst[0] = r8 | (g8 << 16);
        dst[1] = b8;
        dst[2] = 0; dst[3] = 0; dst[4] = 0; dst[5] = 0; dst[6] = 0; dst[7] = 0;
    }
    crop_ox = 0;
    cdma_xfer(STG_BASE + 0x8000u, (uint32_t)(DDR_MB + (uint32_t)(crop_oy * IMG_N) * 32u), 3072u);   // 本行出 → 引擎输入区
    s_crop_fetch = 0;
    if (++crop_oy >= IMG_N) crop_active = 0;
}

// ---------------------------------------------------------------- M5b 画框
static inline void cam_pixel(int b, int x, int y, uint16_t v) {
    if ((unsigned)x < CAM_W && (unsigned)y < CAM_H)
        CAM_BANK(b)[y * CAM_W + x] = v;
}
static void cam_rect(int b, int x1, int y1, int x2, int y2, uint16_t v) {
    // §34 自启修复④：坐标 clamp——残留/异常 dets 的 (int) 溢出 INT_MAX 曾致 20 亿次空转假死；
    // cam_pixel 本有边界拒绝（不写内存），但环本身必须先收敛。clamp 后反向即弃。
    if (x1 < 0) x1 = 0;  if (x2 >= CAM_W) x2 = CAM_W - 1;
    if (y1 < 0) y1 = 0;  if (y2 >= CAM_H) y2 = CAM_H - 1;
    if (x2 < x1 || y2 < y1) return;
    for (int x = x1; x <= x2; x++) { cam_pixel(b, x, y1, v); cam_pixel(b, x, y2, v); }
    for (int y = y1; y <= y2; y++) { cam_pixel(b, x1, y, v); cam_pixel(b, x2, y, v); }
}

// ---------------------------------------------------------------- P4 FPS 数字上屏（MB 写相机 bank 左缘，x<80 不入推理输入窗 [80,560)）
// 5x7 字体行主序，bit0=最左列；字形序：0=F 1=P 2=S 3=: 4..13=数字0..9
static const uint8_t FPS_FONT[14][7] = {
    {0x1F,0x01,0x01,0x0F,0x01,0x01,0x01},   // F
    {0x0F,0x11,0x11,0x0F,0x01,0x01,0x01},   // P
    {0x1E,0x01,0x01,0x0E,0x10,0x10,0x0F},   // S
    {0x00,0x04,0x00,0x00,0x04,0x00,0x00},   // :
    {0x0E,0x11,0x13,0x15,0x19,0x11,0x0E},   // 0
    {0x04,0x06,0x04,0x04,0x04,0x04,0x0E},   // 1
    {0x0E,0x11,0x10,0x08,0x04,0x02,0x1F},   // 2
    {0x1F,0x08,0x04,0x08,0x10,0x11,0x0E},   // 3
    {0x08,0x0C,0x0A,0x09,0x1F,0x08,0x08},   // 4
    {0x1F,0x01,0x0F,0x10,0x10,0x11,0x0E},   // 5
    {0x0C,0x02,0x01,0x0F,0x11,0x11,0x0E},   // 6
    {0x1F,0x10,0x08,0x04,0x02,0x02,0x02},   // 7
    {0x0E,0x11,0x11,0x0E,0x11,0x11,0x0E},   // 8
    {0x0E,0x11,0x11,0x1E,0x10,0x08,0x06},   // 9
};
#define FPS_WIN_TICKS 7424u        // 板上实测 tick_acc = 7424 行/s（_calib.tcl 10s 双采样）
static uint32_t s_fps_cnt = 0, s_fps_show = 0, s_fps_win0 = 0;
static void stamp_fps(int b)
{
    // 黑底衬（x4..79, y4..21）提高可读性；x<80 全在推理输入窗外
    for (int y = 4; y <= 21; y++)
        for (int x = 4; x <= 79; x++) cam_pixel(b, x, y, 0x0000);
    uint8_t idx[6] = {0, 1, 2, 3, (uint8_t)(4 + (s_fps_show / 10) % 10), (uint8_t)(4 + s_fps_show % 10)};
    for (int gi = 0; gi < 6; gi++) {
        int gx = 6 + gi * 12;               // 每字形 5 列 ×2 + 间距 2
        const uint8_t* gl = FPS_FONT[idx[gi]];
        for (int r = 0; r < 7; r++)
            for (int c = 0; c < 5; c++)
                if (gl[r] & (1u << c)) {
                    int px = gx + c * 2, py = 6 + r * 2;
                    cam_pixel(b, px,     py,     0xFFFF);
                    cam_pixel(b, px + 1, py,     0xFFFF);
                    cam_pixel(b, px,     py + 1, 0xFFFF);
                    cam_pixel(b, px + 1, py + 1, 0xFFFF);
                }
    }
}


// ---------------------------------------------------------------- 后处理（移植 detect_fwd，同 M4D）
static inline i64 shr(i64 a, int sh) {
    if (sh <= 0) return a << (-sh);
    return (a + ((i64)1 << (sh - 1))) >> sh;
}
// Phase 1d-B：i16×27bit 精确乘（两次 32 位硬件乘合成 64 位，逐位等于 (i64)x*M；
// 实验实证 __muldi3 是 snapshot 267ms 罪魁）。|x*lo|≤32768×65535<2^31 安全。
static inline i64 mul_i16_m27(i16 x, i32 M) {
    i32 hi = M >> 16, lo = M & 0xFFFF;
    return ((i64)(x * hi) << 16) + (i64)(x * lo);
}
static inline i32 sigmoid_z(i32 x412) {
    i64 off = (i64)x412 + 32768;
    if (off < 0) off = 0; if (off > 65535) off = 65535;
    i32 idx = (i32)(off >> 11), frac = (i32)(off & 2047);
    // frac≤2047、SIG_DY≤8025 → 乘积<2^25，uint32 精确等价原 (i64) 式
    return SIG_Y[idx] + (i32)(((uint32_t)frac * (uint32_t)SIG_DY[idx]) >> 11);
}

// ---- REARCH-v1 头部地址（training/export/sim_net/points.hex 末 18 点解析值，256b 字地址） ----
//   P3=12×12 / P4=6×6 / P5=3×3；box=one2one_cv2.{s}.2（C=4），cls=one2one_cv3.{s}.2（C=80）
static const uint32_t BOX_BASE[3] = {0x10cc8a, 0x10d97a, 0x10dcb6};
static const uint32_t CLS_BASE[3] = {0x10d61a, 0x10dbde, 0x10dd4f};
static const int      F_H[3] = {12, 6, 3};
static const int      F_W[3] = {12, 6, 3};
// REARCH export_report.json sig 段（multL/shiftL = synth(s_cls×4096)，logit→Q4.12）
static const i32      SIG_MULTL[3] = {102421326, 98831104, 119312713};
static const int      SIG_SHIFTL[3] = {25, 25, 26};
// §16.4 LUT 刀：3×64K i32 sigmoid 全表 @DDR 0x8A100000-0x8A1C0000（[s*65536 + (v+32768)]，v∈i16 全域；
// boot 用 1d-F/G 同一表达式现算填充+抽样自检 → 构造性 bit-exact；已核地址空闲：blob/rom3 之下、相机 bank/.ddrbss 之外）
#define SIGLUT       ((volatile i32*)0x8A100000u)
static const float    SIG_SBOX[3] = {0.00016527887222644419f, 0.00011229514348065627f, 4.872034949917569e-05f};   // REARCH s_box（export_report.json）
// P8-A4：BOX sigmoid 换算 float 软乘 → 整数位精确乘（MB 无 FPU）。
//   fmul_u16_bits(v,M,E) 与 (float)(i16)v * SIG_SBOX[i] 的 IEEE754 位逐位一致
//   （最近偶舍入；REARCH 三分解已逐位复核：M×2^(E-23)==float32(s_box)）。
//   常量拆解：SIG_SBOX[i] = SIG_M[i] × 2^(SIG_E[i]-23)，M ∈ [2^23,2^24)。
static const uint32_t SIG_M[3] = {11357878u, 15433727u, 13392148u};   // 尾数（含隐 1）REARCH
static const int      SIG_E[3] = {-13, -14, -15};                     // 阶码（未偏置）REARCH
static inline uint32_t fmul_u16_bits(i16 v, uint32_t M, int E)
{
    uint32_t s = 0, av;
    if (v < 0) { s = 1u; av = (uint32_t)(-(int32_t)v); } else av = (uint32_t)v;
    if (av == 0) return 0u;                     // 0×c = +0.0f
    uint64_t p = (uint64_t)av * M;              // < 2^16 × 2^24 = 2^40
    // msb = floor(log2(p)) ∈ [23,39]：t = p>>24 ∈ [1,65535]，4 级二分（MB 无 CLZ/桶移，避免 libcall）
    uint32_t t = (uint32_t)(p >> 24);
    int m = 0;
    if (t & 0xFF00u) { m += 8; t >>= 8; }
    if (t & 0x00F0u) { m += 4; t >>= 4; }
    if (t & 0x000Cu) { m += 2; t >>= 2; }
    if (t & 0x0002u) { m += 1; }
    int msb = 24 + m;
    // 24 位尾数 + 最近偶舍入
    int sh = msb - 23;
    uint32_t m24;
    if (sh > 0) {
        m24 = (uint32_t)(p >> sh);
        uint64_t rem  = p & ((1ull << sh) - 1u);
        uint64_t half = 1ull << (sh - 1);
        if (rem > half || (rem == half && (m24 & 1u))) {
            if (++m24 >> 24) { m24 >>= 1; msb++; }   // 舍入进位溢出再归一
        }
    } else m24 = (uint32_t)p;                   // msb==23：p 恰为 24 位，无舍入
    uint32_t ef = (uint32_t)(msb + E - 23 + 127);
    return (s << 31) | (ef << 23) | (m24 & 0x7FFFFFu);
}
static inline float u2f(uint32_t b) { union { uint32_t u; float f; } x; x.u = b; return x.f; }

#define M_ANCH 189
#define MAX_DET 300
typedef struct { float x1, y1, x2, y2, score; int cls; } Det;
typedef struct { i32 v; uint32_t i; } SortEnt;

static i32   g_zall[80 * M_ANCH] __attribute__((aligned(64)));   // P3b：snap_pp PL 直写，须 64B 对齐（突发构造性对齐；.ddrbss 仅 g_zall 起 +8B padding，下方 g_boxes/g_flat 等契约符号不动）
static float g_boxes[M_ANCH * 4];
static float g_anch[M_ANCH * 2];
static float g_strd[M_ANCH];
static SortEnt g_am[M_ANCH];
static SortEnt g_flat[M_ANCH * 80] __attribute__((used));   // Phase 1c-1：used 防编译器折叠+lscript KEEP 防 gc——.ddrbss 布局=JTAG 硬编码契约
static Det   g_dets[MAX_DET];
static int   g_ndet = 0;

// P3c：PL 协处理器交换缓冲（.p3c 段排 .ddrbss 之后，不动 JTAG 契约布局；全 aligned(64)）
static i32     g_amax_buf[190] __attribute__((section(".p3c"), aligned(64)));  // snap_pp amax 写出 189×i32（756B，末拍 WSTRB=0x0F 只写低半）
static i32     g_amseq_buf[190] __attribute__((section(".p3c"), aligned(64))); // topk_pp 遍历序输入 189×i32 + 1 pad（760B=95 拍）
static SortEnt s_top_ddr[MAX_DET] __attribute__((section(".p3c"), aligned(64))); // topk_pp s_top 写出 300×8B（2400B，2 突发 256+44）

static inline i16 rd_act(uint32_t base, int c, int y, int x, int H, int W) {
    uint32_t word = base + (uint32_t)(c >> 4) * H * W + y * W + x;
    return *(volatile i16*)(DDR_MB + word * 32 + (c & 15) * 2);
}

// ---- Phase 1c-1：top-K 堆选择辅助（严格全序与 cmp_ent 一致 → 输出逐位相同） ----
static SortEnt s_top[MAX_DET];          // LMB .bss 2.4KB（s_ 前缀，不碰 .ddrbss 契约）
static uint32_t s_cnt_rep = 0, s_cnt_sift = 0, s_cnt_amupd = 0;   // 归因计数器（只增计数，不改语义）
static inline int ent_worse(SortEnt a, SortEnt b) {   // a 比 b 差？（v 小；同 v i 大）
    return (a.v < b.v) || (a.v == b.v && a.i > b.i);
}
static void ent_sift_down(SortEnt* h, int i, int n) { // 小顶堆：堆顶=当前 top-K 最差者
    for (;;) {
        int l = i * 2 + 1, r = l + 1, m = i;
        if (l < n && ent_worse(h[l], h[m])) m = l;
        if (r < n && ent_worse(h[r], h[m])) m = r;
        if (m == i) return;
        s_cnt_sift++;               // 归因：堆化下沉级数
        SortEnt t = h[i]; h[i] = h[m]; h[m] = t;
        i = m;
    }
}

static int cmp_ent(const void* a, const void* b) {
    i32 d = ((const SortEnt*)b)->v - ((const SortEnt*)a)->v;
    if (d) return (d > 0) ? 1 : -1;
    return (((const SortEnt*)a)->i > ((const SortEnt*)b)->i) ? 1 : -1;
}

// ---- OPT-③-v2：可切块增量堆排序（替代 libc qsort——后者原子不可切，藏不进 job 窗） ----
//   cmp_ent 为严格全序（v 降序、i 升序，i 唯一）⇒ 任意正确排序输出唯一 ⇒ 与 qsort 逐位相同。
//   小顶堆（ent_worse 语义，堆顶=最差）：pop 段弹最差者填尾 ⇒ 数组终态=cmp_ent 升序（best first）。
static SortEnt *s_hs_a;
static int  s_hs_n, s_hs_i, s_hs_m;     // 元素数 / build 游标(n/2-1→-1) / pop 堆大小(n→1)
static uint32_t s_hs_sift_save;         // 归因口径保持：排序 sift 不进 SCRATCH[28]
#define PPQ_HS_B 8                      // build 每步 sift 数
#define PPQ_HS_P 8                      // pop 每步弹出数（189≈36 步；300≈38+12 步）
static void hs_begin(SortEnt* a, int n)
{
    s_hs_a = a; s_hs_n = n; s_hs_i = n / 2 - 1; s_hs_m = n;
    s_hs_sift_save = s_cnt_sift;
}
static int hs_step(void)                // 返回 1=排序完成（每步工作量 ≤ PPQ_HS_*）
{
    if (s_hs_i >= 0) {                  // build-heap 段
        for (int q = 0; q < PPQ_HS_B && s_hs_i >= 0; q++, s_hs_i--)
            ent_sift_down(s_hs_a, s_hs_i, s_hs_n);
        return 0;
    }
    for (int q = 0; q < PPQ_HS_P && s_hs_m > 1; q++) {   // pop 段：弹最差者→填尾
        s_hs_m--;
        SortEnt t = s_hs_a[0]; s_hs_a[0] = s_hs_a[s_hs_m]; s_hs_a[s_hs_m] = t;
        ent_sift_down(s_hs_a, 0, s_hs_m);
    }
    if (s_hs_m > 1) return 0;
    s_cnt_sift = s_hs_sift_save;        // 还原归因计数
    return 1;
}

// 前向声明：帧完成服务（后处理长循环里也插桩防框闪烁）
static void service_display(void);

// Phase 1d-A：LMB 中转缓冲（s_ 前缀留 LMB，不碰 .ddrbss 契约）——单 g 段 16 通道
static i16 s_cls16[16 * M_ANCH];    // 6KB：当前 g 段的 cls i16（[c][a] 行内连续）

// Phase 1c-B：后处理拆分——snapshot 串行（激活快照，输入区/激活区稳定窗口=stage 250-252，
// P3b：snap_pp PL 接管 CLS→sigmoid→g_zall 路径（bit0 旁路语义保留；V2 fw 版留码不删见下）。
//   分工：PL 自取 CLS+DDR-LUT 直写 g_zall（单测 ~2.6ms@GAP2 包络）；BOX（189 字 float 换算）
//   留 MB 与 PL 并行（数据无重叠：PL 不碰 BOX/g_boxes，MB 不碰 CLS/LUT）。
//   tick 归因标记保序：10=入口 11=BOX 段末 12=PL 段末 13=末（原 [11+i] 尺度末语义让位）。
static void pp_snapshot(void)
{
    SCRATCH[10] = tick_acc;
    if (SCRATCH[7] & 1) { for (int i = 0; i < 3; i++) SCRATCH[11 + i] = tick_acc; return; }   // bisect bit0 旁路（保留）

    SN_GZ_BASE   = (uint32_t)g_zall;   // PL 写侧基址（aligned(64)）；LUT 基址用 RTL 默认（0x8A100000 与 SIGLUT 一致已核）
    SN_AMAX_BASE = (uint32_t)g_amax_buf;   // P3c：启用 amax 预聚合写出（189×i32，供 pp_finish case1；两路写出互不影响已单测）
    // REARCH：CLS 三尺度基址下发（字节地址 = DDR_MB + 字地址×32；RTL 编译期默认是旧模型地址）
    SN_CLS0_BASE = DDR_MB + CLS_BASE[0] * 32u;
    SN_CLS1_BASE = DDR_MB + CLS_BASE[1] * 32u;
    SN_CLS2_BASE = DDR_MB + CLS_BASE[2] * 32u;
    SN_CTRL = 1u;                      // start（done_sticky 自清，busy 拉起）
    {   // P3b 板上诊断（一次性）：写后立即回读，实证 MB→SNAPCFG 写/读通路
        static int sn_dbg = 0;
        if (!sn_dbg) { sn_dbg = 1;
            xil_printf("[SNDBG] wr_gz=%08x rb_gz=%08x rb_ctrl=%08x\r\n",
                       (uint32_t)g_zall, SN_GZ_BASE, SN_CTRL);
        }
    }

    // 与 PL 并行：BOX 三尺度 n 字连续读即换算（service_display 插桩防框闪烁）
    uint32_t m_off = 0;
    for (int i = 0; i < 3; i++) {
        SCRATCH[4] = 250 + i;   // 阶段探针（inject_score 停准窗口 [250,258] 契约，P3b 漏补致闸门超时后恢复）
        int n = F_H[i] * F_W[i];
        for (int a = 0; a < n; a++) {
            volatile uint32_t* bp = (volatile uint32_t*)(DDR_MB + (BOX_BASE[i] + (uint32_t)a) * 32u);
            uint32_t b0 = bp[0], b1 = bp[1];
            g_boxes[(m_off + a) * 4 + 0] = u2f(fmul_u16_bits((i16)(b0 & 0xFFFFu), SIG_M[i], SIG_E[i]));   // P8-A4：位精确整数乘，替代软浮点
            g_boxes[(m_off + a) * 4 + 1] = u2f(fmul_u16_bits((i16)(b0 >> 16),      SIG_M[i], SIG_E[i]));
            g_boxes[(m_off + a) * 4 + 2] = u2f(fmul_u16_bits((i16)(b1 & 0xFFFFu), SIG_M[i], SIG_E[i]));
            g_boxes[(m_off + a) * 4 + 3] = u2f(fmul_u16_bits((i16)(b1 >> 16),      SIG_M[i], SIG_E[i]));
        }
        service_display();
        m_off += n;
    }
    SCRATCH[11] = tick_acc;            // BOX 段末

    // 轮询 PL done（err 防挂死：打印退等，四帧闸门兜底 g_zall bit-exact）
    static uint32_t sn_err_c = 0;
    for (;;) {
        uint32_t c = SN_CTRL;
        if (c & 4u) { if (sn_err_c != c) { sn_err_c = c; xil_printf("[SN] ERR sticky c=%08x\r\n", c); } break; }
        if ((c & 2u) || !(c & 1u)) break;    // done_sticky 或 busy 已落
        service_display();
    }
    SCRATCH[12] = tick_acc;            // PL 段末
    SCRATCH[13] = tick_acc;            // snapshot 末 tick（契约保留）
}

// Phase 1c-B：后处理拆分——snapshot 串行（激活快照，输入区/激活区稳定窗口=stage 250-252，
// 与 inject 契约一致），finish 推迟到下一帧 jobs 等待环（MB-local 数据，stage 260-262，尾 259）
// Phase 1d-A：读写全连续化（实验实证 snapshot 593ms 的瓶颈是 MIG 跳访问争用，非事务数）：
//   BOX n 字连续读即换算；CLS 按 g 段 n 字连续读 → LMB 6KB → 该 16 通道 sigmoid 行内连续写。
//   读地址/数值与 rd_act 逐位等价，g_zall/g_boxes 填充终值不变。
// P3b：留码不删（回滚/对照用），PL 版见上 pp_snapshot。
static __attribute__((unused)) void pp_snapshot_v2(void)
{
    SCRATCH[10] = tick_acc;
    if (SCRATCH[7] & 1) { for (int i = 0; i < 3; i++) SCRATCH[11 + i] = tick_acc; return; }   // bisect bit0           // Phase 1d：snapshot 入口 tick
    uint32_t m_off = 0;
    for (int i = 0; i < 3; i++) {
        SCRATCH[4] = 250 + i;   // 阶段探针：读激活+sigmoid 尺度 i
        int n = F_H[i] * F_W[i];
        // ① BOX：n 字地址连续读，即读即换算（g_boxes 4 连续写）
        for (int a = 0; a < n; a++) {
            volatile uint32_t* bp = (volatile uint32_t*)(DDR_MB + (BOX_BASE[i] + (uint32_t)a) * 32u);
            uint32_t b0 = bp[0], b1 = bp[1];
            g_boxes[(m_off + a) * 4 + 0] = (i16)(b0 & 0xFFFFu) * SIG_SBOX[i];
            g_boxes[(m_off + a) * 4 + 1] = (i16)(b0 >> 16)      * SIG_SBOX[i];
            g_boxes[(m_off + a) * 4 + 2] = (i16)(b1 & 0xFFFFu) * SIG_SBOX[i];
            g_boxes[(m_off + a) * 4 + 3] = (i16)(b1 >> 16)      * SIG_SBOX[i];
        }
        service_display();
        // ②③ CLS 按 g 段：n 字连续读 → LMB，再 sigmoid 按 anchor 80 通道连续写 g_zall（C1 [a][c]）
        for (int g = 0; g < 5; g++) {          // 80 通道 = 5 字 × 16 lane
            for (int a = 0; a < n; a++) {
                volatile uint32_t* cp = (volatile uint32_t*)(DDR_MB + (CLS_BASE[i] + (uint32_t)g * n + a) * 32u);
                for (int q = 0; q < 8; q++) {
                    uint32_t w = cp[q];
                    s_cls16[(q * 2)     * M_ANCH + a] = (i16)(w & 0xFFFFu);
                    s_cls16[(q * 2 + 1) * M_ANCH + a] = (i16)(w >> 16);
                }
            }
            if (!(SCRATCH[7] & 128)) {   // bisect bit7：只读不算不写
            // §16.4 LUT 刀：sigmoid 现算（1d-F/G 常量特化，~5.7µs/元素）→ 访 DDR-LUT（0.69µs，×8.2）；
            // LUT 逐点=旧表达式终值（boot 现算填充，见 main），元素算术零改动；bit8 提到环外
            const int no_wr = SCRATCH[7] & 256;   // bisect bit8 提到环外（原逐元素 volatile 读 AXI）
#define SIG_BLOCK(SI) \
            for (int a = 0; a < n; a++) { \
                for (int l = 0; l < 16; l++) { \
                    int c = g * 16 + l; \
                    i16 v = s_cls16[l * M_ANCH + a]; \
                    if (!no_wr) g_zall[(m_off + a) * 80 + c] = SIGLUT[(SI) * 65536 + (v + 32768)]; \
                    else        SCRATCH[6] = (uint32_t)SIGLUT[(SI) * 65536 + (v + 32768)]; \
                } \
            }   /* C1：[a][c] 转置+a 外环交换——写侧保持 320B 顺序突发；读侧改 LUT 随机访（0.69µs 已在微基准表内） */
            if (i == 0)      { SIG_BLOCK(0) }
            else if (i == 1) { SIG_BLOCK(1) }
            else             { SIG_BLOCK(2) }
#undef SIG_BLOCK
            }
            service_display();
        }
        SCRATCH[11 + i] = tick_acc;   // 尺度 i 末 tick
        m_off += n;
    }
    SCRATCH[13] = tick_acc;           // snapshot 末 tick
}

// Phase P0-E：finish 状态机切块——照 crop_step 先例插进 jobs 等待环（算术/数据/顺序一行不改，仅调度切分）
//   状态：0=入口+anchor表 1=amax 2=qsort(g_am) 3=堆填充 4=heapify 5=主循环 6=qsort+dets 构建(原子,防 stamp 撕裂) 7=done
//   可见成本目标 ~160→~5ms；bit-exact 100%（同指令序列）；保险=快照前 while 强制收尾（语义同原 main.c:598）
#define PPQ_AMAX 1                      // amax 每步 anchor 数（量子÷8：4→1）
#define PPQ_FILL 16                     // 堆填充每步条数（64→16）
#define PPQ_HPY  8                      // heapify 每步 sift 数（32→8）
#define PPQ_MAIN 32                     // 主循环每步迭代数（256→32，量子~0.18ms）
static int  s_pp_st = 7;                // 7=done 初始（③-v2 新增 8=topk_pp 轮询态）
static int  s_pp_i, s_pp_ai, s_pp_ci;
static uint32_t s_pp_ami;
static int  s_pp_k2, s_pp_nf;
static int  s_pp_sub;                   // ③-v2：case2/case6 子状态（0=入口 1=排序中 2=dets 构建）
static int  s_dets_rebuild = 0;         // ③-v2：dets 切块构建期 stamp_dets 防撕裂（构建完清位）
#define PPQ_DET  25                     // ③-v2：dets 构建每步条数（300≈12 步）
static int  s_pp_pending;               // 前置声明（定义在 job 流段，=0 初始化）
static uint32_t s_pp_steps = 0;         // P0-E 诊断：本帧 finish 已执行的 step 调用数

// ---------------------------------------------------------------- P1 §16.1 MIG 读速微基准（BENCH 版专用，量产版 #define BENCH 0）
#define BENCH 0
#ifdef BENCH
static uint32_t s_bench_sink;
#define BENCH_NW 15120          // = g_zall 字数（60KB 实测区）
static void bench_pat(const char* tag, volatile uint32_t* base, int n_w, int stride, int reps)
{
    uint32_t acc = 0;
    xil_printf("B<%s\r\n", tag);
    for (int r = 0; r < reps; r++) {
        volatile uint32_t* q = base;
        for (int i = 0; i < n_w; i += stride) { acc += *q; q += stride; }
    }
    s_bench_sink = acc;
    xil_printf("E>%s\r\n", tag);
}
static void bench_pat4(const char* tag, volatile uint32_t* base, int n_w, int reps)
{   // 4 路独立流（MLP 检验：MB 是否多 outstanding）
    uint32_t a0 = 0, a1 = 0, a2 = 0, a3 = 0;
    xil_printf("B<%s\r\n", tag);
    for (int r = 0; r < reps; r++) {
        volatile uint32_t *q0 = base, *q1 = base + n_w / 4, *q2 = base + n_w / 2, *q3 = base + n_w * 3 / 4;
        for (int i = 0; i < n_w / 4; i++) { a0 += *q0++; a1 += *q1++; a2 += *q2++; a3 += *q3++; }
    }
    s_bench_sink = a0 + a1 + a2 + a3;
    xil_printf("E>%s\r\n", tag);
}
static void bench_wr(const char* tag, volatile uint32_t* base, int n_w, int stride, int reps)
{
    xil_printf("B<%s\r\n", tag);
    for (int r = 0; r < reps; r++) {
        volatile uint32_t* q = base;
        for (int i = 0; i < n_w; i += stride) { *q = (uint32_t)i; q += stride; }
    }
    xil_printf("E>%s\r\n", tag);
}
static void bench_copy(const char* tag, volatile uint32_t* dst, volatile uint32_t* src, int n_w, int reps)
{
    xil_printf("B<%s\r\n", tag);
    for (int r = 0; r < reps; r++)
        for (int i = 0; i < n_w; i++) dst[i] = src[i];
    xil_printf("E>%s\r\n", tag);
}
static void membench(void)
{
    volatile uint32_t* gz = (volatile uint32_t*)g_zall;   // boot 期写入安全（首帧快照覆写）
    xil_printf("BENCHv1 start\r\n");
    xil_printf("B<calib\r\n");
    {   uint32_t acc = 0;
        for (int i = 0; i < 1000000; i++) acc += (uint32_t)i;
        s_bench_sink = acc; }
    xil_printf("E>calib\r\n");
    bench_pat("rd_seq_s1",  gz, BENCH_NW, 1, 3);      // 45,360 读
    bench_pat4("rd_seq4",   gz, BENCH_NW, 12);        // 4 路独立，同总量
    bench_pat("rd_s2",      gz, BENCH_NW, 2, 6);
    bench_pat("rd_s4",      gz, BENCH_NW, 4, 12);
    bench_pat("rd_s8",      gz, BENCH_NW, 8, 24);     // 32B = 1 AXI beat 宽度
    bench_pat("rd_s16",     gz, BENCH_NW, 16, 48);
    bench_pat("rd_s32",     gz, BENCH_NW, 32, 96);    // 128B
    bench_pat("rd_s80",     gz, BENCH_NW, 80, 240);   // 320B = [a][c] anchor 距
    bench_pat("rd_s189",    gz, BENCH_NW, 189, 567);  // 756B = 旧 [c][a] 跳距
    bench_pat("rd_s320",    gz, BENCH_NW, 320, 957);  // 1280B = 相机行距
    bench_pat("rd_cam_s1",  (volatile uint32_t*)0x8C000000u, BENCH_NW, 1, 3);   // 相机 bank 区对照
    bench_wr ("wr_seq_s1",  gz, BENCH_NW, 1, 3);
    bench_wr ("wr_s80",     gz, BENCH_NW, 80, 240);
    bench_copy("copy_seq",  gz + 7560, gz, 7560, 6);  // 45,360 对（读+写）
    bench_pat("rd_lmb",     (volatile uint32_t*)s_cls16, 1512, 1, 660);   // LMB 对照 ~100 万读
    xil_printf("BENCHv1 done\r\n");
}
#endif

static void pp_finish_step(void)
{
    s_pp_steps++;
    switch (s_pp_st) {
    case 0: {
        if (SCRATCH[7] & 2) { SCRATCH[15] = tick_acc; SCRATCH[18] = tick_acc; s_pp_st = 7; s_pp_pending = 0; return; }   // bisect bit1
        SCRATCH[15] = tick_acc;           // Phase 1d：finish 入口 tick
        SCRATCH[4] = 260;           // 阶段探针：anchor 表构建（jobs 重叠段起点）
        uint32_t off = 0;
        for (int i = 0; i < 3; i++) {
            int st = 8 << i;
            for (int y = 0; y < F_H[i]; y++)
                for (int x = 0; x < F_W[i]; x++) {
                    g_anch[(off + y * F_W[i] + x) * 2]     = x + 0.5f;
                    g_anch[(off + y * F_W[i] + x) * 2 + 1] = y + 0.5f;
                    g_strd[off + y * F_W[i] + x]           = (float)st;
                }
            off += F_H[i] * F_W[i];
        }
        int k = M_ANCH < MAX_DET ? M_ANCH : MAX_DET;
        s_pp_k2 = k * 80 < MAX_DET ? k * 80 : MAX_DET;
        s_pp_nf = k * 80;
        s_pp_i = 0; s_pp_sub = 0;
        s_pp_st = 1;
        break;
    }
    case 1: {                       // P3c：amax 由 snap_pp 预聚合（pp_snapshot 同帧写出 189×i32，与
        SCRATCH[4] = 260;           //   旧 fw 逐通道 max 逐位同值——S_LUT 收拍 $signed 比较，非截断）。
        for (s_pp_i = 0; s_pp_i < M_ANCH; s_pp_i++) {   // 原子读回组 g_am（189 字，~µs 级无需切块）
            g_am[s_pp_i].v = g_amax_buf[s_pp_i];
            g_am[s_pp_i].i = (uint32_t)s_pp_i;
        }
        s_pp_st = 2;                // s_cnt_amupd 归因停更（PL 侧无计数语义），SCRATCH[29] 出 0
        break;
    }
    case 2:                             // ③-v2：libc qsort(189) → 可切块堆排序（同全序 ⇒ 逐位相同）
        if (s_pp_sub == 0) { hs_begin(g_am, M_ANCH); s_pp_sub = 1; break; }
        if (hs_step()) {
            s_pp_i = 0; s_pp_ai = 0; s_pp_ci = 0; s_pp_ami = g_am[0].i;
            s_pp_sub = 0;
            s_pp_st = 3;
        }
        break;
    case 3: {                       // P3c：topk_pp PL 接管 case3-5（填堆+heapify+主循环，遍历序=case2 产物）
        SCRATCH[4] = 261;           // 阶段探针：top-K 堆选择（inject 窗口 [250,258] 不含 261 ✓）
        for (int q = 0; q < M_ANCH; q++) g_amseq_buf[q] = (i32)g_am[q].i;   // amseq：rank→anchor id
        g_amseq_buf[M_ANCH] = 0;    // 末拍高半 pad（95 拍 760B 构造性对齐）
        TK_GZ_BASE  = (uint32_t)g_zall;
        TK_AM_BASE  = (uint32_t)g_amseq_buf;
        TK_TOP_BASE = (uint32_t)s_top_ddr;
        TK_CTRL = 1u;               // start（done_sticky 自清）
        s_pp_st = 8;                // ③-v2：忙等拆出——转 case8 非阻塞轮询（case4/5 留码不变）
        break;
    }
    case 8: {                       // ③-v2：topk_pp 轮询态——busy 即让出（切块藏进 job 窗，不拖 done 检测）
        uint32_t c = TK_CTRL;
        if ((c & 1u) && !(c & 2u)) break;       // busy 且未 done：让出，下个消化槽再来
        if (c & 4u) {               // err sticky（打印退等照原例；err 也照原语义继续 copy）
            static uint32_t tk_err_c = 0;
            if (tk_err_c != c) { tk_err_c = c; xil_printf("[TK] ERR sticky c=%08x\r\n", c); }
        }
        for (int q = 0; q < s_pp_k2; q++) s_top[q] = s_top_ddr[q];   // 2.4KB DDR→LMB，case6 读 LMB 不变
        s_cnt_rep = 0; s_cnt_sift = 0;   // 归因计数器停更（SCRATCH[27]/[28] 出 0；PL 侧 sift 计数见 TK_CYC 包络）
        s_pp_sub = 0;
        s_pp_st = 6;                // case4/5 由 PL 一次性完成，留码不删（回滚/对照）
        break;
    }
    case 4:                         // heapify：每步 PPQ_HPY 次 sift（P3c 起不可达，PL 接管——留码不删）
        for (int q = 0; q < PPQ_HPY && s_pp_i >= 0; q++, s_pp_i--)
            ent_sift_down(s_top, s_pp_i, s_pp_k2);
        if (s_pp_i < 0) {
            s_pp_ai = (uint32_t)s_pp_k2 / 80; s_pp_ci = (uint32_t)s_pp_k2 % 80;
            s_pp_ami = g_am[s_pp_ai].i;
            s_pp_i = s_pp_k2;
            s_cnt_sift = 0;             // 归因口径不变：heapify 段不计，只统计主循环替换下沉
            s_pp_st = 5;
        }
        break;
    case 5:                         // 主循环：每步 PPQ_MAIN 次迭代（P3c 起不可达，PL 接管——留码不删）
        SCRATCH[4] = 261;
        for (int q = 0; q < PPQ_MAIN && s_pp_i < s_pp_nf; q++) {
            int i = s_pp_i;
            i32 v = g_zall[s_pp_ami * 80 + s_pp_ci];   // C1：[a][c] 转置
            if ((v > s_top[0].v) || (v == s_top[0].v && (uint32_t)i < s_top[0].i)) {
                s_cnt_rep++;            // 归因：堆替换次数（场景敏感项）
                s_top[0].v = v; s_top[0].i = (uint32_t)i;
                ent_sift_down(s_top, 0, s_pp_k2);
            }
            if (++s_pp_ci == 80) { s_pp_ci = 0; s_pp_ami = g_am[++s_pp_ai].i; }
            if ((i & 1023) == 1023) service_display();   // 长循环插桩（对齐原两次 service 节奏）
            s_pp_i = i + 1;
        }
        if (s_pp_i >= s_pp_nf) s_pp_st = 6;
        break;
    case 6: {                       // ③-v2：qsort(300)→可切块堆排序 + dets 构建切块（sub 0=入口 1=排序 2=dets）
        if (s_pp_sub == 0) {
            hs_begin(s_top, s_pp_k2); s_pp_sub = 1; s_pp_i = 0;
            s_dets_rebuild = 1;     // stamp 防撕裂：本态起至 dets 构建完，stamp_dets 早退
            break;
        }
        if (s_pp_sub == 1) {        // 排序段（仅 300 个全排序，量子 PPQ_HS_*）
            if (!hs_step()) break;
            s_pp_sub = 2;
            break;
        }
        SCRATCH[4] = 262;           // 阶段探针：dets 构建
        for (int q = 0; q < PPQ_DET && s_pp_i < s_pp_k2; q++, s_pp_i++) {
            int i = s_pp_i;
            uint32_t ai = s_top[i].i / 80, ci = s_top[i].i % 80;
            uint32_t a = g_am[ai].i;
            float l = g_boxes[a * 4], t = g_boxes[a * 4 + 1];
            float r = g_boxes[a * 4 + 2], b = g_boxes[a * 4 + 3];
            g_dets[i].x1 = (g_anch[a * 2] - l) * g_strd[a];
            g_dets[i].y1 = (g_anch[a * 2 + 1] - t) * g_strd[a];
            g_dets[i].x2 = (g_anch[a * 2] + r) * g_strd[a];
            g_dets[i].y2 = (g_anch[a * 2 + 1] + b) * g_strd[a];
            g_dets[i].score = s_top[i].v / 65536.0f;
            g_dets[i].cls = (int)ci;
        }
        if (s_pp_i < s_pp_k2) break;    // 构建未完：下步继续
        g_ndet = s_pp_k2;
        SCRATCH[2] = (uint32_t)g_ndet;
        SCRATCH[18] = tick_acc;           // Phase 1d：finish 末
        SCRATCH[23] = tick_acc - SCRATCH[15];   // finish 跨度行数（P0-E 后跨多 job：语义=跨度非成本）
        SCRATCH[27] = s_cnt_rep; SCRATCH[28] = s_cnt_sift; SCRATCH[29] = s_cnt_amupd;   // 归因计数器出槽
        s_cnt_rep = 0; s_cnt_amupd = 0;
        SCRATCH[4] = 259;           // pp_finish 完成标记（inject_score 等此 dump g_dets）
        s_dets_rebuild = 0;
        s_pp_sub = 0;
        s_pp_st = 7;
        s_pp_pending = 0;
        break;
    }
    }
}

// ---------------------------------------------------------------- M5b 画框（×5+80 写相机 bank）
static int stamp_dets(int b)
{
    int shown = 0;
    if (s_dets_rebuild) return 0;       // ③-v2：dets 切块构建期防撕裂（构建完清位后恢复戳框）
    for (int i = 0; i < g_ndet && shown < 20; i++) {
#ifdef DIAG_STAMP_TOP5
        if (shown >= 5) break;              // 诊断版：无条件戳 top5 验证画框链路
#else
        if (g_dets[i].score < 0.25f) continue;      // M5b：阈值 0.25
#endif
        int x1 = 80 + (int)(g_dets[i].x1 * 5);      // X_cam = 5·X96 + 80
        int y1 =      (int)(g_dets[i].y1 * 5);      // Y_cam = 5·Y96
        int x2 = 80 + (int)(g_dets[i].x2 * 5);
        int y2 =      (int)(g_dets[i].y2 * 5);
        if (x2 < x1 || y2 < y1) continue;
        cam_rect(b, x1, y1, x2, y2, 0xFFFF);
        cam_rect(b, x1 + 1, y1 + 1, x2 - 1, y2 - 1, 0xFFFF);
        shown++;
    }
    return shown;
}

// ---------------------------------------------------------------- GUARD：相机病态冻结（拆"幻影完成→戳框→焊回输入→框生框"反馈回路）
// 判据：行计数停驻率 EMA。健康 16fps 流 S_PAUSE(lc==479) 占 ~4%（2.6ms/62ms）；
//      病态涓流（2026-08-16 实测 ~1.3fps、幻影比 6~10×）停驻 >85%。
//      不用 g_frame_cnt 当判据：它含兜底幻影；也不用尾字命中：静态场景本就恒值。
// 进入：ema>2048(停驻>50%，等效<~7fps) 持续 ENTER_POLLS；解除：ema<1024(>~11fps) 持续 EXIT_POLLS（回差防抖）。
// 行为：病态期 stamp_dets 全禁——真实帧到达仍刷新画面，屏幕=慢速实时视频+旧框自然消退，
//      推理/crop/FPS 戳照常（x<80 不入输入窗，无反馈）。观测：SCRATCH[32]=active [35]=ema [36]=进入次数。
#define GUARD_EMA_MAX     4096u
#define GUARD_TH_ENTER    2048u
#define GUARD_TH_EXIT     1024u
#define GUARD_ENTER_POLLS 4000u   // ≈2.3s @service ~1.7K/s（jobs 等待环每 256 槽 1 次）
#define GUARD_EXIT_POLLS  8000u   // ≈4.7s 回差
static uint32_t s_pause_ema = 0;      // 0..4096；boot 初值=健康（避免开机误入 guard）
static int      s_guard = 0;
static uint32_t s_guard_enter_n = 0;
static uint32_t s_guard_cf = 0;       // 确认计数（按当前状态复用语义）

// ---------------------------------------------------------------- M5b 帧同步服务
static int poll_frame_complete(void)
{
    // 行计数先采样先更新：即使尾字命中早退，回卷也只被本次轮询消费一次
    uint32_t lc = DBG_LINE();
    int wrapped = (wrap_prev_lc >= 470 && lc < 60);   // S_PAUSE 停 479 → 新帧回卷
    wrap_prev_lc = lc;

    // 主判据：尾字变化（bank 相位精确）
    for (int j = 0; j < 3; j++) {
        uint32_t v = CAM_TAIL(j);
        if (v != tail_seen[j]) {
            tail_seen[j] = v;
            tail_hot = 1;
            wrap_bank = j;              // 尾字命中即校正兜底相位
            g_frame_cnt++;
            SCRATCH[1] = g_frame_cnt;
            SCRATCH[20] = tick_acc - SCRATCH[19];   // 相机帧行数（行率标定）
            SCRATCH[19] = tick_acc;
            return j;
        }
    }

    // 兜底判据（2026-07-24 遗留②）：静态场景尾字恒值 → 主判据永久漏检、
    // 首帧等待死循环。改认硬件真值：g2d 行计数回卷 = 一帧完成。
    // 时序保障：尾字写完 → S_PAUSE(≥2.6ms) → 才回卷，轮询间隔 ≤0.26ms，
    // 正常场景尾字必先于回卷命中（tail_hot=1），兜底天然静默、不会重复计帧。
    if (wrapped) {
        if (tail_hot) {
            tail_hot = 0;               // 本帧尾字已报，兜底仅复位窗口
        } else {
            wrap_bank = (wrap_bank + 1) % 3;   // 硬件轮转 0→1→2 顺推
            g_frame_cnt++;
            SCRATCH[1] = g_frame_cnt;
            SCRATCH[20] = tick_acc - SCRATCH[19];
            SCRATCH[19] = tick_acc;
            return wrap_bank;
        }
    }
    return -1;
}

// 每次帧完成：记录最新 bank 并把最新 dets 戳进去（该 bank 正被显示读）
static void service_display(void)
{
    uint32_t lc = DBG_LINE();                        // Phase 1d：tick 差分维护
    tick_acc += (lc - tick_prev_lc) & 0x1FFu;          // （调用间隔 <<480 行，回卷安全）
    tick_prev_lc = lc;
    SCRATCH[8] = tick_acc;
    if (tick_acc - s_fps_win0 >= FPS_WIN_TICKS) {      // P4：1s 窗口结算（tick 差分免回卷）
        s_fps_show = s_fps_cnt; s_fps_cnt = 0; s_fps_win0 = tick_acc;
    }
    // GUARD：停驻率 EMA（τ≈256 次采样≈150ms）+ 回差状态机；仅状态翻转打一行 UART
    {
        int gdiff = (int)((lc == 479) ? GUARD_EMA_MAX : 0u) - (int)s_pause_ema;
        s_pause_ema = (uint32_t)((int)s_pause_ema + (gdiff >> 8));   // 有符号算术右移：负增量缓慢收敛到 0
    }
    if (!s_guard) {
        if (s_pause_ema > GUARD_TH_ENTER) {
            if (++s_guard_cf >= GUARD_ENTER_POLLS) {
                s_guard = 1; s_guard_cf = 0; s_guard_enter_n++;
                xil_printf("[GUARD] ENTER cam-sick: freeze stamping (ema=%lu enters=%lu)\r\n",
                           (unsigned long)s_pause_ema, (unsigned long)s_guard_enter_n);
            }
        } else s_guard_cf = 0;
    } else {
        if (s_pause_ema < GUARD_TH_EXIT) {
            if (++s_guard_cf >= GUARD_EXIT_POLLS) {
                s_guard = 0; s_guard_cf = 0;
                xil_printf("[GUARD] EXIT cam healthy (ema=%lu)\r\n", (unsigned long)s_pause_ema);
            }
        } else s_guard_cf = 0;
    }
    SCRATCH[32] = (uint32_t)s_guard;
    SCRATCH[35] = s_pause_ema;
    SCRATCH[36] = s_guard_enter_n;
    int b = poll_frame_complete();
    if (b >= 0) {
        latest_bank = b;
        if (dets_valid && !s_guard) {            // GUARD：病态期禁止戳新框（断反馈回路）
            int s = stamp_dets(b);
            SCRATCH[3] = (uint32_t)s;
        } else if (s_guard) {
            SCRATCH[3] = 0;                      // 病态期无新戳框，旧框随真实帧覆盖自然消退
        }
        stamp_fps(b);                                // P4：每相机帧重戳（新 bank 覆盖旧戳）
    }
}

// ---------------------------------------------------------------- job 流（同 M4D，等待环插桩 service_display + crop_step）
// Phase 1a：帧级 busy-cycle 累加器（run_job 累加，main 每帧打印后清零）
static uint32_t s_cyc_mac = 0, s_cyc_tot = 0;
static int s_pp_pending = 0;   // Phase 1c-B：上一帧 pp_finish 待执行（jobs 等待环内消化）

static int run_job(int jid)
{
    const job_t* j = &JOBS[jid];
    uint32_t w0 = j->w[0], w1 = j->w[1], w2 = j->w[2], w3 = j->w[3];
    uint32_t w4 = j->w[4], w5 = j->w[5];
    uint32_t mode   = w0 >> 24;
    uint32_t act    = (w0 >> 16) & 1;
    uint32_t bits16 = (((w0 >> 8) & 0xFF) == 16) ? 1 : 0;
    uint32_t k      = w0 & 3;
    uint32_t s      = (w1 >> 24) & 3;
    uint32_t pad    = (w1 >> 16) & 3;
    uint32_t cit    = (w1 >> 8) & 0x7F;
    uint32_t cot    = w1 & 0x7F;
    uint32_t split  = (w2 >> 24) & 0x7F;
    uint32_t shM0   = (w2 >> 16) & 0x3F;
    uint32_t shM1   = (w2 >> 8) & 0x3F;
    uint32_t shY    = w2 & 0x3F;
    uint32_t tiles  = (w3 >> 24) & 0x7F;
    uint32_t shA    = (w3 >> 16) & 0x3F;
    uint32_t shB    = (w3 >> 8) & 0x3F;   // 2026-07-24 修复：shB 在 w3[13:8]（原误读 w3[5:0]=0 → 全部 20 个 add 层 B 路不缩、输出饱和 ±32767）
    uint32_t H      = w4 >> 16, W = w4 & 0xFFFF;
    uint32_t Ho     = w5 >> 16, Wo = w5 & 0xFFFF;

    if (j->rom_n) {
        // REARCH 杠杆 B+E（stage3 线硅验证语义，逐帧全量装载消费区）：
        //   引擎只消费 multm[0,(ng2?1024:0)+cot×16)+bias[2048,2048+cot×16)；
        //   RLE 流 @0x8A300000（85 字偏移表+流，gen_stage3_assets_rearch.py 产物，
        //   离线 72/72 conv job 逐位==逐字终态）→ engine_rom_dma PL 解码直写 cfg 口。
        //   err/超时回退逐字路径（ROM_BLOB 原始段 @0x8A200000），回退事件写 SCRATCH[33]。
        uint32_t n1 = ((split < cit) ? 1024u : 0u) + cot * 16u;   // ng2=split<cit 时双 bank
        uint32_t n2 = cot * 16u;
        uint32_t L1 = (n1 > 2048u) ? 2048u : n1;
        uint32_t woff = ((const volatile uint32_t*)RLE_ADDR)[jid];
        int dma_ok = 0;
        if (woff != 0xFFFFFFFFu) {
            RDMA_SA = RLE_ADDR + woff * 4u;
            RDMA_NW = 2u + L1 + n2;
            RDMA_RN = 2048u + n2;
            RDMA_BASE = 0u;
            RDMA_GO = 1u;
            // 等 busy 起落（GO→busy ≤5 拍；短流已完成则 20 次内未见 busy 视为完成）
            uint32_t t0 = 0, seen = 0;
            while (t0++ < 5000000u) {
                uint32_t s = RDMA_GO;
                if (s & 1u) seen = 1;
                else if (seen || t0 > 20u) break;
            }
            SCRATCH[34] += t0;              // OPT 探针：逐帧累计 romdma 等待迭代数（host 折算 ms）
            if ((RDMA_GO & 3u) == 0u) dma_ok = 1;   // busy=0 且 err=0
        }
        if (!dma_ok) {
            SCRATCH[33] = 0xDFA11000u ^ (uint32_t)jid;   // 响亮记录回退事件（[33]：避开 [29]=s_cnt_amupd 帧末覆写）
            R_ROM_ADDR = j->rom_base;
            for (uint32_t i = 0; i < n1; i++)
                R_ROM_DATA = ROM_BLOB[j->rom_off + i];
            R_ROM_ADDR = 2048u;
            for (uint32_t i = 0; i < n2; i++)
                R_ROM_DATA = ROM_BLOB[j->rom_off + 2048u + i];
        }
    }

    // ---- §17.1 FIX-1：ATTN 参数硅上校验-重写-复检 -------------------------
    // 根因：烧板类启动的作业窗口内 MB 读 blob 通路瞬态返 0 → attn_rom 参数落地为 0
    // → ATTN FSM 合法态无限空转（kd=0 → at_d==255 永假）。此处把无声挂死变自愈重试：
    // blob 双解码取一致副本（防校验副本本身被瞬态污染）→ 逐字比对硅上回读 →
    // 不符重写（≤3 轮）→ 仍不符响亮失败。SCRATCH[30]=重试计数（bit31=硬失败）。
    if (mode == 4 && j->rom_n == 9 && j->rom_base == 3072) {
        uint32_t ea[9], eb[9];
        for (;;) {                       // 双解码直到两副本一致
            for (int k = 0; k < 2; k++) {
                uint32_t* d = k ? eb : ea;
                const volatile uint32_t* p = ROM_BLOB + j->rom_off;
                int produced = 0;
                while (produced < j->rom_n) {
                    uint32_t hdr = *p++;
                    int z = (int)(hdr & 0xFFFF), l = (int)(hdr >> 16);
                    for (int b = 0; b < z; b++) *d++ = 0;
                    for (int b = 0; b < l; b++) *d++ = *p++;
                    produced += z + l;
                }
            }
            int same = 1;
            for (int i = 0; i < 9; i++) if (ea[i] != eb[i]) { same = 0; break; }
            if (same) break;
            SCRATCH[30]++;
        }
        for (int t = 0; t < 3; t++) {    // 校验-重写≤3 轮
            int bad = -1;
            for (int i = 0; i < 9; i++) if (R_ATTN(i) != ea[i]) { bad = i; break; }
            if (bad < 0) break;
            SCRATCH[30]++;
            xil_printf("[JOB %3d] ATTN rom verify bad=%d retry=%d got=%08x exp=%08x\r\n",
                       jid, bad, t, R_ATTN(bad), ea[bad]);
            R_ROM_ADDR = j->rom_base;
            for (int i = 0; i < 9; i++) R_ROM_DATA = ea[i];
        }
        for (int i = 0; i < 9; i++) {    // 终检：仍不符→响亮失败
            if (R_ATTN(i) != ea[i]) {
                SCRATCH[30] |= 0x80000000u;
                xil_printf("[JOB %3d] ATTN rom verify FAILED i=%d got=%08x exp=%08x\r\n",
                           jid, i, R_ATTN(i), ea[i]);
                return -1;
            }
        }
    }

    R_CFG0  = (pad << 24) | (s << 20) | (k << 16) | mode;
    R_HW    = (W << 16) | H;
    R_HWO   = (Wo << 16) | Ho;
    R_TILE  = (split << 16) | (cot << 8) | cit;
    R_SH0   = (shY << 16) | (shM1 << 8) | shM0;
    R_MULTY = j->w[6];
    R_FLAG  = (tiles << 8) | (bits16 << 1) | act;
    R_SHAB  = (shB << 8) | shA;
    R_MULTA = j->w[11];
    R_MULTB = j->w[12];
    R_IN0   = j->w[7];
    R_IN1   = j->w[8];
    R_WB    = j->w[9];
    R_OUT   = j->w[10];

    R_CTRL = 1;
    if (SCRATCH[4] != 259) SCRATCH[4] = (uint32_t)jid;   // 259=pp_finish 完成标记：持留到下次快照（inject 100ms 轮询必见）
    if (s_pp_pending) pp_finish_step();   // Phase P0-E：finish 切块，与引擎本 job 并行
    uint32_t t = 0;
    while (!(R_CTRL & 1)) {
        // Phase 1d 调度拆分：service_display（轻，帧完成 poll ≤0.26ms 周期）每槽；
        // crop_step（重，~0.2ms/行）每 8 槽 1 行（96 行 ≈ 200ms 摊进 jobs 窗口）——
        // 旧版每槽都做，服务耗时（≈槽周期 261us）使等待环自激，fw 成帧预算主宰。
        uint32_t smask = (SCRATCH[7] & 16) ? 511 : 255;   // §16.3 槽频刀：63→255，service 总量 ÷4 ≈ -60~-110ms；代价=帧完成检测/戳框延迟 ≤0.6ms（显示鲜度无感）；bisect bit4：poll 降频
        if (SCRATCH[7] & 64) smask = 0xFFFFFFFFu;          // bisect bit6：裸等待环
        if ((t & smask) == 0) {
            service_display();      // 帧完成→戳框
            if (s_pp_pending) pp_finish_step();   // P0-E：等待环内继续消化 finish 切块
            if (crop_active && !(SCRATCH[7] & 4) && (t & 255) == 0) crop_step(1);   // bisect bit2；断点续传每 4 槽
        }
        // OPT-③：finish 消化率提升——实测等待环 45.5K 迭代/帧，旧率（256 槽 1 步+job 首 1 步）
        //   仅 ~263 步/帧 < 全量 ~693 步，差额 ~430 步全落快照前保险串行（bisect 实测暴露 29.3ms）。
        //   每 16 迭代补 1 步 → ~2.9K 步/帧（4× 余量），把 finish 全量藏进引擎等待窗。
        //   纯调度改动：finish 算术/数据/顺序不变（状态机切块语义不变），bit-exact 由保险收尾保证。
        if (s_pp_pending && (t & 15) == 15) pp_finish_step();
        if (++t > JOB_TIMEOUT_LOOPS) {
            xil_printf("[JOB %3d] TIMEOUT (mode %u)\r\n", jid, mode);
            return -1;
        }
    }
    if (!(SCRATCH[7] & 32)) {   // bisect bit5：跳 job 后记账
        JOB_LOOPS[jid] = t;                  // 迭代数 ∝ 引擎忙碌时间
        SCRATCH[5] += t;                     // 全程累计迭代数
        uint32_t cm = R_CYC_MAC, ct = R_CYC_TOT;
        JOB_MAC[jid] = cm; JOB_TOT[jid] = ct;
        s_cyc_mac += cm; s_cyc_tot += ct;
    }
    if (R_CTRL & 2) {
        xil_printf("[JOB %3d] ERR (mode %u)\r\n", jid, mode);
        return 1;
    }
    return 0;
}

// ---------------------------------------------------------------- main（M5b 实时管线）
int main(void)
{
    xil_printf("\r\n=== TridentVision stage3_hdmi fw REARCH-v1+GUARD: live pipeline (%d jobs, ReLU-LUT) ===\r\n", NJOBS);

    // §34 自启修复①：TF loader sticky-err（首次重试即置位）经 tf_ok=ld_done|bypass|ld_err 提前放行
    // MB——硅上实证 QSPI 自启时 prog 仅 6% MB 已出复位，fw 与 loader 并发读写 DDR 竞态必挂
    // （job57 rom 装载环 PC=0x7ac0 冻结×2 轮）。此处等 loader 到终态（done=1 或 state==9 终态
    // 挂起=无卡开发态）再动任何 DDR；~5s 心跳可观测。
    {
        uint32_t hb = 0, ts = 0;
        for (;;) {
            ts = TF_STAT;
            if ((ts & 0x80000000u) || (((ts >> 22) & 0xFu) == 9u)) break;
            if ((hb++ % 5000000u) == 0u)
                xil_printf("[BOOT] wait TF load (TF_STAT=%08x, done=%d state=%d prog=%d)...\r\n",
                           ts, (int)(ts >> 31), (int)((ts >> 22) & 0xF), (int)(ts & 0x3FFFF));
        }
        xil_printf("[BOOT] TF terminal: done=%d state=%d prog=%d, fw proceed\r\n",
                   (int)(ts >> 31), (int)((ts >> 22) & 0xF), (int)(ts & 0x3FFFF));
    }
    // REARCH：rom_rle 偏移表在线检测（JTAG dow / TF v3 镜像 ROM 合并段均已灌 @0x8A300000）。
    // 首字=偏移表[0]=NJOBS(85)；缺席即响亮停转——每帧 ROM 装载全靠它（含首帧：
    // RLE 流覆盖引擎全部消费区，无需旧 v2 全量/v3 差分两阶段）。
    g_blob_ok = (*(volatile uint32_t*)RLE_ADDR == (uint32_t)NJOBS);
    xil_printf("[BOOT] rom_rle table %s\r\n", g_blob_ok ? "OK -> per-frame DMA load" : "ABSENT");
    while (!g_blob_ok) {
        for (volatile uint32_t d = 0; d < 20000000u; d++) { }
        xil_printf("[BOOT] FATAL: rom_rle table ABSENT @0x8A300000 (w0=%08x) — need JTAG dow or TF image v3\r\n",
                   *(volatile uint32_t*)RLE_ADDR);
    }
    // §34 自启修复③：g_dets 在 .ddrbss 自定义段（crt0 不清零）——自启/重配置态=DDR 衰变垃圾。
    // 首帧 line1106 保险无 pending 可收尾 → g_dets 从未覆写 → dets_valid=1 后 stamp 画垃圾框，
    // (int)溢出 INT_MAX → cam_rect 20 亿次空转假死（硅上取证 r9=0x7FFFFFFF、6min 无 UART）。
    // 烧板流从未暴露=每次 dow 前 DDR 残留恰是上帧正常终值。显式清零：首帧无有效 dets 不该画。
    g_ndet = 0;
#ifdef BENCH
    membench();         // P1 §16.1：boot 微基准（量产版剔除）
#endif

    // 计数器清零（SCRATCH[0]=infer [1]=frame [2]=ndet [3]=shown）
    SCRATCH[0] = 0; SCRATCH[1] = 0; SCRATCH[2] = 0; SCRATCH[3] = 0;
    // REARCH 固化加固（2026-08-05）：SCRATCH 整页清零。DDR 上电/跨会话残留不定，
    // [7] 是 JTAG 专用 bisect 控制字——残留置位会旁路检测流水线（硅上实证：JTAG 会话
    // 残留 [7]=1 → inject_score 整段跳过 → ndet=300 假满、shown=0）。QSPI 冷启动无
    // JTAG 清场，必须 fw 自清。bisect 用法=boot 后 JTAG mwr 再置位，不受自清影响。
    for (int i = 4; i < 40; i++) SCRATCH[i] = 0;
    SCRATCH[30] = 0;            // §17.1 FIX-1：ATTN 校验重试计数（bit31=硬失败）清零
    g_infer_cnt = 0;            // §17.3：g_infer_cnt 落 .ddrbss（NOLOAD）跨烧板存续 → 显式清零，恢复 boot 帧
                                // v2 全量装载纵深防御（不再依赖引擎 BRAM 重配置归零假设）+ infer# 每 boot 从 1 起

    // §16.4 LUT 刀：boot 现算填充 3×64K sigmoid 全表——与 1d-F/G SIG_BLOCK 旧式逐字同一表达式
    // （i64 拆乘 + 1LL<<(SH-1) 舍入 + 算术右移 + sigmoid_z 32 段），构造性 bit-exact；~1.1s 一次性
    for (int s = 0; s < 3; s++) {
        const i32 MC = SIG_MULTL[s]; const int SH = SIG_SHIFTL[s];
        for (int vi = 0; vi < 65536; vi++) {
            i16 v = (i16)(vi - 32768);
            i64 p = ((i64)(v * (MC >> 16)) << 16) + (i64)(v * (MC & 0xFFFF));
            i32 X = (i32)((p + (1LL << (SH - 1))) >> (SH));
            SIGLUT[s * 65536 + vi] = sigmoid_z(X);
        }
    }
    {   // 抽样自检：每尺度等距 4098 点（含两端点）重算比对——FIX-1 同款瞬态哲学，不符响亮失败
        int lut_bad = 0, bad_s = -1, bad_vi = -1;
        for (int s = 0; s < 3; s++) {
            const i32 MC = SIG_MULTL[s]; const int SH = SIG_SHIFTL[s];
            for (int k = 0; k < 4098; k++) {
                int vi = (k * 65535) / 4097;
                i16 v = (i16)(vi - 32768);
                i64 p = ((i64)(v * (MC >> 16)) << 16) + (i64)(v * (MC & 0xFFFF));
                i32 X = (i32)((p + (1LL << (SH - 1))) >> (SH));
                if (SIGLUT[s * 65536 + vi] != sigmoid_z(X)) { lut_bad++; bad_s = s; bad_vi = vi; }
            }
        }
        if (lut_bad) { xil_printf("[LUT] selfcheck FAILED bad=%d s=%d vi=%d\r\n", lut_bad, bad_s, bad_vi); while (1) { } }
        xil_printf("[LUT] fill+selfcheck PASS (3x64K @0x8A100000)\r\n");
    }

    // bank 跟踪初始化（相机已在流则 ≤1 帧内见到首次完成）
    for (int j = 0; j < 3; j++) tail_seen[j] = CAM_TAIL(j);
    wrap_prev_lc = DBG_LINE();          // 兜底回卷检测相位初始化
    tick_prev_lc = wrap_prev_lc;        // Phase 1d：tick 时钟相位初始化
    xil_printf("[M5b] wait first camera frame...\r\n");
    int b0;
    long wt = 0;
    while ((b0 = poll_frame_complete()) < 0 && wt < 5000000L) wt++;
    if (b0 < 0) {   // Phase 1d-E 诊断旁路：相机链路缺席时 bank0 起跑（有相机时立即命中、行为不变）
        xil_printf("[M5b] WARN: no camera frame after %ld polls, boot on stale bank0\r\n", wt);
        b0 = 0;
    }
    latest_bank = b0;
    xil_printf("[M5b] first frame in bank%d, blocking crop...\r\n", b0);

    // 首帧 blocking 裁剪（之后一切裁剪都插进 job 等待环）
    SCRATCH[4] = 299;           // 阶段探针：首帧 blocking crop
    crop_start(latest_bank);
    while (crop_active) crop_step(0);
    SCRATCH[4] = 0;

    xil_printf("[M5b] enter live loop\r\n");
    while (1) {
        SCRATCH[9] = tick_acc;                        // Phase 1d：帧 jobs 段起点
        for (int jid = 0; jid < NJOBS; jid++) {
            int rc = run_job(jid);
            if (jid == 0 && !(SCRATCH[7] & 4)) crop_start(latest_bank);   // job0 读完输入区 → 启动下一帧裁剪
            if (rc != 0) {
                xil_printf("=== FW M5b: FAILED @job %d ===\r\n", jid);
                while (1) { }
            }
        }
        g_infer_cnt++;
        SCRATCH[0] = g_infer_cnt;
        s_fps_cnt++;                                // P4：本 1s 窗口内识别完成帧数（OPT-④：原 "J" 归因标记已删）

        // Phase 1d：帧预算派生量（行数，自洽无惧 JTAG halt；×(相机帧ms/[20]) 得 ms）
        SCRATCH[22] = tick_acc - SCRATCH[9];            // jobs 段行数
        SCRATCH[24] = tick_acc - SCRATCH[26];           // 帧周期行数（jobs 起点帧间差）
        SCRATCH[26] = SCRATCH[9];                       // 上帧 jobs 起点（内部用）

        // Phase 1d-C：crop 保险补完前移到快照前——inject 契约要求 stage>=250 时 crop 静止、输入区自由；
        // 旧位置（循环顶、postprocess 后）会在 inject 注入后覆写注入帧输入（fid=4 全灭同款竞态）
        SCRATCH[11] = (uint32_t)crop_oy;             // P0 归因：crop 窗口内已消化行数（保险量=96-S11）
        while (crop_active && !(SCRATCH[7] & 4)) crop_step(0);   // bit2 可禁；禁时输入区不更新（OPT-④：原 "C" 标记删）
        SCRATCH[16] = s_pp_steps;              // P0-E 诊断：jobs 窗口内消化的 finish 步数
        while (s_pp_pending) pp_finish_step();   // 保险：快照前强制收尾（防 g_zall 覆写竞争；P0-E 切块版；OPT-④：原 "F" 标记删）
        SCRATCH[17] = s_pp_steps;              // P0-E 诊断：含保险收尾的总步数（~693 为全量）
        // inject gdets 捕获握手（P3b：snapshot 窗缩至 ~15-23ms，JTAG 轮询抓窗五连漏后改契约）：
        //   SCRATCH[62]=0x6D17 为捕获请求（inject_score 段5 置），ack=SCRATCH[63]；
        //   本点 finish 保险已收尾、g_dets=本帧解码终值，自旋期间 JTAG stop+dump 零竞态。
        if (SCRATCH[62] == 0x6D17u) {
            SCRATCH[63] = 0x6D17u;
            uint32_t t_hs = tick_acc;
            while (SCRATCH[62] == 0x6D17u) { if (tick_acc - t_hs > 3000000u) break; }   // 保险自清
            SCRATCH[63] = 0u;
        }
        pp_snapshot();                                          // OPT-④：原 "S" 归因标记删
        SCRATCH[21] = tick_acc - SCRATCH[10];           // snapshot 段行数
        dets_valid = 1;
        s_pp_pending = 1; s_pp_st = 0; s_pp_steps = 0;   // P0-E：置 pending 同时复位状态机+步数计

        // 立刻在当前显示 bank 戳一次（下一个完成事件起由 service_display 持续戳）
        SCRATCH[25] = tick_acc;                             // P0 归因：stamp 前 tick
        int shown = ((SCRATCH[7] & 8) || s_guard) ? 0 : stamp_dets(latest_bank);   // bisect bit3；GUARD 病态期禁戳
        SCRATCH[3] = (uint32_t)shown;
        SCRATCH[12] = tick_acc;                             // P0 归因：stamp 末/printf 前 tick
        // OPT-④：printf 抽帧——帧尾 5 个单字符标记全删，长行 1/8 帧（~90B@115200≈7.8ms/帧串口阻塞税）
        if ((g_infer_cnt & 7) == 0)
        xil_printf("[M5b] infer #%lu ndet=%d shown=%d bank=%d mac=%lu tot=%lu util=%lu pm\r\n",
                   g_infer_cnt, g_ndet, shown, latest_bank,
                   s_cyc_mac, s_cyc_tot, s_cyc_tot ? (uint32_t)(s_cyc_mac * 1000ull / s_cyc_tot) : 0u);
        s_cyc_mac = 0; s_cyc_tot = 0;
        SCRATCH[14] = tick_acc;                       // Phase 1d：帧末（printf 后）
    }
    return 0;
}
