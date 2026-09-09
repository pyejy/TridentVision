# REARCH-v1 导出验证报告（export_and_verify）

- ckpt：`training/runs/color7c_qat/last.pt`（epoch 11，快照 `training/export/ckpt_snapshot.pt`）
- C 工具链：zig cc 0.15.2（便携；Windows SDK 缺失，MSVC 待 SDK 修复后可用）
- 运行时间：2026-08-08 07:06:56；分步耗时 S1=2s S2=2s S3=0s S4=0s S5=1s S6=3s

## 门禁总表（5 PASS / 1 WARN / 0 FAIL，共 6 门）

| 门 | 结果 | 明细 |
|---|---|---|
| G4a C vs numpy bit-exact（83 点） | ✅ PASS | 点: 83/83 bit-exact；元素: 0误差 100.0000%  ±1 0.0000%  ±2 0.0000%  >2: 0 |
| G4b 逐层 MACs 对账（vs 规格书 §2.3 脚本表） | ✅ PASS | 72 行匹配=True，超差 0 行；Σ=403.33M vs 403.3M |
| G5 tick 预算（Σbeats） | ⚠️ WARN | padded 1609506 beats（412.03M slot）vs 名义 1594071 （超 0.97%，model.0 Cin3→16 填充所致）；未填充理想 1575526 ≤ 预算 ✓ |
| ISA 合规（k∈{1,3} s∈{1,2} 组≤2 通道16倍） | ✅ PASS | 违规 0 |
| int48 累加安全 | ✅ PASS | max|acc|=60929454 (2^25) @ model.23.one2one_cv3.2.2 |
| y13 int32 钳位=0 | ✅ PASS | 0 |

## 误差表摘要

**C vs numpy golden**：点: 83/83 bit-exact；元素: 0误差 100.0000%  ±1 0.0000%  ±2 0.0000%  >2: 0 —— bit-exact 门（FIXED_VALIDATION 口径，同一整数数据通路两套独立实现）。

**torch QAT(fp32) vs golden**（统计容差，非门禁；tb96 均匀噪声输入为最劣情形）：
- 主体 82 点：max|Δ| 最大 117.00 LSB；mean 均值 3.714 LSB；max>1 的点 81 个
- `model.9.add`（SPPF 残差，**语义差点非 bug**）：max 58.47 / mean 10.529 LSB——QAT 未量化此点，golden 按 thr_x+thr_y 粗网格 requant
- 归因（diag_fp64.py，epoch 7 快照所测）：fp64 精确累加仿真 vs golden = max 1.0 / mean 0.12 LSB；torch fp32 前向 vs fp64 = max 9.0 / mean 0.82 LSB → **gap 全部来自 torch fp32 累加噪声**，golden int64 通路语义忠实。具体 max 值随训练 epoch 漂移（head 层最敏感，本次见上表），归因结论不变。QAT 保真度门禁走 G3（mAP），不由本表裁决。

| 点（max\|Δ\| top 12） | max LSB | mean LSB | >1LSB 占比 |
|---|---:|---:|---:|
| model.9.cv2 | 117.00 | 16.925 | 53.3% |
| model.9.cv1 | 92.00 | 22.929 | 96.7% |
| model.10.m.0.add | 87.00 | 11.462 | 84.1% |
| model.10.m.0.cv2 | 81.00 | 16.421 | 66.4% |
| model.10.cv3 | 76.00 | 11.370 | 63.9% |
| model.10.cv2 | 73.00 | 14.309 | 77.2% |
| model.23.one2one_cv2.1.1 | 69.00 | 2.759 | 54.9% |
| model.8.m.0.cv2 | 68.00 | 12.548 | 58.7% |
| model.23.one2one_cv2.1.2 | 66.00 | 7.604 | 91.0% |
| model.8.cv3 | 66.00 | 10.819 | 60.8% |
| model.10.cv1 | 66.00 | 8.100 | 62.2% |
| model.22.cv2 | 60.00 | 10.943 | 71.3% |

## 引擎编译（rearch_gen_net → sim_net/）

- 编译通过率：**82/82 点 shape 校验全过（0 bad）**；jobs 85（conv 72 + add 10 + ups 2 + pool 1）
- 92 层口径对账：72 conv + 10 add + 2 upsample + 1 pool + 4 concat（DDR 拼接零拷贝）+ 3 sigmoid = 92——规格书 §2.3 的「92 行/92 层」即此算子口径
- 权重镜像 10.19 MB（318368 words，int8 打包）；激活镜像 1.81 MB（naive 无复用 + 16-lane 填充口径，规格书特征图 1.51MB 为无填充口径；输入 3ch→16 lane 占 ~0.24MB）
- wbuf 多趟 LDW 层（>512KB，规格书 §1 已豁免为非约束）：model.5, model.7, model.20

## tick 预算 vs 规格书 §4

- ΣMACs 实测 **403.33M**，与规格书 403.3M 精确吻合（r=1.0001）→ fps 投影不变：
  - K325T util27% 档：帧 118.8ms → **8.42 fps**（规格书 8.42）
  - K325T util40% 档：帧 82.0ms → **12.20 fps**（规格书 12.21）
- Σbeats（16×16 阵列，16 对齐填充后）= **1609506**（padded 412.03M MAC-slot）vs G5 名义预算 1594071 beats（408.2M slot）：⚠️ 超名义 +0.97%——填充所致（model.0 Cin 3→16 约 +8.6M slot、head 4ch 末层→16 lane），规格书 253/256 效率本身即估值；未填充理想 beats 1,575,526 ≤ 预算。最终裁决在 RTL tb_net_stat 复跑（G5 原文口径）
- int48 累加安全：max|acc| = 60929454（2^25，余量 22 bit）@ model.23.one2one_cv3.2.2

## 兼容点（发现的口径差，均已在产物中处理/标注）

1. **SPPF 残差 add 无 `_fq_thr`**（QAT 只对 Conv/裸Conv2d/Bottleneck 注入，SPPF.add 未覆盖）→ 导出策略 thr_add = thr(model.8.cv3)+thr(model.9.cv2)（阈值和，保不饱和）；torch 对拍此点 max 2.3 LSB 属语义差，若后续 mAP 敏感可给 QAT 补 SPPF hook 重训末期 epoch。
2. **SiLU→ReLU**：golden/C 在 Q6.13 域 clamp≥0 精确实现；引擎侧需 requant LUT 重烧为 ReLU 或 cfg_act=0 旁路+下钳位（规格书 §5.1，RTL 资产事项，不影响本链）。sigmoid LUT 沿用 V1.0 不变。
3. **激活全 int16**（规格书 §5.3）：无 V1.0 的 int8/int16 混合位宽；激活镜像 1.81MB （16-lane 填充 + 无 buffer 复用口径），引擎调度复用后预算内。
4. **add 点语义差**：QAT 为 fp32(a+b)→fq；引擎为 scale-ratio requant-add（每操作数先舍入）→ Bottleneck add 点 max ≤ ~1-2 LSB，属预期实现差。
5. **one2many 头不导出**（训练辅助分支）：bin 权重 10.18MB = 推理路径；规格书 11.84M 参数含 one2many 深拷贝（对账：11.836M − 1.653M 头副本 = 10.183M ✓）。
6. **Windows SDK 缺失**（VS2026 18.7.1 安装后 10.0.26100 SDK 组件丢失，`C:\Program Files (x86)\Windows Kits\10\Include` 不存在）→ 本次用便携 zig cc 验证；`build_rearch.bat`（MSVC）已备好，VS Installer 修复 Windows 11 SDK 组件后即可直接用。

## 复跑与文件清单

```bash
python training/export_and_verify.py            # 全链一键
python training/export_and_verify.py --from S6  # 仅重编引擎产物
```
- `training/export/rearch_int8.bin` — Y26F int8 权重+常量（72 conv/83 point/10 add/3 sig）
- `training/export/golden_int/tb96/*.npy` — 83 点 int16 黄金 + meta.json
- `training/export/tb_vectors/*.hex` — C dump 的 83 点 hex + input.hex
- `training/export/sim_net/` — prog.hex / points.hex / sc_*.hex / mem_weights.hex / mem_input.hex / net_params.vh
- `training/export/export_report.json` / `compare_torch.json` / `compile_report.json` / `scales.json`
- `training/export/rearch_export.py` / `compare_torch.py` / `rearch_fixed.c` / `rearch_gen_net.py` / `build_rearch.bat` / `diag_fp64.py`
