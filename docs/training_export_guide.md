# 训练与导出指南（Training & Export Guide）

> 从官方 yolo26m 权重到 FPGA int8 部署镜像的完整链路。全程在 PC 完成。
>
> *English summary at the bottom.*

---

## 1. 依赖与环境

- Python 3 + PyTorch + CUDA（训练机实测 349 img/s @ batch=64）
- ultralytics（yolo26）：**本仓库不含其源码**——按 AGPL-3.0 从官方仓库获取；`yolo26m.pt` 预训练权重（44MB）见 Release 附件
- **不改 ultralytics 本体**：全部模型改动由 `training/patches.py` 在运行时 monkey-patch 注入：
  - `Conv.default_act → ReLU`（SiLU 占 RQ tick，换 ReLU）
  - `DetectFPGA`（reg_max=1 无 DFL/softmax 检测头，损失改 CIoU）
  - `C3FPGA`（C2PSA 注意力块 / C3k2 → 统一 C3 瓶颈块，attention matmul 超引擎 ISA）
- 数据集：COCO（`coco_fpga.yaml`，118,287 图）；快速冒烟可用内置色块数据集（`colorblocks*.yaml` + `gen_color_dataset*.py`）

## 2. 训练

```bat
cd training
python train_fpga.py          :: FP32 基线（可选）
python qat.py                 :: int8 QAT 主流程
```

QAT 要点（实测口径，见 [README.md 训练章](../README.md) 与 S3_QAT_RESULT.md）：

- **int8 QAT 从第一天介入**（禁后训练量化）：W int8 逐通道对称 / A int16 对称（引擎口径）
- 100 epochs / ~11.5h / 349 img/s；每 5 epoch 周期存档，`runs/s3_qat/last.pt` 收官
- 崩溃续跑：构建 Vivado 时主机内存挤占曾致 ep83 崩溃——ckpt 续跑即可；构建永久 `-jobs 4`
- 收官 mAP@0.5 = 0.2066（96² 口径，val2017 前 500 张快评；教师 0.2229）
- 收敛曲线：![QAT 收敛](images/qat_convergence.png)（`docs/scripts/qat_epoch_log.csv` 为实测提取数据）

## 3. 导出与 6 门禁验证

```bat
python training/export_and_verify.py            :: 全链一键
python training/export_and_verify.py --from S6  :: 仅重编引擎产物
```

6 门禁（实测结果：5 PASS / 1 WARN / 0 FAIL，明细见 `training/export/report.md`）：

| 门 | 内容 | 结果 |
|---|---|---|
| G4a | C vs numpy bit-exact（83 点，同一整数数据通路两套独立实现） | ✅ 83/83，0 误差 |
| G4b | 逐层 MACs 对账（vs 规格书 §2.3） | ✅ 72/72 行，Σ=403.33M vs 403.3M |
| G5 | tick 预算（Σbeats） | ⚠️ 填充后超名义 +0.97%（model.0 Cin3→16 lane）；未填充理想值 ≤ 预算 |
| ISA | 算子合规（k∈{1,3} s∈{1,2} 组≤2 通道16倍） | ✅ 0 违规 |
| int48 | 累加安全 | ✅ max\|acc\|=2^25，余量 22bit |
| y13 | int32 钳位 | ✅ 0 |

产物（`training/export/`）：

- `rearch_int8.bin` —— **10.19MB Y26F int8 权重+常量**（72 conv / 83 point / 10 add / 3 sig；首字 0x00FBCFEE）
- `scales.json`、`export_report.json`、`compile_report.json`、`compare_torch.json`
- `rearch_fixed.c` —— 导出同构 C 参考（bit-exact 黄金实现）

## 4. 生成部署资产

```bat
python ../tools/stage3_legacy/gen_stage3_assets_rearch.py
:: 产出 assets/：mem_weights.bin（10MB）/ rom_blob.bin / rom_rle.bin（RLE 稀疏流，39,040 字/帧口径）/ mem_input.bin
```

权重与位流分离：flash 不含权重，**模型换版只重写 TF 卡**（见[部署指南](deploy_guide.md) §2）。

## 5. 已知口径差（导出已处理，复现者须知）

1. **SPPF 残差 add 无 `_fq_thr`**（QAT 未覆盖该点）→ 导出策略 thr_add = 阈值和保不饱和；torch 对拍此点 max ~2.3 LSB 属语义差非 bug
2. **SiLU→ReLU**：golden/C 在 Q6.13 域 clamp≥0 精确实现；引擎侧需 requant LUT 重烧为 ReLU 或 cfg_act=0 旁路
3. **激活全 int16**（无 V1.0 混合位宽）
4. **one2many 头不导出**（训练辅助分支）：bin 10.18MB = 纯推理路径
5. C 编译：无 MSVC 时用便携 zig cc（`build_rearch.bat` 为 MSVC 版，`build_fixed.bat` 等备选）

---

## English Summary

Dependencies: PyTorch+CUDA, ultralytics yolo26 (obtain separately under AGPL-3.0; **unmodified** — all model surgery is runtime monkey-patching in `training/patches.py`: ReLU activations, DFL-free DetectFPGA head, C3FPGA blocks). Train with `training/qat.py` (int8 QAT from epoch 0, 100 epochs / ~11.5h; final mAP@0.5 = 0.2066 @96²). Export with `training/export_and_verify.py` — a 6-gate verification (C-vs-numpy bit-exact 83/83, per-layer MACs reconciliation 72/72, tick budget, ISA compliance, int48 headroom, clamp=0) producing `rearch_int8.bin` (10.19MB). Then `gen_stage3_assets_rearch.py` builds the deployment assets in `assets/`; weights live on the TF card, separate from the flash bitstream, so model updates only rewrite the card.
