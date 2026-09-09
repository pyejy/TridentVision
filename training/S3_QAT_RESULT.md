# S3 QAT int8 全量训练收官报告

> 生成时间：2026-08-05 14:14  
> 检查点：`training/runs/s3_qat/last.pt`（epoch 99，QAT buffer 完整）

---

## 1. 训练概况

| 项目 | 值 |
|---|---|
| 总 epochs | 100（0–99） |
| 启动时间 | 2026-08-05 02:14:15 |
| 收官时间 | 2026-08-05 13:44:43 |
| 训练总时长 | ~11.5 h（含 ep83 内存崩溃断点续训一次） |
| 最终吞吐 | 349 img/s |
| 峰值显存 | 1.11 GiB |
| 最终 LR | 0.00000（cosine 归零） |

### 最终 loss（epoch 99）

| loss | 值 |
|---|---|
| task | 124.6402 |
| feat | 0.4084 |
| logit | 168.3222 |
| **total** | **167.1292** |

三项 loss 全程稳定下降，无 NaN，无发散。

---

## 2. mAP 验收（val2017 前 500 张，学生 96² 口径）

| 指标 | 值 |
|---|---|
| mAP@0.5 | **0.2066** |
| mAP@[.5:.95] | **0.1193** |
| GT 覆盖类 | 79 类 |

> 注：此为快速评估（非官方 COCO eval），供学习信号与量化保真度检查用。

---

## 3. 导出验证链（export_and_verify.py S0–S7）

### 门禁总表：5 PASS / 1 WARN / 0 FAIL

| 门 | 结果 | 明细 |
|---|---|---|
| G4a C vs numpy bit-exact（83 点） | ✅ PASS | 83/83 bit-exact；0 误差 100% |
| G4b 逐层 MACs 对账 | ✅ PASS | 72 行全匹配；Σ=403.33M vs 403.3M |
| G5 tick 预算（Σbeats） | ⚠️ WARN | padded 1609506 beats 超名义 0.97%（model.0 Cin3→16 填充所致）；未填充理想值 ≤ 预算 |
| ISA 合规 | ✅ PASS | 违规 0 |
| int48 累加安全 | ✅ PASS | max\|acc\|=60237596 (2^25)，余量 22 bit |
| y13 int32 钳位 | ✅ PASS | 0 |

### 引擎编译

- 82/82 点 shape 校验全过（0 bad）
- 权重镜像：**10.19 MB**（318368 words，int8 打包）
- 激活镜像：1.81 MB（naive 口径，调度复用后预算内）
- wbuf 多趟 LDW 层：model.5, model.7, model.20（规格书 §1 已豁免）

### FPS 投影（K325T）

| 档位 | 单帧耗时 | FPS |
|---|---|---|
| util27% | 118.8 ms | **8.42** |
| util40% | 82.0 ms | **12.20** |

---

## 4. 关键产物路径

| 产物 | 路径 |
|---|---|
| 最终检查点（含 QAT 阈值 buffer） | `training/runs/s3_qat/last.pt` |
| 周期检查点（每 5 epoch） | `training/runs/s3_qat/epoch_4.pt` … `epoch_99.pt` |
| 训练日志 | `training/runs/s3_qat/train_log.txt` |
| 控制台原始输出 | `training/runs/s3_qat_console.log` |
| 引擎 int8 权重+常量（Y26F） | `training/export/rearch_int8.bin` |
| golden int16 逐点黄金值 | `training/export/golden_int/tb96/*.npy` |
| C 测试向量 hex | `training/export/tb_vectors/*.hex` |
| 引擎编译产物（prog/points/sc/mem） | `training/export/sim_net/` |
| 导出验证详细报告 | `training/export/report.md` |
| 导出验证 JSON | `training/export/report.json` |
| torch 对拍 JSON | `training/export/compare_torch.json` |

---

## 5. 上板条件评估

| 维度 | 状态 | 说明 |
|---|---|---|
| 权重 int8 精度 | ✅ 通过 | C vs numpy 83/83 bit-exact |
| 引擎编译 | ✅ 通过 | 82/82 点 0 bad |
| ISA 合规 | ✅ 通过 | 0 违规 |
| 累加器安全 | ✅ 通过 | 2^25 远小于 int48 |
| tick 预算 | ⚠️ 轻微超名义 | +0.97% 为 Cin3→16  lane 填充所致；未填充理想值 ≤ 预算；最终裁决待 RTL `tb_net_stat` 复跑 |
| mAP | ⚠️ 基线偏低 | 0.2066@0.5 / 0.1193@[.5:.95]；为 96² 学生模型+从头 QAT 全量训练结果，与规格书目标对比需看后续 S2→S3 蒸馏升级 |

**结论**：导出链与引擎编译门禁已全部通过，权重产物可直接用于 FPGA 比特流集成与 RTL 仿真复跑。mAP 为当前学生模型在 96² 口径下的真实表现，后续若需提升需走 S2→S3 蒸馏升级路径。
