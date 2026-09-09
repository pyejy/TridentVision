# S3 QAT int8 全量训练状态卡（当前生效）

## 运行信息

- **状态**：运行中（启动于 2026-08-05 02:14:15；**11:11 在 ep83 因系统内存耗尽崩溃**——Vivado `-jobs 8` 构建挤爆 RAM，numpy 分配失败；已从 ep82 `last.pt` 断点续训）
- **主进程 PID**：84940（续训实例，原 PID 95908 已死；另有 6 个 dataloader 子进程）
- **预计完成**：约 2026-08-05 14:30（剩余 17 epoch × ~9.6 min）
- **教训**：训练期间 Vivado 构建限 `-jobs 4`；续训启动脚本 `run_s3_qat_resume.bat`（经 PowerShell Start-Process 分离，`cmd start /b` 方式实测无效）
- **前身**：S1 fp32（PID 90404）已于 01:53 拍板放弃并 kill，产物保留在 `training\runs\s1\`

## 命令行全文

```
python training\train_fpga.py --data coco_fpga.yaml --epochs 100 --batch 64 --device cuda --workers 6 --name s3_qat --lambda-feat 1.0 --lambda-logit 0.25 --qat
```

（经 `run_s3_qat.bat` 分离进程启动，控制台输出 → `training\runs\s3_qat_console.log`）

## 量化语义（引擎口径对齐出处）

| 语义 | 取值 | 出处 |
|---|---|---|
| 权重量化 | per-out-channel 对称 int8，qmax=127，s=absmax_c/127，clip(round(w/s),±127)·s | `yolo26_c/quant_lib.py` L34（QMAX）、L62-64（fq_tensor）、L66-76（quantize_weight_arr 'pc'） |
| 权重先折叠 BN 再量化 | s=γ/√(var+1e-5)、W'=W·s、b'=β−mean·s | `quant_lib.py` L40-52（build_folded）、`yolo26_c/QUANT_EVAL.md` §1.1 |
| 激活量化 | int16 对称 zero_point=0，qmax=32767，scale=阈值/32767 | 规格书 §5.3 S3 行「激活 int16 口径」；`quant_lib.py` L21（A16 尺度换算） |
| 尺度固定 | EMA 阈值（momentum 0.1），eval 冻结，不按图自适应 | `quant_lib.py` L11-12；`Accelerator_Architecture.md` §4.2 |
| bias | 不量化（int32 累加器初值） | `QUANT_EVAL.md` §1.1；`Accelerator_Architecture.md` §4.2 |
| 注入点 | Conv(conv+BN+ReLU) 输出、检测头裸 Conv2d 输出、Bottleneck 残差 add 输出 | `QUANT_EVAL.md` §1.1 量化钩子点 |
| sigmoid/exp | 不做线性量化（FPGA 走 LUT） | `QUANT_EVAL.md` §1.1 |

实现：`training/qat.py`，**实例级** fake-quant + STE（只注入学生，teacher 保持 fp32）；
观察器阈值为 buffer 随 checkpoint 保存，续训连续。不 import qat 即回滚 fp32。
冒烟：`training/qat_smoke.py`（Q1 合成 3 iter / Q2 权重 int8 网格对齐 / Q3 观察器 / Q4 teacher 隔离）全过。

## 关键路径

| 内容 | 路径 |
|---|---|
| 训练日志 | `training\runs\s3_qat\train_log.txt` |
| 控制台原始输出 | `training\runs\s3_qat_console.log` |
| 最新检查点（每 epoch，含 QAT 阈值 buffer） | `training\runs\s3_qat\last.pt` |
| 周期检查点（每 5 epoch） | `training\runs\s3_qat\epoch_4.pt`、`epoch_9.pt` … |

## 查看进度

```
tail -5 training/runs/s3_qat/train_log.txt
grep "^\[epoch" training/runs/s3_qat/train_log.txt | tail -5
```

## 停止训练

```
taskkill /PID 95908 /F
```

## 断点续训

```
python training\train_fpga.py --data coco_fpga.yaml --epochs 100 --batch 64 --device cuda --workers 6 --name s3_qat --lambda-feat 1.0 --lambda-logit 0.25 --qat --resume training\runs\s3_qat\last.pt
```

（--qat 必须带上：先注入 QAT buffer 再载 state_dict。）

## 开训基线（epoch 0 实测）

- 吞吐 **252 img/s**（QAT 开销：BN 折叠双 conv + fq；为 fp32 S1 的 ~58%），显存峰值 **1.11 GiB**
- task 497→381、logit 497→365、feat 0.85→0.73，与 S1 fp32 同 epoch 几乎重合（381 vs 379），无不稳定迹象
- LR 日程与 S1 相同（lr0=0.01 cosine）——规格书「QAT 初始 LR×0.1」针对从 S2 检查点微调；
  本任务为**从头 QAT**（用户拍板），属全量训练而非微调，故保持全量 LR
