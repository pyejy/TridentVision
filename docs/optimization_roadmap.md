# 优化路线图与收益估算（Optimization Roadmap）

> 所有收益估算来自已完成的定量分析文档，非拍脑袋。每项附出处。
>
> *English summary at the bottom.*

---

## 1. 现状基线（全部板上实测）

| 口径 | 值 | 出处 |
|---|---|---|
| 产线 fps（HDMI+画框+OSD） | **9.679** | REARCH_V1_OPTIMIZATION_SUMMARY.md §7.2 |
| 验证线 fps（无显示） | 12.897 | 同上 §4 |
| 帧周期 / 引擎段 | 128.9ms→103.3ms / 73.6ms（5.524M cyc @75MHz） | §7.1/§7.7 |
| 显示税残量 | ~15ms（snapshot 7.7 + stamp 2.2 + 杂项） | §7.7 |

## 2. 候选优化项（按 ROI 排序）

### 2.1 add/ups 通路 burst 化 —— 下一跳首选

- **预计收益：+0.4~0.5 fps**　**工作量：2-3 人天**
- 依据：REARCH 总结 §6#3（已评估未实施）；10 add + 2 ups job 当前走非 burst 通路
- 风险：动引擎数据通路——须过 82/82 硅上 bit-exact 回归 + iverilog 差分（方法论同杠杆 G 先例）

### 2.2 显示税残量回收（snapshot/stamp 调度）

- 残量 ~15ms 中的部分可回收：snapshot 读段摊入 jobs 段有 V1.0 先例（-190ms 手法，见 V1.0 总结 §2）
- 收益上限粗估 ~0.5-1 fps（残量占比小）；需先 bisect 残量构成再动手

### 2.3 引擎 73.6ms 本体 —— 打完工整场后的最终墙

- 显示税打完后引擎占帧 >70%。手段池：
  - 提频：75→100MHz 路径已分析（V1.0 总结 §28.6：瓶颈=DDR 墙钟段 ∝频率反升，非线性收益）
  - Phase 2（16×32 MAC 阵列）：旧口径 +18%，但 P8/REARCH 已砍掉 LDW 等待后**边际收益需重新核算**（V1.0 总结 §3.3）
  - 慢 job 定向：V1.0 慢 job 榜 top8 占引擎段 ~38%（负载形状未变，同序收缩）

### 2.4 杠杆 F：AXI master 多 outstanding —— 暂缓（记录在案）

- 板上 64 态直方图分解：等待拍 71.3% 中 29.8ms 是 BRAM/流水线节拍砍不动，射程内仅 ~34.5ms 且已被 burst 化预吃大半
- 成本 10-15 人天动 `engine_axi_master` 核心通路，82/82 回归风险高 → **ROI 边际，暂缓**（REARCH_FPS_DISSECTION.md §154 行裁决）

### 2.5 结构性降本/瘦身

| 项 | 收益 | 状态 |
|---|---|---|
| 纯逻辑化 v2（去 MicroBlaze） | 省 ~1.25K LUT + 16 BRAM36 | 待拍板（§6#5） |
| A200T 降档 | slice 122.7% → 中值 96.9%（砍 GigE 栈 8,387 slice + snap_pp/xbar 减口 + axil 瘦身），**有条件可部署** | 评估账已算完，需实跑 impl 终验（FPS_DISSECTION 附录 E） |
| ① 已保留的 romdma burst64 余量 | romdma 等待减半已释放但暂未变现——**引擎侧日后提速时自动生效** | 已入库（§7.7#3） |

### 2.6 已知技术债（顺路还）

- romdma `dma_err` 仅单拍脉冲，fw err 检测实质恒过 → 改 sticky（独立改动独立验证，§7.7#2）
- tick 窗分段归因降级（tick_acc 挂相机行计数，相机死=分段计时全死）→ 改 cyc+墙钟（V1.0 遗留 #1）
- 冷启动验收工具已备（coldboot_observe.tcl），待配合断电演练

## 3. 收益-工作量速查

| 优化项 | Δfps 估算 | 人天 | 风险 | 建议 |
|---|---|---|---|---|
| add/ups burst 化 | +0.4~0.5 | 2-3 | 中（数据通路） | **下一个做** |
| snapshot/stamp 残量 | +0.5~1（上限） | 3-5 | 低 | 先 bisect 再定 |
| Phase 2 阵列加倍 | 需重核算 | 15+ | 高 | 挂账 |
| 杠杆 F | 边际 | 10-15 | 高 | 暂缓 |
| 100MHz | 非线性 | 10+ | 高 | 挂账 |
| A200T 降档 | 成本向 | 5+（终验） | 中 | 有需求再做 |

---

## English Summary

Current measured baseline: 9.679 fps production / 12.897 fps validation line, engine 73.6ms per frame, residual display tax ~15ms. Ranked opportunities: (1) **add/ups burst-ification: +0.4~0.5 fps in 2-3 person-days — recommended next**; (2) snapshot/stamp scheduling (up to ~0.5-1 fps, bisect first); (3) the engine's 73.6ms itself (frequency / Phase-2 array widening / slow-job targeting — marginal gains need re-accounting on the new baseline); (4) multi-outstanding AXI master deferred after histogram decomposition (marginal ROI, high regression risk); (5) structural: pure-logic v2 (−1.25K LUT, −16 BRAM36), A200T cost-down path evaluated to 96.9% slice median. Known tech-debt items (sticky dma_err, tick attribution, cold-boot acceptance drill) are listed with sources.
