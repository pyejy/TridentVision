# YOLO26m 纯 numpy 黄金参考推理 — 第一阶段报告

日期：2026-07-20 ・ 工作目录：`TridentVision_auto_work/yolo26_c/` ・ 运行时：受管 Python（numpy 2.4.4 / Pillow 12.2.0），**无 torch / tensorflow 安装或使用**

## 1. 交付物清单

| 文件 | 说明 |
|---|---|
| `export_weights.py` | 无 torch 解析 `yolo26m.pt`（自定义 `pickle.Unpickler` + `persistent_load`），导出权重 |
| `yolo26m_weights.npz` | numpy 用权重（542 个张量，约 82 MB） |
| `yolo26m.bin` | C 用权重（自定义格式：magic=0x593236 + 张量表，fp32 C 顺序，约 82 MB） |
| `weight_inventory.json` | 全部 768 个张量的名称/kind(param/buffer)/shape/numel 清单 |
| `golden_np.py` | 纯 numpy 手写前向（jpg → top-300 检测 → 原图坐标），含标注输出 |
| `dump_intermediates.py` | bus.jpg 全层中间输出转储（每层 in/out + 统计） |
| `intermediates/` | 44 个 `.npy`（268.6 MB）+ `stats.json` + `meta.json` |
| `bus_pred.jpg` / `zidane_pred.jpg` | 检测标注图 |
| `probe_ckpt.py` | 开发期 ckpt 结构探针（诊断工具，保留备用） |
| `REPORT.md` | 本报告 |

## 2. 权重解析与参数核对

### 解析方法
`.pt` 是 zip（本文件归档名 `best/`）：`best/data.pkl` + 772 个 `best/data/<key>` 存储块。
自定义 Unpickler：`find_class` 对全部类返回通用 Dummy（`__setstate__` 记录属性）；
`torch._utils._rebuild_tensor_v2/_rebuild_parameter` 注册为重建函数；
`persistent_load` 处理 `('storage', type, key, location, numel)` → 按 storage 类型映射 dtype
（实测全部 FloatStorage/float32）。随后沿 Dummy 对象图的 `_modules/_parameters/_buffers`
递归收集张量，名字与 torch state_dict 完全一致（如 `model.23.one2one_cv3.0.2.bias`）。
非连续 stride 张量用 `as_strided` 按 (offset,size,stride) 正确物化。

### 参数核对（验收项）✅

- 遍历得 **param 张量 396 个，buffer 张量 372 个**
- **参数总量 = 21,896,248，与 yolo26.yaml m 档标称值完全一致，误差 0**
- one2one 分支（`one2one_cv2/cv3` ×3 尺度）：66 个 param 张量 / 1,460,988 参数 ✅ 存在
- one2many 分支（`cv2/cv3`）：66 个 param 张量 / 1,460,988 参数（**推理不需要，未导出**，如规格允许）
- BN buffer（running_mean/var）全部存在；`num_batches_tracked` 为推理无用计数器，未导出
- 导出子集：**542 个张量 / 20,483,516 fp32 值**（= 全部参数 21,896,248 − one2many 1,460,988 + BN buffer 48,256）
- `.bin` 已用独立解析器回读验证：magic/n_tensors/名称集合/全部数值与 npz **0 处不一致**

### 与任务规格的实测偏差（以实测 ckpt 为准）

1. **层 2/4 的 C3k2 内部模块是 `C3k`，不是 Bottleneck。** 实测 `model.2.m.0` / `model.4.m.0`
   具有 `cv1/cv2/cv3` + 2 个内部 Bottleneck（C3k 签名）。原因：`tasks.py parse_model` 中
   `if m is C3k2 and scale in "mlx": args[3] = True` —— **m 档强制全部 C3k2 的 c3k=True**，
   覆盖 yaml 里的 `False`（层 2/4）。e=0.25 与规格一致（层2 c=64，层4 c=128，已由 cv1/cv2 权重形状证实）。
2. **层 22 的 `m.0.0` Bottleneck 隐藏通道为 128（e=0.5）**，不是 c→c：权重
   `[128,256,3,3]` / `[256,128,3,3]`，即 `Bottleneck(256,256)` 默认 e=0.5。
   （C3k 内部的 Bottleneck 则是 e=1.0，隐藏=输入，如规格所述。）
3. 其余（SPPF n=3 shortcut、C2PSA、Attention 的 qkv/pe/proj 形状与 heads=4、Detect 头
   c2=64/c3=256、reg_max=1 无 DFL、end2end）全部与规格一致。

## 3. 检测结果（conf ≥ 0.25，坐标为原图像素）

### bus.jpg（810×1080）— 6 个检测，前向 1.2 s

| 类别 | 置信度 | x1 | y1 | x2 | y2 |
|---|---|---|---|---|---|
| person | 0.993 | 669.8 | 396.8 | 809.0 | 880.6 |
| person | 0.992 | 50.7 | 399.2 | 247.1 | 902.1 |
| **bus** | **0.988** | 20.8 | 229.2 | 800.5 | 736.7 |
| person | 0.986 | 223.8 | 409.6 | 343.3 | 859.4 |
| person | 0.950 | 0.1 | 550.3 | 79.2 | 873.0 |
| potted plant | 0.405 | 566.5 | 22.5 | 590.0 | 53.4 |

bus 框覆盖整辆公交车，4 个 person 框位置正确；potted plant 为顶部阳台花盆（真目标，非误检，
见 `bus_pred.jpg`）。与 Ultralytics 官方 demo 对 bus.jpg 的典型输出（bus + 4 person）一致。

### zidane.jpg（1280×720）— 6 个检测，前向 1.1 s

| 类别 | 置信度 | x1 | y1 | x2 | y2 |
|---|---|---|---|---|---|
| person | 0.991 | 122.6 | 201.4 | 1100.1 | 714.4 |
| person | 0.986 | 748.2 | 42.2 | 1151.8 | 713.7 |
| **tie** | **0.970** | 434.6 | 435.3 | 527.2 | 717.4 |
| tie | 0.457 | 991.5 | 314.0 | 1031.2 | 417.1 |
| person | 0.440 | 0.2 | 397.1 | 170.7 | 717.9 |
| person | 0.304 | 1094.8 | 398.7 | 1279.0 | 715.2 |

两名主体人物（齐达内/安切洛蒂）与两条领带均检出，另两个低分 person 为背景人群，合理。

## 4. 数值健康检查（中间层统计，节选）

- 所有特征图最小值 −0.278 ≈ SiLU 全局极小值 −0.2785（x≈−1.28 处）——激活行为正确
- cls logits 均值约 −20（大量背景 anchor）、最大值 4.89 → sigmoid = 0.993 = 最高检测分，自洽
- decode 框范围 −6.7…648.4（640 空间，截断前正常越界），解码后最高分锚点即 bus/person
- 全量统计见 `intermediates/stats.json`

## 5. 实现要点（C 移植需保持一致处）

1. **卷积**：im2col（`as_strided`，列序 (c,ky,kx) 与 torch 权重展平一致）+ matmul；
   BN 不预融合，严格 `(x−mean)·(1/√(var+1e-5))·γ+β`；SiLU = x·sigmoid(x)（clip ±80 防爆）。
2. **depthwise 3×3**（cls 头 DWConv、Attention 的 pe）：9 次移位乘加。
3. **SPPF**：cv1 **无激活**（act=False），3 次串行 maxpool5(s1,p2)，cv2 带 SiLU，末端 `+x`。
4. **Attention**：qkv 输出按 `(heads, key_dim*2+head_dim, N)` 重排，组内 `[q,k,v]` 切分；
   `attn=softmax((q·scale)ᵀ@k)`；`out=v@attnᵀ + pe(v)`；再 proj（qkv/pe/proj 均无激活）。
   heads=4，key_dim=32，head_dim=64，N=400（20×20）。
5. **anchor 顺序**：P3(80×80)→P4(40×40)→P5(20×20)，图内行优先（y 外 x 内），格心 +0.5，
   strides=(8,16,32)；解码 x1=(ax−l)·s 等（reg_max=1，无 DFL）。
6. **top-300 两级取 top-k**：anchor 级 80 类 max → top-300 anchor → 其分数 flatten → top-300。
7. **LetterBox**：r=min(640/h,640/w)（允许放大），`round(dw∓0.1)` 分配两侧 padding，
   填 114，PIL 双线性缩放（仅图像 IO 用 PIL）。注意官方实现用 cv2.INTER_LINEAR，
   PIL BILINEAR 与之存在亚像素级舍入差异——实测不影响检测结果；C 阶段若需逐比特对齐
   OpenCV，应改用 cv2 同款定点双线性。
8. **坐标反映射**：x_orig=(x_640−left)/r，裁剪到原图。

## 6. 耗时（ASUS Windows 工作机，受管 Python + OpenBLAS）

| 阶段 | bus.jpg | zidane.jpg |
|---|---|---|
| letterbox（PIL） | <0.05 s | <0.05 s |
| 纯 numpy 前向 | 1.23 s | 1.10 s |
| top-300 后处理 | <0.01 s | <0.01 s |

## 7. 遇到的问题与解法

| 问题 | 解法 |
|---|---|
| 规格称层 2/4 为 Bottleneck，与本地源码 `parse_model` 的 m 档 `c3k=True` 强制覆盖矛盾 | 以 ckpt 权重形状为唯一真源：`model.2.m.0` 存在 cv3 + 双 Bottleneck → C3k；代码按权重键自动判别模块类型（C3k / Bottleneck / Bottleneck+PSABlock），不对 yaml 做硬假设 |
| 层 22 Bottleneck 隐藏通道不确定 | 由权重 `[128,256,3,3]` 确认 e=0.5（隐藏 128） |
| sigmoid 在大负值处 overflow 警告（数值仍正确） | clip ±80 的稳定 sigmoid，复跑结果逐位一致 |
| pickle 中 `torch.Size`/storage 类型等杂项 | 通用 Dummy + storage 类型名映射 dtype；非连续张量按 stride 物化 |

## 8. 遗留问题

1. **PIL vs cv2 双线性**的亚像素差异：若 C 阶段需要与官方 torch 流水线逐层 1e-6 级对齐，
   建议统一改为 OpenCV 语义的定点双线性（或先对 resize 后输入张量做对齐校验——
   `intermediates/input.npy` 即本实现的网络输入）。
2. one2many 分支未导出（规格允许）；若后续要做训练侧对齐需重新导出。
3. numpy 前向 1.2 s/张为黄金参考用途，未做 BN 折叠/算子融合；C 版预计可降至毫秒级。
4. `.bin` 头含 magic=0x593236（"Y26"）——C 端读取时注意小端序与 2 字节 name_len。
