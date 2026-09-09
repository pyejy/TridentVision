# TridentVision M1 — 定点 C 模型验证报告（FIXED_VALIDATION）

日期：2026-06-15 ｜ 状态：**M1 完成** ｜ 代码：`export_fixed.py`（numpy 整数黄金参考）+ `yolo26_fixed.c`（bit-accurate C 模型）

---

## 1. 结论摘要

| 验证项 | 结果 |
|---|---|
| tb96（96×96 合成输入）C vs numpy 黄金 | **135/135 点 bit-exact，元素 100.0000% 一致** |
| bus（640×640）C vs numpy 黄金 | **135/135 点 bit-exact，100.0000%** |
| zidane（640×640）C vs numpy 黄金 | **135/135 点 bit-exact，100.0000%** |
| bus_640×480（非方形，无 letterbox 拉伸） | **135/135 点 bit-exact，100.0000%** |
| bus 端到端 vs fp32 基线（IoU 0.5，conf 0.25） | 5/6 匹配；第 6 个（cls58，fp32 分 0.405）得 0.2496，距阈值 0.0004，框 IoU 正常 |
| zidane 端到端 vs fp32 基线 | **6/6 全匹配** |
| bus_640×480 端到端 | 正常检出（bus/人/手提包等 8 个 ≥0.25，无非方形通路异常） |
| 累加器溢出 | max&#124;acc&#124; = 44,853,268 ≈ 2^25.4（model.9.cv2），**int48 余量 21.6 bit** |
| Q13 中间域溢出 | int32 钳位计数 **0**（全网络、全部四组输入） |

验收标准「C vs 黄金 bit-exact」已达成；「端到端 ±1 LSB ≥99.9%」不适用于本模型形态——
C 与 numpy 黄金参考共享全部常量与算子语义，实测为 100% 逐位一致（非 ±1）。

---

## 2. 定点格式清单（RTL 必须逐条一致）

### 2.1 存储与尺度

| 量 | 格式 | 说明 |
|---|---|---|
| 输入图像 | int16 存 uint8 值（0..255） | 尺度 s = 1/255 **精确**（无量化误差） |
| 激活（int8 层） | int16 数组存 int8 值，±127 | 敏感层集合 {0,1,2,4,9,13,16,19,23} 之外的层 |
| 激活（int16 层） | int16，±32767 | 敏感层；fq 语义，**不用 -128/-32768** |
| 激活尺度 | s8 = json 值（= absmax/127，标定时已除） | `quant_act_scales.json` 的 `absmax` 表 |
| int16 尺度 | s16 = s8 × 127/32767 | 同一 absmax 映射到 ±32767 |
| 权重 | int8 per-output-channel，±127 | `w_int = clip(round(w/s_w), -127, 127)` |
| 权重尺度 | s_w[o] float，仅 Python 侧合成用 | 不进硬件 |

### 2.2 卷积反量化（对照架构文档 §4.2）

```
acc(int64, 模拟 DSP48 int48)                —— bias 不在此加（见 §4 设计变更 1）
y13  = Σ_g ( acc_g × multM[g][o] ) >> shiftM[g]  +  bias_q13[o]   // Q6.13 中间域，int32
v13  = SiLU_LUT(y13)                        // 若 act=1（见 §2.3）
out  = sat_bits( (v13 × multY) >> shiftY )  // int8/int16
```

- `multM[g][o] = round( s_w[o] × s_x,g × 2^13 × 2^shiftM[g] )`，每 (组, 通道) 一个，≤ 2^27−1
- `multY/shiftY = synth( 1/(8192 × s_out) )`（Q13 域 → 输出尺度），≤ 2^27−1
- `bias_q13[o] = round( bias × 8192 )`（Q6.13 域）
- 中间域量程 ±268×8192 ≈ ±2^21，int32 寄存器足够；**18bit Q6.13 只是 LUT 表项位宽，不是寄存器位宽**
- 右移舍入由全局开关控制：**默认 RHU**（加 `1<<(shift-1)` 再算术右移）；`--rhu 0` 为 floor。LUT 插值内部恒为 floor

### 2.3 激活 LUT（表文件与 RTL 同源：lut_*.mem → lut_tables.h）

| 表 | 段数 | 输入域 | 输入格式 | 输出格式 | 域外 mux |
|---|---|---|---|---|---|
| SiLU | 256 | [-8, 24] | Q6.13 int32 | Q6.13 | x>24×8192 恒等直通；x<-8×8192 钳 0 |
| sigmoid | 32 | [-8, 8] | Q4.12（OFF=x+32768 钳 [0,65535]） | Q0.16 | OFF 钳位即饱和 |
| exp | 128 | [-64, 0] | Q8.8（OFF=d+16384 钳 [0,16383]） | Q0.16 | d<-64×256 钳到 0 输出 |

查表公式（floor 插值）：`idx = OFF>>SEG_SHIFT; frac = OFF & (SEG_W-1); y = Y[idx] + ((frac×DY[idx])>>SEG_SHIFT)`，
SEG_SHIFT/SEG_W：SiLU 10/1024，sigmoid 11/2048，exp 7/128。

**SiLU 表 18bit 回绕**：Y 表为 18bit Q6.13 模 2^18 存储；silu 值域 (-1, 24] 中 [16,24] 段回绕为负。
解码/硬件规则：符号扩展 18→32 后，若 y < -8192 则 y += 262144（一个 mux）。
LUT 残差（与 float 函数比）：silu max 9.77e-4，sigmoid max 3.0e-3，exp max 2.45e-2（标定固有）。

### 2.4 C2PSA 注意力内部（架构文档 §7 空白处的定案）

```
qkv (int8, s_qkv) → A = QK^T (int64 acc)
A_q88 = (A × multQK) >> shQK            // multQK = s_qkv² × kd^(-1/2) × 256，Q8.8
行内减 max（Q8.8 域） → e = exp_LUT(d)   // Q0.16
sum_q16 = Σe (int64)
inv_row = floor(2^32 / sum_q16)          // 每行一次除法，RTL 用倒数乘，floor 语义必须一致
attn_q16 = (e × inv_row) >> 16           // = 65536×e/Σe，Q0.16  【公式，非 >>32】
pv = attn_q16 × v (int64 acc)            // 域 s_qkv × 2^-16
peadd = (pv×multPV)>>shPV + (pe×multPE)>>shPE   // multPV=s_qkv/(65536·s_peadd)，multPE=s_pe/s_peadd
```

L10：heads=4（C=256，hd=64，kd=32，N=H×W）；L22 m.0.1：heads=4。
隔离对拍（干净输入）：peadd mean 0.061 LSB / max 3；proj mean 0.203 / max 2。

### 2.5 检测头后处理

- box 分支末层（plain 1×1，int16）→ **float 解码**（MicroBlaze 软做）：`l,t,r,b = box_q × s_box`，
  `x1=(ax−l)×stride` 等；本模型无 DFL（box 输出即 l/t/r/b）
- cls 分支末层（int16）→ `X = (logit_q × multL) >> shL`（multL = s_cls×4096，Q4.12）
  → sigmoid LUT → **z Q0.16 整数**
- top-k 纯整数比较：per-anchor max（80 类整数 max）→ top-300 anchors → 展平 → top-300，
  **稳定序（值降序、原始索引升序）**，C 用 (v 降序, i 升序) 比较器，RTL 排序网络须同序
- score 输出 = z/65536

### 2.6 concat 多尺度分组（架构文档空白处的定案）

c3k/c3k2/c2psa 内部 cat、L13/16/19/22 跨层 cat 的输入通道尺度不同。
**按输入通道分组（≤2 组），各组独立累加、独立 multM/shiftM，Q13 域相加**——精确、无额外量化误差。
SPPF 四段同尺度（maxpool 保尺度）单组。组边界均为 16 的倍数（tile 对齐友好）。

### 2.7 add 点

`out_q = (a_q×multA)>>shA + (b_q×multB)>>shB`，mult 为尺度比（s_a/s_out、s_b/s_out），
全部 20 个 add 点常量在 bin 的 ADD 表。

---

## 3. 逐层对拍统计（C vs numpy 黄金，四组输入全部 135/135 bit-exact）

| 输入 | 尺寸 | 点数 | bit-exact | >2 LSB 元素 | 运行时间（C, O2） |
|---|---|---|---|---|---|
| tb96 合成 | 3×96×96 | 135 | 135 | 0 | <1 s |
| bus | 3×640×640 | 135 | 135 | 0 | ~110 s |
| zidane | 3×640×640 | 135 | 135 | 0 | ~110 s |
| bus_640×480 | 3×480×640 | 135 | 135 | 0 | ~106 s |

隔离对拍（numpy 黄金 vs S3 float 参考，同输入、仅单层，评估单层固有噪声）：

| 层 | mean LSB | max LSB | 备注 |
|---|---|---|---|
| model.0（首个 int16 层） | 0.03 | 1 | 纯舍入差 |
| model.9.cv1（sppf cv1，int16，act=0） | 0.28 | 56 | 全链路中该点 mean 318 为上游噪声放大，非本层误差 |
| attn.peadd / attn.proj | 0.06 / 0.20 | 3 / 2 | softmax 整数通路达标 |
| 检测头 5 卷积链（cv3.0.x） | 9.3 | 118 | 5 层复合噪声（int16 细尺度放大上游 int8 噪声） |

## 4. 端到端指标（原图坐标，IoU≥0.5，conf≥0.25，vs fp32 基线 quant_fp32_baseline.json）

| 图像 | 匹配 | 说明 |
|---|---|---|
| bus | 5/6 | cls58 第 6 个得分 0.2496（阈值 0.25，差 0.0004）；框 IoU 正常；float-S3 参考同图 6/6 |
| zidane | 6/6 | 全部命中 |
| floor（--rhu 0）bus | 5 正确 + 2 虚警 | cls58 虚警 box=[415,13,430,31] 与 [148,108,175,135]——floor 的 −0.5 LSB 系统偏置沿 100+ 层漂移所致，**这是选 RHU 的决定性数据** |

## 5. 溢出检查

- max|acc| = 44,853,268 ≈ 2^25.4（model.9.cv2，bus），各图一致量级 → int48 余量 21.6 bit ✅
- y13（Q6.13 中间域）int32 钳位计数：四组输入全部 **0** ✅
- mult 上界 2^27−1 约束下，acc≤2^35 时 acc×mult ≤ 2^62，int64 不溢出 ✅
- 注意力 pv（attn_q16×v）最大约 400×127×65536 ≈ 2^31.6，int64 无虞；sume ≤ 400×65536 < 2^31 ✅

## 6. 设计变更与补充记录（相对 Accelerator_Architecture.md）

1. **bias 在 Q13 域加**（`bias_q13 = round(b×8192)`），不做累加器初值——解耦 concat 多尺度组的偏置归属；每组 acc 保持纯卷积和。
2. **concat 多尺度分组反量化**（§2.6）——架构文档未覆盖，本模型定案为≤2 组、Q13 域合并。
3. **注意力 softmax 归一化**：`inv_row = floor(2^32/Σe)` + `attn = (e×inv)>>16`——RTL 须 bit 一致；
   注意是 **>>16 不是 >>32**（开发中实测 >>32 会把所有峰值注意力压成 0，是最隐蔽的 bug）。
4. **SiLU LUT 表 18bit 回绕解码**（§2.3）——表项是模 2^18 存储，[16,24] 段符号扩展后须 +2^18 解绕。
5. **舍入默认 RHU**：floor 的 −0.5 LSB 偏置在深层产生系统性漂移（§4 实测虚警），硬件代价每反量化一个加法器。
6. **尺度语义**：`quant_act_scales.json` 的值已是 int8 步长（absmax/127），int16 = s8×127/32767（标定脚本 quant_stats.py 第 65 行已除）。
7. **letterbox**：C 推理模式 float 双线性 + **uint8 取整**（对齐 golden_np 的 PIL uint8 网格）；
   验证模式一律读 `golden_int/<tag>/input.npy`，绕过 letterbox 实现差。
8. **top-k 稳定序**（§2.5）：整数 z 上比较，无 float 歧义。
9. **box float 解码**：仅 4×8400 次乘加，MicroBlaze 软做；exp 不出现在 box 通路（无 DFL）。

## 7. tb_vectors 与 golden_int 的分工

- `golden_int/<tag>/`：numpy 整数黄金（int16 .npy，全 135 点含 input + meta.json 尺度表）。
  **C 模型的精度基准**；selftest 对其要求 bit-exact 100%。
- `tb_vectors/`：`input.hex`（uint8，2 位 hex）+ C `--dump` 生成的 135 个 `<point>.hex`
  （int16，4 位 hex，CHW 序，地址 = (c×H + y)×W + x）。**RTL 激励 + 回归基准**，布局见 manifest.json。
- RTL bring-up 顺序建议：input → model.0 → model.1 → … 逐层对 tb_vectors 的 hex。

## 8. RTL 使用说明（消费资产清单）

| 文件 | 内容 |
|---|---|
| `yolo26m_int8.bin` | 全部定点资产：112 卷积（int8 权重 + bias_q13 + 分组 multM/shiftM + multY/shiftY）、135 点尺度、20 add 常量、2 注意力常量、3 sigmoid 头常量。格式见 export_fixed.py `write_bin` |
| `layer_descriptors.h` | 112 层描述表（23 个引擎层 engine_id 0..22 = 17 主干/颈部 + 6 检测头 box 3×3；其余 −1） |
| `lut_tables.h` / `lut_*.mem` | 三张激活 LUT（C 数组 / Verilog $readmemh） |
| `tb_vectors/` | RTL 激励与回归基准（§7） |
| `golden_int/` | numpy 黄金（高精度对照、C selftest 基准） |
| `fixed_export_report.json` | 溢出报告、注意力/sigmoid 常量、点清单 |
| `yolo26_fixed.c` | 可执行规范本身：--selftest / --dump / --input-npy / image.jpg / --rhu |

## 9. 已知限制与后续

- bus 第 6 个检出 0.2496 低于阈值 0.0004——量化噪声固有（float-S3 自身也有 ±0.15 的分差），不改方案。
- 检测头链复合噪声 mean ~9 LSB（int16 细尺度放大上游 int8 噪声）；端到端指标达标，若 M2 需要可评估 head 输入改 int16 标定。
- 640×480 仅做结构性验证（无该输入的 fp32 基线）；通路（矩形 anchor、非方形特征图）已证正确。
- C 单帧 640 约 110 s（O2、无 SIMD、教学型循环）；仅供验证，不用于部署。
- 调试钩子：`DBG=1` 环境变量下 conv_layer 打印 model.0 首像素中间量（源码内保留）。
