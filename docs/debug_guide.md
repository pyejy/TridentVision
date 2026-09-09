# 调试指南（Debug Guide）

> 板级调试三板斧：DDR 状态页轮询（主）、UART 日志（辅）、ILA（深潜）。
> REARCH 线起 UART 已降级为事件通道——帧率/对拍全部走 DDR 状态页，不依赖 UART（背景：时钟切 72.73MHz 后 UART 监听异常，决策不深查，见 REARCH_V1_OPTIMIZATION_SUMMARY.md §3#6）。
>
> *English summary at the bottom.*

---

## 1. 观测通道总览

| 通道 | 地址/接口 | 用途 |
|---|---|---|
| DDR 状态页 | `0x83F00000` | 帧率轮询（无需 UART，REARCH 主口径） |
| 逐 job 统计 | `0x83F00100`（85×2 u32） | 慢 job 榜 / 负载形状回归（同序即无行为漂移） |
| SCRATCH 探针 | `0x8C300000` 起（SCRATCH[i]） | 自定义控制/观测字（bisect、GUARD、计数） |
| dbg_bus 行计数 | `0x44A00048`（DBG48） | 相机行计数/停驻检测源 |
| UART 115200 | 事件行（boot/GUARD/ERR） | 关键事件留痕 |
| ILA | Vivado hw_ila | 信号级深潜（注意 §6 观测者效应） |

## 2. 状态页与 SCRATCH 布局（实测使用位）

| 字 | 含义 | 判读 |
|---|---|---|
| 状态页 `0x83F00000` | 帧计数/帧率字段 | 60s 窗 Δinfer = fps 官方口径（fps60 三采样 ±0.008） |
| `SCRATCH[0]` | boot 自增计数 | ≥30 且 [7]=0 → 连续推理健康（固化验收条件） |
| `SCRATCH[7]` | bisect 控制字 | **boot 必须自清 [4..39]**——DDR 上电残留曾置位 [7] 旁路检测流水线（硅上实证）；bit3=1 时 stamp_dets 强制 0 |
| `SCRATCH[32]` | GUARD active | 1=病态期（画框冻结中） |
| `SCRATCH[35]` | GUARD 停驻率 EMA | 0..4096；>2048 累计 4000 poll(≈2.3s) 进入，<1024 累计 8000 poll(≈4.7s) 解除 |
| `SCRATCH[36]` | GUARD 进入次数 | 相机病态事件计数 |

## 3. UART 日志字段解读

现行固件（`fpga/stage3_hdmi/fw/src/main.c`）事件行：

| 行 | 含义 |
|---|---|
| `=== TridentVision stage3_hdmi fw REARCH-v1+GUARD: live pipeline (N jobs) ===` | boot 横幅，N=程序表 job 数 |
| `[BOOT] wait TF load ...` / `[BOOT] TF terminal: done=...` | TF 加载等待/终态（done=1 放行） |
| `[BOOT] rom_rle table OK -> per-frame DMA load` / `ABSENT` | RLE 表自检；FATAL 则镜像版本不符 |
| `[LUT] fill+selfcheck PASS (3x64K @0x8A100000)` / `FAILED bad=...` | SiLU/exp LUT 填充自检 |
| `[M5b] mac=<拍> tot=<拍> util=<‰>` | 引擎 tick 统计（@75MHz 换算 ms；M5b 为历史命名沿用） |
| `B<tag` / `E>tag` | 固件段 bracket（calib 等耗时段开始/结束配对） |
| `[JOB n] ERR/TIMEOUT (mode m)` | 引擎 job 错误/超时 |
| `[SN]/[TK]/[PF] ERR sticky c=%08x` | snapshot/topk/pool_feed 错误 sticky 位变化 |
| `[GUARD] ENTER cam-sick: freeze stamping (ema=... enters=...)` / `EXIT cam healthy` | 病态防护状态翻转（仅翻转时打一行） |

> **历史口径**：V1.0 时代帧尾 5 个单字符分段标记（J/C/F/S/B 类）已在 REARCH 优化 ④ "printf 抽帧"中删除（帧尾 ~90B@115200≈7.8ms 阻塞税，实测 +5.2% fps），历史格式见 [ENGINE_FPS_DISSECTION.md](ENGINE_FPS_DISSECTION.md)。

## 4. GUARD 病态防护（设计要点，main.c §GUARD 段）

- **检什么**：相机行计数停驻率 EMA（τ≈256 采样≈150ms；`lc==479` 停末行视为停驻样本）
- **怎么判**：EMA>2048 且持续 4000 poll（≈2.3s）→ 进入；EMA<1024 且持续 8000 poll（≈4.7s 回差）→ 解除
- **进后做什么**：`stamp_dets` 早退（禁戳新框）——拆除"幻影完成→戳框→焊回输入→框生框"反馈回路；推理/crop/FPS 戳照常
- **实证**：病态期 shown=0、输入框消退、识别维持 10.2fps 不雪崩（见[相机病态案例图](images/camera_pathology.png) 与 [gige_debug_summary.md](gige_debug_summary.md) 第十九章）

## 5. ILA 使用要点

- ILA 触发/抓取脚本：`fpga/stage3_hdmi/tools/`（grab_ila*.tcl、ila_trigger_*.tcl）
- CSV 分析：`tools/analyze_ila*.py`
- **铁律**：ILA 挂载本身吃时序余量——时序临界构建建议先 elab 检查（`check_elab_ip3.tcl`）再挂 ILA

## 6. 观测者效应与判据纪律（血泪）

1. **JTAG 密集轮询挤占 AXI**：帧 417→495ms（实测）——墙钟测量只能稀疏采样
2. **采集类判据先验活**：相机死掉时全同帧会让"三判据全绿"（空绿陷阱）——先判 B std≠0、帧差≠0
3. **写后读回要在另一个地址空间做**（MMU 冤案：LMB 自洽的"读回通过"全是假象）
4. **判据与一条干净实验矛盾即让位**

---

## English Summary

Primary observability is the DDR status page (`0x83F00000` frame counters; per-job stats at `0x83F00100`) plus SCRATCH probes (`0x8C300000+`): `[0]` boot liveness, `[7]` bisect control (boot must clear [4..39] — DDR residue once bypassed the pipeline), `[32]/[35]/[36]` GUARD state/EMA/enter-count. UART (115200) now carries events only: `[BOOT]`, `[LUT]`, `[M5b] mac=... tot=... util=‰` tick stats, `B<tag`/`E>tag` brackets, `[JOB n] ERR/TIMEOUT`, `[SN]/[TK]/[PF] ERR sticky`, `[GUARD] ENTER/EXIT cam-sick`. The legacy per-frame single-letter markers (J/C/F/S/B) were removed by optimization ④ (+5.2% fps). GUARD freezes box-stamping when the camera wedges (line-counter dwell EMA, 2.3s enter / 4.7s exit hysteresis). Respect the observer effect: dense JTAG polling inflates frame time 417→495ms; validate aliveness before trusting image-based criteria.
