# TridentVision IP 核客户集成指南

**版本**：v1.0（对应交付包 `tv3_ip_core_v1_0`）
**目标器件**：Xilinx Kintex-7 XC7K325T-FFG900-2（同 die 同速度等级器件可直接复用）
**工具要求**：Vivado **2024.1 或更高**
**交付形态**：DCP 网表 IP（无 RTL 源码），经 IP integrator / 工程级 `add_files` 集成

---

## 1. 功能概述

tv3_ip_core 是完整的视觉检测子系统，单核集成：

- **yolo26m 推理引擎**：INT16/INT8 卷积+注意力加速阵列，AXI master 直访 DDR3
- **GigE Vision 相机输入**：RGMII 接口，GVSP 流接收解包、GVCP 控制、ARP/UDP 协议栈
- **HDMI 画框输出**：检测框叠加，TMDS 差分驱动（rgb2dvi），640×480@60 时序
- **TF 卡模型加载**：上电从 TF 卡原始扇区读取权重/ROM 镜像写 DDR（tf_loader）
- **后处理协处理**：pool / snap / topk 流水线 PL 直写，固件零拷贝
- **DNA 绑定 license**：7 系列 DNA_PORT 设备指纹 + 96-bit 密钥比对 + 4000 帧试用配额

### 1.1 实测指标（本交付包构建证据）

| 指标 | 数值 | 出处 |
|---|---|---|
| OOC 综合时序 | WNS +1.092 ns / TNS 0（253,047 端点） | `tv3_ip_core_v1_0/synth/tv3_ip_core_ooc_timing.rpt` |
| KC705 范例全系统实现 | WNS +0.046 ns / WHS +0.050 ns / TNS 0 | 范例工程构建日志 |
| 资源占用（含范例 BD 系统） | LUT 58.16% / FF 25.27% / BRAM 77.64% / DSP 46.31% | `synth/tv3_ip_core_ooc_utilization.rpt` 与范例 impl 报告 |
| 推理帧率 | 与厂商现板同档（带显示 ≈7.9 fps 级） | 设计值，现板 82/82 对拍验收 |

---

## 2. 交付包结构与文件清单

```
customer/
├── tv3_ip_core_v1_0/                    # IP 核本体（Vivado IP 目录）
│   ├── component.xml                    # IP integrator 识别定义（25 条总线接口 + 4 个地址段）
│   ├── synth/tv3_ip_core.dcp            # ★ OOC 综合网表（唯一综合模型）
│   ├── synth/tv3_ip_core_ooc_timing.rpt     # OOC 时序证据
│   ├── synth/tv3_ip_core_ooc_utilization.rpt # OOC 资源证据
│   ├── xdc/tv3_ip_core_cdc_template.xdc # ★ CDC 约束模板（集成必用，见 §10）
│   └── xgui/tv3_ip_core_v1_0.tcl        # IP integrator GUI 定义
├── example_kc705/                       # KC705 范例工程（一键重建最小集）
│   ├── build_kc705_ex.tcl               # ★ 一键构建脚本（vivado -mode batch -source）
│   ├── hdl/kc705_ex_top.v               # 胶合顶层（开放源码：IBUFDS/BUFG + BD + IP 例化）
│   ├── constraints/kc705_ex.xdc         # ★ 已验证约束（引脚 + 全套 CDC，可直接照抄）
│   ├── ip/mig_kc705.prj                 # MIG SODIMM 配置（KC705 DDR3 引脚全映射）
│   ├── gen_mig_prj.py                   # mig_kc705.prj 生成脚本（改参数后重生成用）
│   └── pre_bitstream.tcl                # bitstream DRC 降级 hook（IO 留虚放行用）
└── doc/TridentVision_IP核客户集成指南.md  # 本文档
```

范例工程已剥离全部构建产物（`vivado/` runs/cache 不含在内），上述 7 个文件即可完整重建。

---

## 3. 快速开始：KC705 范例一键构建

```bat
:: Windows cmd（在 example_kc705 目录下）
set PROCESSOR_ARCHITECTURE=AMD64
D:\Xilinx\Vivado\2024.1\bin\vivado.bat -mode batch -source build_kc705_ex.tcl
```

构建成功标志（日志尾部）：`KC705_EX_WNS: 0.04x ns (WHS 0.04x ns)` → `KC705_EX_DONE`，
产物 `vivado/kc705_ex.runs/impl_1/kc705_ex_top.bit`。

**注意**：范例工程将 RGMII/SD/TMDS/UART 等 IO 留虚（仅 SYSCLK/CPU_RESET 锁真实引脚，
UCIO-1/NSTD-1 已降级），目的是提供编译/时序/资源验证载体。**该 bit 不可直接烧录 KC705
实物板**；上板集成时按 §9 检查清单补全引脚。

---

## 4. 端口清单与时钟域

### 4.1 时钟/复位（IP integrator 中已定义为 clock/reset 接口）

| 端口 | 方向 | 频率 | 说明 |
|---|---|---|---|
| `clk_50` | in | **75 MHz** | 系统/引擎主域（名称为历史遗留，实为 75M；BD clk_wiz 输出） |
| `rst_50_n` | in | — | clk_50 域复位，低有效 |
| `rst_n` | in | — | 板级异步复位直通（gige 上电时序依赖），低有效 |
| `ui_clk` | in | **200 MHz** | MIG UI 时钟（G2D 写链 sxg 所属域） |
| `ui_rst_n` | in | — | ui_clk 域复位，低有效 |
| `pixel_clk` | in | 25.175 MHz | 视频像素时钟（640×480@60） |
| `pixel_rst_n` | in | — | 像素域复位，低有效 |
| `serial_clk` | in | 125.875 MHz | TMDS 串行时钟（= pixel×5） |
| `eth1_rxc` | in | 125 MHz | RGMII 接收时钟（PHY 输入） |

### 4.2 AXI 接口（component.xml 已定义总线，IP integrator 可自动识别连接）

| 接口 | 模式 | 位宽 | 时钟域 | 用途 |
|---|---|---|---|---|
| `sxe_*` | master | 256 | clk_50 | 引擎 DDR 读写（无 BREADY/RREADY，恒 ready） |
| `sxd_*` | master(读) | 128 | clk_50 | 显示帧读取 |
| `sxg_*` | master(写) | 128 | **ui_clk** | GigE 图像写 DDR（G2D） |
| `sxp_*` | master | 64 | clk_50 | pool 后处理 |
| `sxs_*` | master | 64 | clk_50 | snap 特征图写出 |
| `sxt_*` | master | 64 | clk_50 | topk 结果回写 |
| `sxr_*` | master(读) | 32 | clk_50 | ROM DMA 读 |
| `sxl_*` | master(写) | 32 | clk_50 | TF 加载写 DDR |
| `mxc_*` | slave (AXI-Lite) | 32 | clk_50 | **主配置口**（见 §6 寄存器地图） |
| `mxp/mxs/mxt_*` | slave (AXI-Lite) | 32 | clk_50 | pool/snap/topk 配置口 |

### 4.3 外设与其他端口

| 端口组 | 归属域 | 说明 |
|---|---|---|
| `eth1_rxd/rx_ctrl` | eth1_rxc | RGMII 接收（需在系统 XDC 对 `eth1_rxc` 建 8ns create_clock） |
| `eth1_txc/txd/tx_ctrl` | clk_50 派生 | RGMII 发送 |
| `eth1_rstn/mdc/mdio` | clk_50 | PHY 复位/管理 |
| `cam_pwr` | clk_50 | 相机电源开关（继电器） |
| `sd_clk/sd_cs/sd_mosi/sd_miso` | clk_50 | TF 卡 SPI（SCK=18.75MHz） |
| `TMDS_DATA_P/N[2:0]`, `TMDS_CLK_P/N`, `HDMI_OUT_EN` | serial_clk/pixel_clk | HDMI 输出 |
| `vid_rgb[23:0]`, `vid_de/hsync/vsync` | pixel_clk | 视频并口观测点（可接 ILA/自定义显示） |
| `tf_ok` | clk_50 | TF 模型加载完成标志（用于门控 MicroBlaze 复位释放） |

**CDC 约束为集成必选项**，见 §10。

---

## 5. 系统地址映射（范例 BD 布局，推荐沿用）

| 从设备 | 基址 | 大小 | 说明 |
|---|---|---|---|
| DDR3 (MIG) | `0x8000_0000` | 1 GB | 引擎/显示/G2D/后处理共享 |
| **mxc（IP 主配置口）** | `0x44A0_0000` | 64 KB | 内含三段译码（§6） |
| mxp (POOLCFG) | `0x44A2_0000` | 32 KB | pool 配置 |
| mxs (SNAPCFG) | `0x44A2_8000` | 32 KB | snap 配置 |
| mxt (TOPKCFG) | `0x44A3_0000` | 32 KB | topk 配置 |
| CDMA 配置 | `0x44A1_0000` | 64 KB | 范例 BD 的 axi_cdma |
| stage BRAM | `0x4000_0000` | 64 KB | 行缓冲中转 |
| UART16550/lite | `0x4060_0000` | 64 KB | 调试串口 |
| MicroBlaze LMB | `0x0000_0000` | 128 KB | 固件程序/数据 |

---

## 6. mxc 寄存器地图（0x44A0_0000，以下偏移均以 RTL 实读为准）

mxc 窗口内按 `AWADDR[9:8]` 三段译码：

| 段 | 偏移范围 | 目标 |
|---|---|---|
| `2'b00` | `0x000–0x0FF` | 引擎配置（engine_axil_cfg） |
| `2'b01` | `0x100–0x1FF` | ROM DMA（engine_rom_dma） |
| `2'b10` | `0x200–0x2FF` | **license（dna_license）** |

### 6.1 引擎配置段（基址 0x44A0_0000）

| 偏移 | 名称 | 属性 | 位定义 |
|---|---|---|---|
| `0x00` | START / STATUS | W: bit0=启动引擎（清 done/err 粘滞）；R: bit0=done_sticky, bit1=err_sticky | |
| `0x04` | CFG0 | RW | pad[25:24], s[21:20], k[17:16], mode[2:0] |
| `0x08` | DIM | RW | W[25:16], H[9:0] |
| `0x0C` | DIMO | RW | Wo[25:16], Ho[9:0] |
| `0x10` | CHAN(W) / LOST(R) | W: split[22:16], cot[14:8], cit[6:0]；**R: GVSP 丢包作废帧计数** | |
| `0x14` | SH0 | RW | shY[21:16], shM1[13:8], shM0[5:0] |
| `0x18` | MULTY | RW | |
| `0x1C` | CFG7 | RW | tiles[14:8], bits16[1], act[0] |
| `0x20` | SHAB | W | shB[13:8], shA[5:0]（读回走 `0x80` GUARD 寄存器，读 `0x20` 返回 0xDEAD_xxxx） |
| `0x24` | MULTA | RW | |
| `0x28` | MULTB | RW | |
| `0x2C` | IN0 | RW | 输入 blob 字地址 |
| `0x30` | IN1 | RW | |
| `0x34` | WB | RW | 权重基址 |
| `0x38` | OUT | RW | 输出字地址 |
| `0x3C` | ROM_ADDR | RW | [11:0]，ROM_DATA 写起始/读回 |
| `0x40` | ROM_DATA | W | 写后 ROM_ADDR 自增（busy 时由 romdma 接管） |
| `0x44` | CAM_PWR | RW | bit0=开关, bit1=极性 |
| `0x48` | DBG48 | R | GigE 链路/FSM 调试 |
| `0x4C` | CYC_MAC | R | mac_valid 拍数（性能计数） |
| `0x50` | CYC_TOT | R | start→done 总拍数 |
| `0x54`–`0x58` | DBG_AT | R | 引擎内部调试 |
| `0x5C`–`0x78` | DBG_ATTN[0..8] | R | 注意力 ROM 观测 |
| `0x80` | GUARD | RW | [7:0] topup 门控窗口 |
| `0x84` | LINEFIFO | R | {full, count[11:0]} |
| `0x88` | FR_STATE | R | 帧读取 FSM/窗口状态 |
| `0x8C` | WD | RW | 写 [7:0]=看门狗超时秒（0=禁用）；读 {cur_sec, stream_bad, bad_count, timeout} |
| `0x90` | TF_STAT | R | TF 加载状态 {done, err, err_code, state, retry, prog_sec[17:0]} |
| `0x94` | TF_BOOT | RW | bit0=kick（单拍自清）, bit1=bypass |

未映射地址读回 `0xDEAD_00xx`（xx=字索引）。

### 6.2 ROM DMA 段（基址 0x44A0_0100）

| 偏移 | 名称 | 属性 | 说明 |
|---|---|---|---|
| `0x00` | DMA_SA | W | 流起始 DDR 字节地址 |
| `0x04` | DMA_NW | W | 流总字数（32b 字） |
| `0x08` | DMA_RN | W | rom_n 产出字数（终止条件） |
| `0x0C` | DMA_GO | W: bit0 启动（busy 时忽略）；R: {err, busy} | |
| `0x10` | DMA_BASE | W | cfg 写起始地址（12b，等同 R_ROM_ADDR 语义） |

### 6.3 license 段（基址 0x44A0_0200）★ 全部经 RTL 核对

| 偏移 | 名称 | 属性 | 位定义 |
|---|---|---|---|
| `0x00` | STATUS | RO | [0]dna_valid [1]unlocked [2]unlock_full [3]unlock_trial [4]trial_loaded [5]persist_req [6]keys_ready |
| `0x04` | FP0 | RO | 指纹 fp[95:64]（高字） |
| `0x08` | FP1 | RO | 指纹 fp[63:32] |
| `0x0C` | FP2 | RO | 指纹 fp[31:0]（低字） |
| `0x10` | KEY0 | WO | 密钥 key[95:64]（**高字先写**） |
| `0x14` | KEY1 | WO | 密钥 key[63:32] |
| `0x18` | KEY2 | WO | 密钥 key[31:0]（**写本寄存器触发比对**，须 keys_ready=1 后写） |
| `0x1C` | TRIAL_LOAD | WO | [15:0] 试用剩余帧数恢复值（固件 boot 时写；trial 激活后锁死） |
| `0x20` | TRIAL_REMAIN | RO | [15:0] 当前剩余试用帧数 |
| `0x24` | PERSIST_ACK | WO | 任意值：清除 persist_req |

未映射偏移读回 `0xDEAD_0000`。

---

## 7. License 解锁流程（客户视角）

> 上电后硬件自动完成：读 57-bit 芯片 DNA → 迭代计算指纹/期望密钥（约 1µs）。
> 以下流程已在厂商自定义 K325T 板上实测通过（P4 演练记录）。

**步骤**（固件或 JTAG 均可操作）：

1. **轮询 STATUS（0x44A00200）直到 `keys_ready`（bit6）=1**
   锁定态典型读值 `0x00000041`（bit6 keys_ready + bit0 dna_valid）。
2. **读 96-bit 指纹**：FP0(0x204) → FP1(0x208) → FP2(0x20C)，按 `FP0:FP1:FP2` 拼接
   为大端 hex 字符串（实测例：`0123456789ABCDEF01234567`）。
3. **将指纹 hex 发给厂商**；厂商返回 96-bit 密钥 hex（24 个 hex 字符）。
4. **写密钥**：KEY0(0x210)=高 8 hex → KEY1(0x214)=中 8 hex → KEY2(0x218)=低 8 hex。
   KEY2 写入当拍触发比对；顺序错误不比对但需重写 KEY2 触发。
5. **读 STATUS 验证**：解锁成功典型值 `0x00000047`（bit1 unlocked + bit2 unlock_full 置位）。
   错误密钥：STATUS 保持 `0x41`（已实测拒绝路径）。
6. **重启/复位固件**使引擎解除门控（引擎复位、romdma GO、topk 回写三门控同源）。

**锁定时的行为**：未解锁时 `unlocked=0`，引擎被门控保持复位、模型 DMA 与结果回写被禁止；
指纹读取不受门控影响（锁定态即可读，这是流程的前提）。

---

## 8. 试用模式

| 项 | 说明 |
|---|---|
| 配额 | **4000 帧**（厂商随试用 key 签发；RTL 上限 16-bit 计数） |
| 生效条件 | 写入**试用 key**（STATUS bit3 unlock_trial=1）且固件 boot 已写 TRIAL_LOAD 且剩余 ≠ 0 |
| 计数 | 每完成 1 帧识别 `TRIAL_REMAIN` 减 1（仅试用态扣减，正式解锁后不扣） |
| 持久化 | 每 16 帧与归零时 `STATUS.persist_req`(bit5) 置位请求保存；**固件轮询该位 → 读 TRIAL_REMAIN → 写 TF 卡保留扇区 → 写 PERSIST_ACK 清除**；下次 boot 从保留扇区读回并写 TRIAL_LOAD 恢复 |
| 耗尽行为 | `TRIAL_REMAIN=0` → `unlocked=0` → 引擎三门控锁死（同未解锁态）；系统其余功能（相机/显示/网络）不受影响 |
| 读法 | `TRIAL_REMAIN`(0x44A00220) 低 16 位 |

---

## 9. 固件配合流程

- **固件载体**：MicroBlaze（无 cache，LMB 128KB），范例 BD 已含 MDM 调试口（JTAG 可直接 `dow` elf）。
- **启动顺序建议**：固件运行依赖模型就位——范例 BD 已用 `tf_ok` 信号参与 MicroBlaze 复位门控，模型加载完成前 MB 保持复位；客户系统可沿用此设计或自行轮询 `TF_STAT`(0x90)。
- **内存映射**：DDR 基址 `0x8000_0000`（引擎 IN0/WB/OUT 等寄存器均为 32B 字寻址口径，固件侧字节地址 = `0x8000_0000 + 字地址×32`）；配置空间见 §5/§6。
- **TF 卡镜像烧录方法**：模型镜像为**原始扇区格式**——LBA0 起为超级块（魔术字 `"TRIDENT3"` + 格式版本 + 区段五元组 `{lba, sectors, bytes, dst, crc32}`，权重/ROM 分段描述），随后为各区段数据。烧录即把镜像文件按字节原样写入 TF 卡物理起始处（Windows 可用 Win32DiskImager / dd for Windows；Linux 用 `dd if=model.img of=/dev/sdX bs=4M`）。**会摧毁卡上文件系统**，请用专用卡。镜像文件由厂商随模型提供。
- **license 持久化协助**：见 §8（persist_req 轮询保存流程为固件必需实现项）。

---

## 10. CDC 约束模板用法（集成必做）

IP 内部含多个异步时钟域跨越，**必须**把 `tv3_ip_core_v1_0/xdc/tv3_ip_core_cdc_template.xdc`
纳入系统约束集并按工程实际时钟名启用：

1. 文件中 `-hier` 扁平单元名约束（同步器首级豁免、ASYNC_REG、cfg_* multicycle）**原样生效，无需修改**。
2. 时钟组/时钟名豁免部分按模板头部对照表替换为系统工程实际时钟名后取消注释：
   - `eth1_rxc`(125M) ↔ MIG ui_clk(200M)：异步时钟组
   - `eth1_rxc` ↔ 系统 75M 域：异步时钟组
   - 系统域 ↔ pixel_clk：双向 false_path

范例工程 `constraints/kc705_ex.xdc` 尾部即一份**已验证的完整实例**（WNS +0.046 实测收敛），可直接照抄。

---

## 11. 集成检查清单与常见坑

**环境/工具**
- [ ] Vivado ≥ 2024.1；Windows 下批处理先 `set PROCESSOR_ARCHITECTURE=AMD64`
- [ ] **交付包解压路径要短**：MIG 生成文件路径极深，包路径过长会触发 Windows 260 字符上限
  （`Path length exceeds 260-Byte`）。建议放 `C:\tv3\` 这类短路径下，或建 junction 缩短工作路径
- [ ] IP 集成方式任选：① IP integrator（把 `tv3_ip_core_v1_0` 加入 IP repository，拖入 BD）；② 工程级 `add_files` 直接引用 DCP（范例工程用法）

**约束**
- [ ] CDC 约束模板已加入并按实际时钟名启用（§10）
- [ ] **XDC 端口名大小写必须与顶层 RTL 完全一致**（本包范例为小写 `sys_clk_p/sys_clk_n/rst_n`；Vivado 端口匹配大小写敏感，失配只报 Warning 但时钟约束静默失效——会导致全设计无时钟约束）
- [ ] `eth1_rxc` 即使引脚暂不锁，也建议建虚拟 `create_clock 8ns` 使 rx 域逻辑被计时

**MIG / DDR3**
- [ ] KC705 SODIMM 在 MIG 库中的条目名为 `MT8JXF12864HX-1G6`（映射实物 MT8JTF12864HZ-1G6），直接写实物型号会崩溃
- [ ] **KC705 的 VRN/VRP 参考电阻只焊在 bank33（Y13/AD13）**；DDR3 跨 bank32/33/34 时必须 `set_property DCI_CASCADE {32 34} [get_iobanks 33]`，否则 bank34 的 VR 脚与 CPU_RESET(AB7) 冲突、IO placer 直接失败
- [ ] 若手工编写/修改 MIG prj 文件：必须是**纯 ASCII + UTF-8 BOM + CRLF**，混入非 ASCII 注释会导致 MIG 生成进程崩溃（EXCEPTION_ACCESS_VIOLATION）

**bitstream DRC**
- [ ] IO 留虚的开发阶段：XDC 里 `set_property SEVERITY {Warning} [get_drc_checks UCIO-1/NSTD-1]` 对 write_bitstream **不生效**，须用 pre-hook（见范例 `pre_bitstream.tcl` + build TCL 中 `STEPS.WRITE_BITSTREAM.TCL.PRE` 注册）；正式上板版本应锁全引脚，不需要该 hook

**License**
- [ ] KEY2 必须在 `keys_ready=1` 后写（写 KEY2 才触发比对）
- [ ] AXI-Lite 单 outstanding 前提：经 axi_interconnect 访问即可自动满足；勿用自定义多 outstanding 桥直连 mxc

---

## 12. 实测证据摘要

| 验证 | 结果 | 证据位置 |
|---|---|---|
| OOC 综合（IP 本体） | WNS +1.092 ns，253,047 端点全收敛 | `tv3_ip_core_v1_0/synth/*_timing.rpt` |
| KC705 范例（DCP 集成形态） | bitstream 生成，WNS +0.046 / WHS +0.050 | 范例工程 `vivado/kc705_ex.runs/impl_1/`（客户重建即得） |
| License 流程 | 锁定 0x41 → 错钥拒绝 → 正钥解锁 0x47 | 厂商现板 P4 演练记录 |
| 功能对拍 | 82/82 帧逐位一致（现板端到端） | 厂商验收记录 |

---

*文档版本 v1.0 · 2026-08 · TridentVision 厂商交付*
