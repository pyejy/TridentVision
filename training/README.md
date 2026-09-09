# training/ — REARCH-v1 训练管线

规格书：`../YOLO26M_FPGA_REARCH_SPEC.md`；模型：`../yolo26m_fpga.yaml`。
环境：受管 Python 3.12 + torch 2.13.0+cu130 + ultralytics 8.4.115（pip 包，未改源码）。

## 文件

| 文件 | 作用 |
|---|---|
| `patches.py` | 运行时 monkey-patch（不 import 即回滚，site-packages 零改动） |
| `pool_feed.py` | 现网 PL 前端模拟：640→96 自适应均值池化；xywhn 标签直通 |
| `distill.py` | teacher 加载/冻结、FeatureTap(16/19/22)、feature L2、logit distill（boxes L2 + scores KL, T=2）、`unwrap_head` 输出归一 |
| `smoke_test.py` | S0–S7 端到端冒烟（见下） |
| `train_fpga.py` | S1 训练入口骨架（本轮不跑全量） |
| `export_and_verify.py` | 一键导出验证链：QAT ckpt → int8 权重 + golden C 对拍 + 引擎编译（见下节） |

## 补丁（patches.py，共三处）

1. **ReLU**：`Conv.default_act = nn.ReLU(inplace=True)`（SiLU→ReLU，训推一致）。
2. **DetectFPGA**：`tasks.Detect` 子类注入，cv3 分支 DWConv→普通 3×3 Conv
   （c3=max(ch0, min(nc,100))=128，16 对齐；one2one_cv3 深拷贝）。
3. **C3FPGA**：`tasks.C3` 子类注入，Bottleneck 内层 1×1→3×3（k=(3,3)）。
   依据：规格书 §2.3 逐层参数表按双 3×3 计参，实测逐块核对唯一口径吻合
   （官方 C3 首层 1×1 会少 1.59M）。

**回滚**：不 `import patches` 即为原始环境；无源码改动、无配置文件改动。

## 冒烟（smoke_test.py）

```
python training/smoke_test.py --device cuda   # 或 cpu
```

- S0 补丁应用 → S1 模型实例化（11.859M，与规格书 11.836M 差 0.20%，BN/bias 口径）
- S2 96² 前向逐层 (res,ch) 核对（22 层）+ Detect 锚格 189（144+36+9）
- S3 SiLU=0 → S4 DWConv=0 → S5 teacher yolo26m.pt 加载冻结 + 96² 前向
- S6 蒸馏 loss 合成（feature L2 + logit） → S7 合成 batch 训练 loop ×3
- 退出码 0 = 全过。

已验证结论（2026-08-04，RTX 5070 11.9GB / cu130）：S0–S7 全 PASS，GPU 前向/反向正常。

## S3 QAT int8（qat.py，2026-08-05 上线）

- 实现：`qat.py` 实例级 fake-quant + STE（只注入学生，teacher fp32 不受影响）；
  `train_fpga.py --qat` 开启；冒烟 `qat_smoke.py`（网格对齐/观察器/teacher 隔离）全过。
- **量化语义对齐出处**（未发明新格式）：
  - 权重 per-out-channel 对称 int8、qmax=127、clip-round-dequant → `yolo26_c/quant_lib.py` L34/L62-76
  - 权重先折叠 BN（s=γ/√(var+1e-5)、W'=W·s、b'=β−mean·s）再量化 → `quant_lib.py` L40-52、`QUANT_EVAL.md` §1.1
  - 激活 int16 对称 zero_point=0、qmax=32767、scale=EMA 阈值/32767（固定尺度不按图自适应）→
    规格书 §5.3 S3 行、`quant_lib.py` L21/L11-12、`Accelerator_Architecture.md` §4.2
  - bias 不量化（int32 累加器初值）→ `QUANT_EVAL.md` §1.1
  - 注入点=Conv 输出/裸 Conv2d 输出/Bottleneck add → `QUANT_EVAL.md` §1.1 钩子点
- 命令：`python training\train_fpga.py --data coco_fpga.yaml --epochs 100 --batch 64 --device cuda --workers 6 --name s3_qat --lambda-feat 1.0 --lambda-logit 0.25 --qat`
- 注意：QAT checkpoint 含 `_fq_thr` buffer；评估/续训须先 `qat.apply_qat(model)`（`eval_map.py` 已自动检测）。

## 导出验证链（export_and_verify.py，2026-08-05 上线）

QAT ckpt → 引擎 int8 权重 + golden C 逐层 bit-exact 比对 + 引擎编译产物，一条命令全链：

```
python training/export_and_verify.py                      # 全链（默认 ckpt=runs/s3_qat/last.pt）
python training/export_and_verify.py --ckpt path/to.pt    # 指定检查点
python training/export_and_verify.py --from S4            # 从某步续跑（S0..S7 产物幂等）
```

- 链路：S0 快照 ckpt（last.pt 每 epoch 覆写，快照消除竞态，全程用同一 `export/ckpt_snapshot.pt`）
  → S1 导出（BN 折叠 → int8 pc → `_fq_thr` 激活尺度 → numpy 整数前向黄金）
  → S2 torch QAT(fp32) 对拍 → S3 编 golden C → S4 C vs numpy bit-exact 门
  → S5 dump tb_vectors hex → S6 引擎编译 → S7 汇总 `export/report.md/json`。
- 全链 CPU-only（训练占 GPU 期间可并行跑），实测 <1 min。
- **门禁 6 门**（详见 report.md）：G4a C vs numpy 83 点 bit-exact（hard）；
  G4b 逐层 MACs 对账 vs 规格书 §2.3；G5 Σbeats tick 预算（16-lane 填充口径，名义预算为未填充，
  超 <1% 记 WARN，最终裁决在 RTL tb_net_stat）；ISA 合规；int48 累加余量；y13 钳位=0。
  torch fp32 对拍仅统计参考（fp32 累加噪声，非门禁；QAT 保真度走 G3 mAP）。
- C 工具链：MSVC 优先（`export/build_rearch.bat`，需 Windows SDK）；SDK 缺失时自动回退
  `tools/zig/zig.exe cc`（便携免安装）。两链产物经同一 bit-exact 门，等价。
- 产物（全在 `training/export/`）：`rearch_int8.bin`（Y26F int8 权重）、`golden_int/tb96/*.npy`
  （83 点黄金）、`tb_vectors/*.hex`、`sim_net/`（prog/points/sc/mem_* 引擎镜像）、
  `report.md`（门禁+误差表+tick 对账+兼容点）。链路脚本：`export/rearch_export.py` /
  `compare_torch.py` / `rearch_fixed.c` / `rearch_gen_net.py` / `diag_fp64.py`。

## S1 开训准备清单

1. ✅ **COCO2017 已落盘** `datasets/coco/`（train2017 118,287 图 / val2017 5,000 图 /
   annotations 860,001+36,781 框，数量全部与官方口径一致；数据源见下）。
2. ✅ **pool_feed 已接入 dataloader**：`coco_fpga_dataset.py`（letterbox 640² → pool_feed_sim 96²，
   标签 letterbox 坐标系 xywhn 直通）；`verify_pipeline.py` 验证通过（断言 + verify_vis/ 可视化）。
3. ✅ **蒸馏已挂接**：train loop 内 `loss = task + λf·feature_l2 + λl·logit_distill`
   （hook 复用 loss 内部前向，学生不二次前向；teacher 冻结 eval）。
   ⚠️ logit KL 项量级 ~600 vs task ~78，λ-logit 默认 0.5，开训后可按 train_log 调。
4. **开训**（拍板后启动）：

```
python training/train_fpga.py --data coco_fpga.yaml --epochs 100 --batch 64 \
    --device cuda --workers 4 --name s1 --lambda-feat 1.0 --lambda-logit 0.5
```

   - 断点续训：加 `--resume training/runs/s1/last.pt`
   - 日志：`training/runs/s1/train_log.txt`（每 50 iter 打吞吐/分项 loss，每 epoch 打汇总）
   - 检查点：`last.pt` 每 epoch；`epoch_N.pt` 每 5 epoch
   - **预计时长**：含 teacher+蒸馏全链路，迷你实测 33 img/s @batch8；batch 64 估 70~80 img/s
     → ~25 min/epoch → 100 epochs **约 40~45h**（比旧估 6~10h 慢，差在 teacher 前向+双蒸馏项；
     不跑蒸馏可省大头）。开训头几个 epoch 的 train_log 会给出实测吞吐，可再校准。

## 数据源记录（2026-08-05）

| 文件 | 源 | 校验 |
|---|---|---|
| train2017.zip 19.34GB | hf-mirror.com `danasone/coco2017`（6 段并行 range，峰值 ~55MB/s） | zip CRC OK，118,287 图 |
| instances_train/val2017.json | hf-mirror.com `sashankSaya/coco2017` | 860,001 / 36,781 框 |
| val2017 4,952 图 | hf-mirror.com HF 官方转换 `detection-datasets/coco` parquet（md5 全扫无损） | 尺寸与标注一致 |
| val2017 补 48 图 | 官方 images.cocodataset.org 逐张 | 合计 5,000 ✓ |

注：官方 zips 源实测仅 ~29KB/s 不可用；`triciahu/coco2017val` 的 images.zip 是 ControlNet
PNG 子集（非 val2017）已弃用；`NaiveDev/coco-2017-instance` parquet 的 image.bytes 列损坏已弃用。
中间 zip/parquet 已清理（COCO 目录现占 ~20GB）。
