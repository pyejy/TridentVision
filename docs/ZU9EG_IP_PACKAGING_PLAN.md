# ZU9EG 加密 IP 核封装实施方案（yolo26m/REARCH-v1 引擎）

> 日期：2026-08-12 · 状态：**方案待拍板**（§8 有 6 个决策点需用户确认）
> 目标：将 REARCH-v1 检测系统封装为加密 IP 核，绑定芯片 DNA，运行于 XCZU9EG-2FFVB1156 PL 侧，可嵌入客户项目且不交源码。

---

## 0. 前置依赖（第一件事）

`accel\rtl\` 已随整目录归档至 `D:\backup\accel`。**开工前先把 `D:\backup\accel\rtl` 拷回 `TridentVision_auto_work\accel\rtl`**——两个现有工程与本次移植都以它为源。已盘点：引擎 RTL（engine/mac_array/requant_pipe/silu_lut/topk_pp/snap_pp/engine_rom_dma/pool_feed 等）为纯行为级 Verilog，DSP/BRAM 全部推断式，**零硬核原语依赖**，跨架构移植性良好。

## 1. 封装资产盘点

| 资产 | 移植性 | 处置 |
|---|---|---|
| 引擎内核（engine.v + mac_array + axi_master + axil_cfg + romdma + topk_pp + snap_pp） | ✅ 全推断式 RTL，直接过 | **IP 核心，保留** |
| MicroBlaze 编排（job 调度、状态页、boot） | ⚠️ ZU+ PL 支持 MicroBlaze，需重建子系统 | **保留在 IP 内（推荐，见 §4 决策②）** |
| 固件 main.c + 资产（prog 表/rom_blob/权重 Y26F） | ✅ 与架构无关 | 以 ELF 二进制 + blob 交付 |
| MIG DDR3（7 系） | ❌ 不可移植 | **删**，改挂 PS DDR4（HPC/HP 口） |
| clk_wiz/MMCM、IDELAY/RGMII（GigE 栈）、rgb2dvi/TMDS（HDMI） | ❌ 7 系 IO/时钟原语 | **裁出 IP 边界**（见 §2） |
| tfload（TF 卡加载） | ⚠️ 可移植但接口属客户系统 | 裁出，由 PS 供资产（见 §2） |

## 2. IP 边界设计（推荐方案：加速器内核模型）

客户系统（PS + 自有相机/显示/存储）与 IP 的职责划分：

```
客户 PS 软件                          本 IP（PL）
─────────────                    ─────────────────────────
① 从任意存储读 blob               ┌──────────────────────┐
  （权重+prog+rom_blob 单文件）    │ DNA license 解锁门控   │
② 写 DDR，告 IP 资产基址    ──▶   │ AXI-Lite cfg/license   │
③ 写输入帧到 DDR，doorbell ──▶   │ MicroBlaze 编排        │
④ 等中断/轮询             ◀──    │ engine+romdma+topk     │
⑤ 从 DDR 读检测结果框       ◀──  │ AXI4 master → HPC0     │
   （topk 缓冲 + FPS 状态页）     └──────────┬─────────────┘
                                   AXI4 ──▶ PS DDR4（S_AXI_HPC0/1）
```

**接口定义**：
- `S_AXI_LITE`（控制）：资产基址 ×3、输入帧基址/宽高、doorbell、license key ×3、状态/DNA 读出
- `M_AXI` ×1~2（数据）：128-bit，接 PS `S_AXI_HPC0`（引擎+romdma+topk 全走此口）
- `interrupt`（电平/边沿可选参数）；`clk`/`rstn` 由集成方供（100MHz 起，见 §6）
- 参数：`ENGINE_HZ`、结果缓冲上限、是否启用 snap_pp（默认关，纯调试）

**裁掉**：GigE 相机栈（8,387 slice）、HDMI 显示链、tfload、CDMA 画框路径。客户怎么供帧（GigE/USB/MIPI/文件）与我方无关，只认 DDR 帧缓冲——这也是附录 E 已算过账的裁剪，直接复用其结论。

## 3. DNA 绑定与 license 方案

ZU9EG 片内 DNA = **96 bit**，PL 经 `DNA_PORTE2` 原语读取。

| 方案 | 机制 | 判定 |
|---|---|---|
| A. DNA 常数硬绑 | IP 内烧死一个 DNA，比较不过则锁死 | 一板一编译，**量产不可行**，弃 |
| **B. DNA 派生 key（推荐）** | IP 上电读 DNA → 算出 96bit 指纹（PS 可经 AXI-Lite 读回）；客户把指纹报给我方 → 我方离线脚本 `license_key = HMAC_sha256(fingerprint, 我方私盐)` 取低 96bit → 客户 PS 软件每次 boot 写 key 进 IP → IP 内同算法重算比对，通过才放出引擎复位 | **一固件多板、一板一 key，量产友好** |
| C. 纯时间锁（试用） | 计数器限时，key=全通 | 作为试用档附加项，可选 |

**B 方案要点**：
- HMAC 在 IP 内用硬线逻辑实现（sha256 一轮 ~1.5K LUT，或简化为我方自定义 PRF——强度足够，成本更低）；
- 解锁门控点**散布多处**（引擎复位、romdma GO、topk 写回三处以上同源与），增加网表 patch 难度；
- 未解锁行为：cfg 可读、DNA 可读、引擎永不启动（无半开放调试面）；
- key 交付走线下（邮件/U 盘），PS 侧客户只需 3 次 AXI 写。

**配套防护（建议在交付协议中写明）**：
- 交付形态为**综合后 DCP 网表**（见 §5），无 RTL，比较器逻辑被综合打平进 LUT 海洋，逆向 patch 成本高；
- 客户整板 bitstream 建议启用 ZU+ AES-256/RSA bitstream 加密（eFUSE/BBRAM key），这是客户侧动作，我方提供操作指南；
- 诚实声明：DNA 绑定防"整 bitstream 克隆到别的板子"和"源码外泄"两类场景，不防拥有芯片级逆向能力的攻击者——这是业界所有软绑定的共同上限。

## 4. 移植改造清单

| # | 项 | 内容 | 估时 |
|---|---|---|---|
| T1 | 恢复 RTL | `D:\backup\accel\rtl` → 工作区 | 0.1 天 |
| T2 | 新建 ZU+ 工程 | xczu9eg-ffvb1156-2，重建 BD：Zynq PS（HPC0 使能）+ MB 子系统 + LMB + engine 树 + SmartConnect | 1 天 |
| T3 | 存储通路切换 | MIG ui_clk 200M/128b AXI → HPC0（128b，时钟随 PL 供）；engine_axi_master 直连；地址映射从 0x8000_0000+ 改 PS DDR 低区（0x0~0x7FFF_FFFF），**基址改 AXI-Lite 可配**（fw 改 ~20 行） | 1~2 天 |
| T4 | 时钟/复位 | 删 clk_wiz 依赖，引擎时钟由集成方供（MMCM 留在 IP 外）；异步组约束改为 IP 级 XDC（OOC 用） | 0.5 天 |
| T5 | 裁剪 | GigE/HDMI/tfload/CDMA 移出 IP top；固件删相机等待、画框、状态页显示分支（保留 topk+FPS 计数写 DDR） | 1 天 |
| T6 | DNA/license 模块 | DNA_PORTE2 读取 FSM + PRF 比对 + 多点门控 + AXI-Lite key 寄存器 | 1~2 天 |
| T7 | 仿真验证 | AXI VIP/行为模型替 MIG，跑 golden 82 点对拍 + license 正/反用例（错 key 锁死、对 key 放行、跨 DNA 拒绝） | 1~2 天 |
| T8 | OOC 综合 | `synth_design -mode out_of_context`，资源/时序报告；时序目标首版 100MHz（K7 为 72.73M，ZU+ -2 应有余量，**实测为准**） | 0.5~1 天 |
| T9 | IP 封装 | 见 §5 | 1 天 |
| T10 | 交付物 | 见 §7 | 0.5 天 |

**合计 ~8~12 人天到"封装完成"**；有 ZU9EG 板后再加联调（§8 决策⑤）。

## 5. 加密交付形态

| 形态 | 强度 | 兼容性 | 判定 |
|---|---|---|---|
| **A. OOC 综合后 DCP 网表 IP**（IP-XACT 内嵌 dcp + 集成用 stub） | 最高：无 RTL，逻辑已被综合打平；DCP 为二进制 checkpoint | 客户 Vivado 版本需 ≥ 封装版本（2024.1）；器件族锁定 zu9eg | **主推** |
| B. IEEE P1735 加密 RTL | 高：仅 Vivado 可解密用于综合 | 版本兼容性最好 | 备选（若客户要求 RTL 级集成/跨版本） |
| C. 混淆源码 | 低 | — | 弃 |

推荐 **A 为主、B 兜底**：先出 A；若客户集成环境版本不符再出 B。固件以 ELF 二进制交付（MB 在 IP 内，elf 经 IP 的 `SCOPED_TO_REF` 关联或直接给初始化的 BRAM 内容——封装时用 `write_mem_info`/elf 关联流程，客户零软件工作量）。

## 6. 性能预估（推测，非实测）

- 资源：ZU9EG ≈ 2520 DSP48E2 / 912 RAMB36 / 240 UltraRAM / ~27 万 LUT（以 DS891 为准），现设计核心部分（去 GigE/显示后 ~33K slice 口径）**占比约 1/3，余量充足**；
- 带宽：PS DDR4 + HPC0 128b，有效带宽数 GB/s ≫ 现需求 ~0.4GB/s，MIG 瓶颈整类消除；
- fps：同 72.73MHz 移植预计与验证线同档（12.9fps 级，无显示税）；提到 100~150MHz（DSP48E2 + UltraScale+ 时序余量）**推测 18~26fps**——须 T8 实测收敛确认，不写入承诺；
- 远期可加宽（WGROUP 4→8 或双引擎），DSP 余量 6 倍，作为二期选项。

## 7. 交付物清单

1. `trident_y26m_engine_zu9_v1_0.zip`——IP-XACT 包（DCP 网表 + stub + XDC + 参数 GUI）
2. `tv3_zu9_firmware.elf` + 资产打包工具（权重+prog+rom_blob → 单 blob，含 CRC）
3. 《集成指南》：BD 连线图、地址规划、时钟复位要求、PS 端 5 步驱动流程（含 C 伪码）
4. 《License 流程》：DNA 指纹读出方法（IP 自带 AXI-Lite 读出，客户读数→发我方）、key 生成与写入、试用档说明
5. license_keygen 离线工具（我方留存，不外发）

## 8. 决策点（请拍板）

1. **IP 边界**：是否同意 §2（相机/显示/TF 全裁，PS 供帧供资产，IP 只出检测框）？还是客户要求保留端到端 HDMI 演示能力？
2. **MicroBlaze**：保留在 IP 内（自包含，客户 5 步上手）——推荐；还是删掉改 PS 跑编排（IP 更轻 ~1.2K LUT，但交付驱动+固件源码保护另议）？
3. **License 模式**：B 方案（DNA→key，量产友好）——推荐；是否加 C 试用档？
4. **性能目标**：首版 100MHz 移植即可，还是顺带冲 150MHz（+2~3 天时序攻坚，风险自担）？
5. **有无 ZU9EG 板子**（ZCU102/104 或客户板）可实测？没有则交付 = 仿真级验证 + OOC 报告，上板联调另排。
6. **Vivado 版本**：我方 2024.1 封装，客户集成环境版本是否 ≥2024.1？（决定 §5 走 A 还是 B）

## 9. 风险登记

| 风险 | 等级 | 缓解 |
|---|---|---|
| HPC0 实际延迟/带宽与 MIG 口径差异致 fps 不达预估 | 中 | 首版按 72.73MHz 同档交付，提速档单独验收 |
| 客户 Vivado 版本低于 2024.1 打不开 DCP | 中 | §8-⑥ 先问清；备 P1735 加密 RTL |
| DNA 比对逻辑被网表级 patch（高能力攻击者） | 低 | 多点门控 + DCP 打平 + 合同条款 |
| 无板实测，接口语义与客户 PS 环境有出入 | 中 | AXI 全参数化 + 集成指南评审 + 远程联调窗口 |
