# YOLOv26m FPGA 检测系统 V1.0 总结

**日期**：2026-07-28　**版本**：V1.0（P8 版，冻结态）　**载体**：Xilinx Kintex-7（xc7k325tffg676-2）+ MicroBlaze　**备份**：`backups/backup_v1_yolov26m_p8_20260728/`（目录 + 62.8MB zip，含 MANIFEST 可恢复自查表）

---

## 1. 项目全貌

### 1.1 目标

在成本敏感的 7 系列 FPGA 上实现 YOLOv26m 目标检测的**端到端实时流水线**：工业相机进、HDMI 出、画面实时叠加检测框。输入 96×96 检测窗口（相机 640×480 内 crop），模型为 int8 量化 YOLOv26m（backbone+neck+one2one 检测头，权重 20.4MB），全程无 PC 参与。

### 1.2 系统架构（V1.0 实际形态）

```
海泰 HT-GE34GC 相机（GigE Vision，640×480@16.5fps）
   │ GVSP UDP → FPGA gige/（GVCP 控制器：Discovery/配流/心跳自动重初始化）
   ▼
GVSP 解包 → g2d 写 DDR3 三 bank（0x8C00_0000 起，MIG x32）
   ▼
MicroBlaze 固件（tv3h_fw.elf，主循环）
   ├─ crop PL（cam bank → 96×96 输入窗，PF_CYC 实测 ~7ms 档）
   ├─ **推理引擎：139 job 静态程序表**（prog_table.h，accel/rtl）
   │    AXI4 主控 + MAC 阵列（385 DSP）+ 行缓冲/权重暂存（345 BRAM36）
   │    LDW 长 burst 权重装载 / WR burst16 写回 / ROM DMA 直灌（P8 新增）
   ├─ snap_pp PL：CLS→sigmoid→g_zall 直灌；BOX 位精确整数乘（fmul_u16_bits）
   ├─ finish：topK/NMS/decode（MB，藏进引擎等待环）
   └─ stamp_dets：白框+OSD 叠加到显示 bank
   ▼
frame_reader → FIFO → TMDS（rgb2dvi）→ HDMI 640×480@60 → 采集卡/显示器
```

地址骨架：输入区 0x8000_0000 / 权重 0x8008_0000 / 激活 0x8200_0000 / rom 0x8A00_0000 / 相机三 bank 0x8C00_0000 / SCRATCH 探针 0x8C30_0000。

### 1.3 当前性能（板上实测，2026-07-28，75MHz）

| 指标 | 数值 | 口径 |
|---|---:|---|
| **整帧周期 / fps** | **312.5ms / 3.200** | fps60 三采样全一致（192 帧/60s） |
| 引擎段 | **244.9ms**（Σcyc 18,365,708 clk） | PL cyc 计数，JOBTOT 139 job 榜自洽 |
| 非引擎段 | **67.6ms**（crop/snapshot/finish/stamp/printf） | 差值归因 |
| 检测正确性 | 四帧闸门 4/4 PASS | 134 点 bitexact + person_best 同分同框 |
| 显示健康 | torn=0 / P1=0 / P5=0 / lost=0 | analyze6 600 帧 + §24.4 掩膜复核 |

---

## 2. 性能轨迹总表（0.2 → 3.2 fps，16×）

每一跳均为板上实测值，手段见右列；详细实录见 accel/M4C_INTEGRATION.md 对应章节。

| 阶段 | fps（帧周期） | 手段 | 章节 |
|---|---:|---|---|
| M5b 起步 | 0.20 | 首版固件执行器 + 软算后处理 | M5b 末段 |
| Phase 1a | 0.20→0.5 | 权重突发读通道（AXI burst 装载） | Phase 1 |
| Phase 1b | 0.5→0.6 | OT 合并 n_g=4（激活重读÷4）+ 激活 burst8 | Phase 1b |
| Phase 1d | 0.6→0.874 | ROM 装载幽灵破案 + RLE 稀疏流 + sigmoid/crop fw 优化 | Phase 1d |
| 1d 后半 | →1.05 | snapshot 读段摊入 jobs 段（-190ms） | 同上 |
| 1d-I v3 | →1.299 | ROM 离线差分装载（873→775ms） | 12.6 |
| P0-E+C1 | →1.408 | finish 切块藏入等待环 + g_zall 转置 | §15 |
| P1 | →1.449 | crop DMA 化（PL 接管裁剪） | §17 |
| P3a | →1.587 | pool_feed 池化直灌（PL，crop 段 9.0ms） | §19/§20 |
| P3b | →1.667 | snap_pp PL 接管 CLS→sigmoid→g_zall（600ms） | §21 |
| P7 60MHz | →2.00 | 50→60MHz 提频（R10 66.7 全绿） | §24/§27 |
| P7 75MHz | →2.40 | 60→75MHz（R11 终态，引擎 432→308.7ms；精确解+ FREQ_HZ 对齐三件套） | §27/§28 |
| **P8（V1.0）** | **→3.20** | **LDW 长 burst + ROM DMA 直灌 + WR burst16 + BOX 位精确整数乘（引擎 308.7→244.9ms，帧 417→312.5ms）** | **§30** |

并行战线（不为 fps、为显示质量）：P4 撕裂/闪烁修复 → P5 顶部行块右旋根治 → P6 水平环绕 wrap 根治（§24-§26），把"能看"打磨到"耐看"：torn 8→0、P1/P5 归零、lost 归零。

**方法论要点**：提速从来不是一拍脑袋——先流量账（weight_traffic.py 拟合 139 job 权重/激活流量），再选方案（A/B/C/D 矩阵），实施必带闸门。瓶颈迁移路径清晰：引擎→后处理→snapshot→crop→显示→再回到引擎搬运（LDW/WR/ROM）。

---

## 3. 延迟分解现况（312.5ms 整帧）

### 3.1 引擎段 244.9ms 内部（P8 实测，JOBTOT 末帧逐 job PL 拍）

- 慢 job 榜 top8 = **12/25/126/78/13/24/118/120**（与 §28.2 R11 基线完全同序）：job12 12.65ms / job25 12.46 / job126 11.34 / job78 11.19 / job13 10.82 / job24 10.31 / job118 9.88 / job120 9.82，合计占引擎段 ~38%。
- 负载形状不变、单单变快：P8 的四项搬运优化（LDW/WR/ROM/BOX）均匀地缩短了每个 job 的等待成分，未改变算力分布。

R11 基线内部构成（§28.2，P8 各成分按比例收缩）：MAC4 有效 beat 60.15ms（19.5%）、FILL 行装载 50.86（16.5%）、RMW 47.53（15.4%）、RQ 42.04（13.6%）、WR 40.01（13.0%）、LDW 38.55（12.5%）、FEED 15.04、ADD 9.37、UPS 3.00、ATTN 1.38、POOL 0.56。mem 等待合计 110.2ms（35.7%）= 互联/CDC 固定 ~4.06M clk + DDR 墙钟 ~56ms。

### 3.2 非引擎段 67.6ms（P8 差值归因）

ROM 装载（DMA 直灌，回退事件=0，设计档 ≤10ms）+ 簿记/管理缝 ~38ms + Snapshot ~19.5ms（BOX 定点化后 ~9ms 档）+ printf ~7.4ms + stamp ~2.5ms。finish 23ms / crop 7-9ms 与引擎 busy 并行遮蔽，不占帧。

### 3.3 下一步削减点（§28.5 结论，未实施）

Phase 2（16×32，it 减半）按 R11 口径重核算：帧 417→352ms / fps 2.84（+18%，util 反降至 12.4%）——收益缩水主因是 LDW 等待与 mem 固定段不随 it 减半；P8 已把 LDW/WR 砍过一轮，Phase 2 在当前基线上的边际收益需重新核算。

---

## 4. 验证方法学（V1.0 质量地基）

| 手段 | 内容 | 作用 |
|---|---|---|
| **四帧闸门** | fid2/3/4/5 实片帧注入 → 134 对拍点 bitexact（vs C-fixed golden live_pts*）+ person_best 同分同框 | 功能正确性的金判据，iverilog 侧（43 段×4 帧）与板上（inject_score→check_live→decode_gdets）双层 |
| **三判据** | analyze6 600 帧：P1 单帧异常 / torn-by-halves / P5 顶行错位；§24.4 掩膜目检法复核伪影（overlay 亮像素掩除重判） | 显示链路结构性健康 |
| **fps60 三采样** | 60s×3 墙钟 Δinfer，±0.008 精度 | 帧周期官方口径（JTAG 高频轮询会污染 AXI，只能稀疏采样） |
| **N=5 烧板协议** | 重配置→重灌→fw 起跑→闸门 全链 5 次复现 | 烧板瞬态稳定性 |
| **fmul 穷举** | 196608/196608 bit-exact（fw/verify_fmul_bits.py） | P8 BOX 整数乘的算法级证明 |
| **单元 tb** | tb_axim_wr 5/5（B15 背靠背/RD63 等）、rom_dma EDGE4K | 闸门路径覆盖不到的主控写通道 |
| JOBTOT 慢 job 榜 | 139 job 逐 job PL 拍 | 负载形状回归（同序即无行为漂移） |

**铁律**：任何 RTL 改动 = 仿真四帧全绿 + 板上四帧全绿 + 三判据回扫 + fps60 三采样，缺一不可报。判据与一条干净实验矛盾即让位（§MMU 冤案教训）。

---

## 5. 坑与教训精选（8 条，详录见 M4C_INTEGRATION.md §30.6 及各章坑记录）

1. **烧板瞬态三件套**：`fpga -f` 重配置期 MIG 刷新中断 → DDR 权重/rom 14~16% bit 翻转（坏描述符喂出引擎真挂死）→ 每次烧板必走 burn_b14.tcl 全量重灌；dow 前必 `rst -processor`（跑飞 MB 带野总线进固件=假挂死）；cam_pwr 低有效（reg=3 保供电）。
2. **MMU 冤案**（七轮调试）：SmartConnect MMU 段表曾被多条独立证据指向为 UART 静默根因——diag9 一条 0x00600008 镜像即证伪：真因是预灌从未落盘（xsct mwr -bin 静默零执行），"读回校验通过"全是 LMB 自洽。**任何理论遇一条干净反证必须让位；写后读回要在另一个地址空间做。**
3. **bootloop/ctors 假象**：.vectors 缺席或 elf 未落盘时 MB 从全零 LMB 跑飞（或跑 Vivado 内置 bootloop），表现为"程序在跑但 UART 静默"——判固件死活先看 vectors 与 .text 是否真在 DDR。
4. **wrap 三部曲**（§23-§26）：画面撕裂→顶部行块右旋→水平环绕，三个症状三个根因（overlay 重绘伪影/topup 门控/FIFO 溢出丢拍+flush 抢弹），逐层剥离三周；度量特异性必须目检复核（torn 度量会把框重绘报成拼接）。
5. **peadd 饱和位宽不一致**（RTL ±32767 vs C ±127）：单帧全灭级功能 bug，靠 fid=4 注入帧"全灭"现象二分定位；**RTL 与 C 参考模型的边界语义要逐位对齐，不能目测。**
6. **ROM 装载幽灵**：帧预算里 ~400ms 长期未归属，最终定位为 rom_blob 差分装载的隐性开销——**帧预算必须有全量账（tick 分段），幽灵段永远存在只是没编号。**
7. **JTAG 轮询污染**：密集采样把帧 417→495ms（AXI 挤占）——观测者效应在总线级系统是真的，墙钟测量只能稀疏采样。
8. **相机 GVCP 窗口 + 空绿陷阱**（§30.6-9/10）：烧板停滞期相机错过 PL 发现窗 → 显示冻结 → analyze6 对全同帧报"三判据全绿"。**采集类判据先验活（B std≠0、帧差≠0）再判读。**tick 链挂在相机行计数上，相机死=全部分段计时死。

---

## 6. 资源与时序现况（P8，75MHz）

| 项 | R11 基线 | P8 | 说明 |
|---|---:|---:|---|
| Slice Registers | 88,692 | 93,722（+5,030） | out_buf 4096 FF + 控制（利用报告另一口径行：88,767） |
| Slice LUTs | ~106K 档 | 106,059（另一口径行：103,886） | 同档 |
| BRAM36 | 345 | **345（+0）** | out_buf 走 FF 未占 BRAM |
| DSP48 | 385 | **385（+0）** | 持平 |
| 总账 WNS | -4.019 | **-3.678**（改善） | 最差路径属 §27 跨域功能免疫族 |
| clk_wiz_sys 域 | — | **-1.485**（R4 旧值 -1.773，不恶化） | 75MHz 主域 |
| clk3 视频域 | — | 无 failing | ✓ |
| 保持 | — | WHS +0.053 / THS 0 | 干净 |

器件占用比（K325T：LUT 203,800 / FF 407,600 / BRAM36 445 / DSP 840）：LUT ~52%、FF ~23%、BRAM 77.5%、DSP 45.8%。**BRAM 是最紧资源。**

---

## 7. 遗留清单

| 项 | 状态 | 说明 |
|---|---|---|
| tick 窗分段归因降级 | 待修 | tick_acc 挂相机行计数，恢复后量化异常（S10=S11=S13）；分段计时改用 cyc+墙钟过渡 |
| ROM/WR/LDW/BOX 单项 ms 无板上直读通道 | 待补 | 收益目前以段级差值+慢 job 榜佐证 |
| Phase 2（16×32） | 评估毕未实施 | P8 基线上边际收益需重核算 |
| 100MHz 路径 | §28.6 分析毕 | 瓶颈=DDR 墙钟段（∝频率的反升段） |
| 亮场景三判据复测 | 待做 | 本轮 B=33.8 暗场景，dets 临界闪烁致度量噪声偏多（掩膜复核已判全绿） |
| AXI SmartConnect CW 只读告警 | 观察 | BD 41-737 DATA_WIDTH 只读（与 S01-S03 同类，无碍） |
| 降本迁移（Artix 评估） | 见 accel/COSTDOWN_ANALYSIS.md | K325T→A200T/A100T 可行性 |
| 模型 lite 化 | 见 accel/LITE_EVAL.md | 三改 FPGA 端收益评估 |

---

## 8. 一句话给接手的工程师

这套系统的正确性不靠运气：139 job 程序表是唯一定义，四帧闸门是金判据，三判据管显示，fps60 管速度；改任何东西之前先读 M4C_INTEGRATION.md 的坑记录——那里每一条都是用整晚换来的。
