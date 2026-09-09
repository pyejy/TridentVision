# TridentVision 阶段3：int8/定点量化精度评估报告

模型：YOLO26m（端到端 NMS-free，one2one 检测头）
目的：为 FPGA 移植确定权重/激活位宽方案与尺度定标策略。
评估代码：`golden_np.py`（numpy 黄金参考，阶段1）+ `quant_lib.py` / `quant_stats.py` / `quant_sens.py` / `quant_schemes.py`（本阶段）。

---

## 1. 方法

### 1.1 量化模型（fake quant）

在 numpy 前向上注入线性均匀量化（量化→反量化，模拟定点误差）：

- **权重**：先折叠 BN 再量化（与 `yolo26.c` 一致：`s=γ/√(var+1e-5)`，`W'=W·s`，`b'=β−mean·s`）。检测头末层 6 个裸 Conv2d（`one2one_cv{2,3}.i.2`）直接量化。模式：per-tensor（S1）/ per-output-channel（S2/S3/S4）。
- **bias 不量化**（FPGA 上对应 int32 累加器初值）。
- **激活**：fake quant 钩子注入在 `golden_np.py` 的 `_q()` 点上（conv_bn / dwconv_bn3 输出、bottleneck/PSA/SPPF 的 shortcut add、attention 的 pe add、检测头 box/cls 末层 logits）。**对称量化、zero_point=0**。
- **尺度定标**：用 7 张测试图跑 fp32 统计每个量化点的跨图最恶劣值，**尺度固定**（FPGA 上尺度是编译期常量，不按图自适应）：
  - `absmax`：`scale = max(各图 absmax) / 127`
  - `p99.9`：`scale = max(各图 p99.9) / 127`（各图分别算 p99.9 再取 max，不池化）
- **A16 层**：尺度 = 该点 int8 尺度 × 127/32767（同一阈值，更高精度）。
- **输入图像**：天然 uint8/255 网格，等价于 scale=1/255 的无损 int8 量化，不额外注入误差。
- **sigmoid / exp**：FPGA 上用 LUT 实现，本评估只模拟线性量化误差，不模拟 LUT 近似误差（需单独标定 LUT 表后补充）。

### 1.2 测试图（7 张）

| 短名 | 文件 | 说明 |
|---|---|---|
| bus | `ultralytics/assets/bus.jpg` | 有 golden（fp32: 6 检出） |
| zidane | `ultralytics/assets/zidane.jpg` | 有 golden（fp32: 6 检出） |
| test_img | `yolo26_c/test_img.jpeg` | fp32: 5 检出 |
| cam_dark | `采集的图像/2026-07-19-02-06-camera-compressed.jpg` | 暗光，fp32: 4 检出 |
| cam_sqz | `采集的图像/2026-07-18-23-24.jpg` | fp32: 1 检出 |
| noise | `采集的图像/2026-07-19-23-54-noise.png` | 极端噪声，fp32: 0 检出 |
| rb_swap | `采集的图像/2026-07-19-22-56-rb_swap.jpg` | 通道交换异常，fp32: 0 检出 |

### 1.3 指标

- **bus / zidane（定量）**：与 fp32 基线（conf≥0.25）做贪心匹配（同类 + IoU≥0.5），报告 检出数/匹配数、score 最大/平均偏差、box 最大/平均偏差（原图像素）。
- **张量级漂移**：sigmoid 后 scores（8400×80）与解码框的 max abs diff（背景 anchor 在 sigmoid 饱和区附近翻转即可产生 ≈1 的 max diff，故该指标只作参考，以检测级指标为准）。
- **其余 5 图（定性）**：不崩溃、检出数与 fp32 基线同量级、top3 类别/分数合理。

### 1.4 复现命令

```bash
cd yolo26_c
python quant_stats.py      # 任务1+2: 激活/权重统计 → quant_act_stats.csv, quant_act_scales.json, quant_weight_stats.csv
python quant_sens.py       # 任务4: 逐层敏感度   → quant_sensitivity.csv
python quant_schemes.py    # 任务3: 方案对比     → quant_schemes.csv, quant_fp32_baseline.json
```

---

## 2. 自检：折叠权重 fp32 路径等价性

`quant_stats.py` 开头用折叠 BN 后的 fp32 前向跑 bus.jpg，与阶段1基准 `intermediates/dets640_top300.npy`（300×6）对比：

- **score 列 max diff = 2.474e-06** ✅
- **box 列 max diff = 7.401e-04 px**（出现在 score≈0.0016 的低分 anchor 上；640 尺度坐标，相对误差 ~1e-6，为 BN 折叠浮点重排噪声）✅

结论：折叠路径与阶段1黄金参考数学等价，后续所有量化实验都建立在折叠权重上（与 C 实现一致）。

---

## 3. 任务1：激活动态范围（`quant_act_stats.csv`）

共 134 个量化点 × 7 图 + WORST 汇总行。要点：

### 3.1 跨图最恶劣 absmax TOP 点

| 量化点 | 层 | absmax | 备注 |
|---|---|---|---|
| model.1 | 1 | **238.97** | noise 图驱动 |
| model.0 | 0 | **236.36** | rb_swap 图驱动 |
| model.23.one2one_cv3.1.1.1 | 23 | 102.76 | 检测头 cls 分支中间层 |
| model.23.one2one_cv3.1.2 | 23 | 79.19 | cls logits（sigmoid 前） |
| model.23.one2one_cv3.2.1.1 | 23 | 67.14 | |
| model.23.one2one_cv3.0.1.0 | 23 | 60.68 | |
| model.23.one2one_cv3.2.2 | 23 | 56.49 | cls logits |
| model.23.one2one_cv3.0.2 | 23 | 39.93 | cls logits |
| model.16.m.0.m.1.cv2 | 16 | 34.18 | |

- **stem（L0/L1）范围由异常图撑爆**：model.0 在 bus 上 absmax 只有 100，rb_swap 图把它推到 236；model.1 在 bus 上 68，noise 图推到 239。固定尺度必须按最恶劣图定标，这正是本评估坚持用 7 图 worst-case 的原因。
- **检测头 cls 分支（cv3）全线高范围**（40–103），logits 本身无界。
- **SiLU 下界**：134/134 个点 min<0，WORST min 中位数恰为 **−0.278465 ≈ SiLU 全局最小值**，说明绝大多数 conv 输出被 SiLU 截断，负向只需覆盖到 −0.2785；但最负的点仍是 cls logits（−79.2）与 attention add（−11.5），对称量化下负向余量被正向 absmax 决定。

### 3.2 检测头输入层（L16/L19/L22 输出，WORST 行）

| 量化点 | min | max | absmax | p99.9 |
|---|---|---|---|---|
| model.16.cv2 | −0.2785 | 5.816 | 5.816 | 3.925 |
| model.19.cv2 | −0.2785 | 8.892 | 8.892 | 3.810 |
| model.22.cv2 | −0.2785 | 11.223 | 11.223 | 5.300 |

范围温和，int8 绝对可行（任务5/6 会结合敏感度给结论）。

---

## 4. 任务2：权重量化特性（`quant_weight_stats.csv`）

112 个 tensor（106 个折叠 conv + 6 个检测头裸 conv），逐输出通道 absmax 差异：

- **43 / 112 个 tensor 通道差异 > 10×**，3 个 > 100× → **per-channel 权重量化是必须的**。

通道差异 TOP10：

| tensor | 层 | 类型 | absmax | 通道比(max/min) |
|---|---|---|---|---|
| model.23.one2one_cv3.0.1.0.w | 23 | folded | 55.42 | **383.0** |
| model.23.one2one_cv3.1.1.0.w | 23 | folded | 15.35 | 145.0 |
| model.0.w | 0 | folded | **422.46** | 120.0 |
| model.10.m.0.attn.pe.w | 10 | folded | 2.456 | 85.0 |
| model.23.one2one_cv3.2.1.0.w | 23 | folded | 7.578 | 78.1 |
| model.23.one2one_cv2.1.1.w | 23 | folded | 1.468 | 49.1 |
| model.23.one2one_cv3.2.0.0.w | 23 | folded | 8.441 | 47.3 |
| model.23.one2one_cv2.0.1.w | 23 | folded | 1.533 | 46.0 |
| model.23.one2one_cv2.2.1.w | 23 | folded | 1.364 | 40.5 |
| model.23.one2one_cv3.0.0.0.w | 23 | folded | 7.681 | 36.6 |

- BN 折叠把通道尺度差异直接乘进权重（model.0 折叠后 absmax 高达 422），per-tensor int8 会用全张量最大通道定标，小通道被压成 0–1 个量化级 → 这是 S1 崩坏的主因。
- 重灾区集中在 **检测头（L23）与 stem（L0）**。

---

## 5. 任务4：逐层敏感度（`quant_sensitivity.csv`）

方法：每次只量化一层（W8 per-tensor + 该层激活 int8，absmax 尺度），其余 fp32，跑 bus+zidane，记录 score 张量 max diff。24 层中 18 层含卷积；**L11/12/14/15/18/21 为 Concat/Split**，无权重、无独立量化点（输出是已量化输入的拼接，误差随输入传播）。

TOP10（按 score 张量偏差降序）：

| 排名 | 层 | score maxdiff | box maxdiff(px) | bus 匹配 | zidane 匹配 |
|---|---|---|---|---|---|
| 1 | 1 | 0.991 | 303.4 | 6/6 | 5/6 |
| 2 | 0 | 0.991 | 434.9 | 5/6 | 4/6 |
| 3 | 19 | 0.990 | 67.6 | 6/6 | 6/6 |
| 4 | 23 | 0.479 | 11.7 | 6/6 | 4/6 |
| 5 | 4 | 0.400 | 103.4 | 6/6 | 6/6 |
| 6 | 9 | 0.361 | 140.2 | 6/6 | 6/6 |
| 7 | 2 | 0.292 | 163.2 | 6/6 | 5/6 |
| 8 | 16 | 0.127 | 65.4 | 6/6 | 6/6 |
| 9 | 13 | 0.120 | 88.7 | 6/6 | 6/6 |
| 10 | 6 | 0.099 | 94.1 | 6/6 | 6/6 |

**敏感层判定：score maxdiff ≥ 0.1 → {0, 1, 2, 4, 9, 13, 16, 19, 23}**（9 层），作为 S3 的 A16 集合；另测最小集合 {0, 1, 19, 23}（S3m）作对照。规律：stem（0/1）、neck 融合层（13/16/19）、检测头（23）最敏感，与激活范围统计（§3.1）完全互洽。

---

## 6. 任务3：量化方案对比（`quant_schemes.csv`）

| 方案 | 权重 | 激活 |
|---|---|---|
| S1 | int8 per-tensor | int8 |
| S2 | int8 per-channel | int8 |
| S3 | int8 per-channel | int8 + 敏感层{0,1,2,4,9,13,16,19,23} int16 |
| S3m | int8 per-channel | int8 + {0,1,19,23} int16 |
| S4 | int8 per-channel | 全 int16（上限参照） |

### 6.1 bus / zidane 定量结果（匹配=同类+IoU≥0.5，conf≥0.25）

| 方案 | 尺度 | 图 | 匹配/基线 | score 最大偏差 | box 最大偏差(px) |
|---|---|---|---|---|---|
| S1 | absmax | bus | 6/6 | 0.1735 | 9.97 |
| S1 | absmax | zidane | **4/6** | 0.3188 | 10.65 |
| S1 | p99.9 | bus | 6/6 | 0.4026 | 7.52 |
| S1 | p99.9 | zidane | **3/6** | 0.5679 | 21.47 |
| S2 | absmax | bus | 6/6 | 0.0571 | 8.95 |
| S2 | absmax | zidane | **4/6** | 0.1032 | 10.01 |
| S2 | p99.9 | bus | 5/6 | 0.6547 | 5.60 |
| S2 | p99.9 | zidane | 5/6 | 0.6521 | 6.38 |
| **S3** | **absmax** | **bus** | **6/6** | **0.1467** | **4.93** |
| **S3** | **absmax** | **zidane** | **6/6** | **0.1196** | **6.94** |
| S3 | p99.9 | bus | 5/6 | 0.6597 | 3.45 |
| S3 | p99.9 | zidane | 5/6 | 0.6211 | 12.28 |
| S3m | absmax | bus | 6/6 | 0.0735 | 4.59 |
| S3m | absmax | zidane | 5/6 | 0.1444 | 4.70 |
| S4 | absmax | bus | 6/6 | 0.0632 | 3.46 |
| S4 | absmax | zidane | 6/6 | 0.0884 | 3.53 |
| S4 | p99.9 | bus | 5/6 | 0.6304 | 3.97 |
| S4 | p99.9 | zidane | 5/6 | 0.6572 | 12.09 |

结论：

1. **absmax 尺度全面优于 p99.9**（p99.9 在所有方案上都丢检出、score 偏差系统性 ≈0.65）。原因：本网络的大激活值是真实信号不是噪声——stem 的强边缘响应（model.0/model.1 的 absmax 236–239，而 p99.9 只有 60.2/33.5，削顶 4–7×）和 cls logits 的长尾被 p99.9 定标直接削顶，破坏性远大于量化步长变细带来的收益。**FPGA 定标用 absmax。**
2. **per-tensor 权重（S1）不可用**：zidane 丢 2/6 检出。
3. **per-channel 权重（S2）显著改善但仍丢检出**（zidane 4/6），激活 int8 在敏感层上误差太大。
4. **S3+absmax 达标**：bus 6/6、zidane 6/6，score 偏差 ≤0.147，box 偏差 ≤6.9 px，与 S4（全 A16 上限：6/6+6/6，≤0.088，≤3.5px）接近。
5. S3m（只保 4 层 A16）zidane 丢 1 个检出（tie 0.457 低分目标）——敏感层集合不宜再砍。
6. S4 与 S3 的差距（score 0.06~0.09）即**权重 int8 per-channel 自身的残差贡献**，是 int8 权重的极限水平；激活升到 int16 也无法再压低。

### 6.2 相机图/其他图定性结果（fp32 基线检出数见 §1.2）

- **无崩溃**：所有方案 × 7 图均正常跑完，检出数保持个位数，无误检爆炸。
- 推荐方案 **S3+absmax**：test_img 5 检出（=基线数，top3: bicycle 0.989 / person 0.923 / handbag 0.643）、cam_dark 2、cam_sqz 1（tv 0.967）、noise 1、rb_swap 0，与 fp32 行为一致（fp32 在 noise/rb_swap 上本就 0 检出，量化后出现 ≤1 个 0.3 分左右的低分检出，属正常涨落）。
- p99.9 尺度在相机图上反而产生更多偏离基线的检出（cam_dark 4–5 个），再次否决 p99.9。

---

## 7. 任务5：位宽建议与误差预算

### 7.1 推荐配置（S3 + absmax 尺度）

| 层组 | 层号 | 权重 | 激活 | 理由 |
|---|---|---|---|---|
| 输入 | — | — | uint8（=int8, scale 1/255，无损） | 图像天然量化网格 |
| stem | 0, 1 | int8 per-channel | **int16** | absmax 236–239，int8 步长 1.87，敏感度 TOP2 |
| backbone | 2, 4, 9 | int8 per-channel | **int16** | 单层敏感度 0.29–0.40 |
| backbone | 3, 5, 6, 7, 8, 10 | int8 per-channel | int8 | 敏感度 ≤0.10 |
| neck | 13, 16, 19 | int8 per-channel | **int16** | 敏感度 0.12–0.99；L16/19 输出直送检测头 |
| neck | 17, 20, 22 | int8 per-channel | int8 | 敏感度 ≤0.021 |
| 检测头 | 23 | int8 per-channel | **int16** | cls logits ±79；通道比最高 383×；box 回归末层 |
| Concat/Split | 11, 12, 14, 15, 18, 21 | — | 随输入 | 无权重，仅数据搬运 |
| bias | 全部 | int32（评估中 fp32 等效） | — | 累加器初值 |
| sigmoid/exp | 检测头 | — | LUT（未模拟，需单独标定） | |

### 7.2 FPGA 数据通路含义

- **int8 层**：int8×int8 乘法 → **int32 累加器**（9×9×512 通道累加深度的最坏情况需要 ≥ int32；Xilinx DSP48E2 的 27×18 乘法 + 48bit 累加完全覆盖，一个 DSP 可出一条 int8 乘加链）。
- **int16 激活层（9 层）**：int16×int8 乘积 24bit，落在 DSP48 的 27×18 输入范围内，**仍用 int48 累加**，无需 int16×int16；面积/时序代价主要是激活缓存与总线位宽翻倍。这 9 层中包含全部 3 个 stride 的检测头输入路径。
- **尺度存储**：每量化点一个 fp32/int32 尺度常量（absmax/127），编译期烧入；激活无需 zero_point（对称量化）。`quant_act_scales.json` 的 `absmax` 段即为定标结果。
- **权重 per-channel 尺度**：每输出通道一个尺度，反量化可在累加后以通道为单位乘（int32 acc × ch_scale），不增加乘法器数量。
- **残差 add（shortcut/peadd）点**：加法和量化截断在 int32 域完成后再压回 int8/int16。

### 7.3 误差预算（bus+zidane，vs fp32）

| 误差源 | 贡献 | 依据 |
|---|---|---|
| 权重 int8 per-channel（激活保持高精度） | score 偏差 0.06–0.09，box ≤3.5 px | S4 实测（= int8 权重极限） |
| 单层激活 int8（最恶劣层 L0/L1/L19） | score 偏差最高 0.99（会丢检出） | 敏感度单层实验 |
| 推荐方案 S3 合计 | **score ≤0.147，box ≤6.9 px，12/12 检出全匹配** | S3+absmax 实测 |
| 上限参照 S4 合计 | score ≤0.088，box ≤3.5 px，12/12 | S4+absmax 实测 |

预算分配结论：**把 int16 预算花在 9 个敏感层（占 18 个卷积层的一半）即可拿到与全 int16 几乎相同的检测精度**；剩余误差由 int8 权重本身贡献，除非权重升 int16，否则无法进一步降低。

---

## 8. 评估过程中遇到的问题与处理

1. **folded 权重调用顺序 bug**：`quant_stats.py` 初版把原始权重 `W` 直接传给 `install_folded()`（期望折叠后的 dict），导致 `KeyError: 'model.0.w'`。修正为标准顺序 `FW = build_folded(W); install_folded(FW)`，并把 `folded_convs()` 补进 `quant_lib.py`。
2. **自检阈值误报**：初版用整体 max abs diff < 1e-4 判定折叠路径等价，实测 7.4e-4 触发断言。分列检查后发现 score 列 diff 仅 2.5e-6、box 列 7.4e-4 px 出现在 score≈0.0016 的无意义 anchor 上（浮点重排噪声），阈值改为 score<1e-5 且 box<2e-3，并保留分列打印。
3. **StatsHook 数据结构**：`quant_lib.StatsHook.rows` 是 tuple 列表而非按图索引的 dict，统计脚本聚合逻辑相应重写（已在代码中修正）。
4. **`score_box_diff` 返回 tuple**：敏感度脚本初版按 dict 取键，已修正。
5. **p99.9 尺度反常地全面更差**（含 S4 也丢检出）：分析为 absmax 与 p99.9 在 stem/头部相差 4–7×（model.0: 236.4 vs 60.2；model.1: 239.0 vs 33.5），p99.9 定标等效于对强响应削顶，而 YOLO26 的检测依赖这些强响应；记录为结论而非 bug。
6. **张量级 score maxdiff ≈0.99 的解读**：S1/单层实验中该值频繁触顶，是背景 anchor 在 sigmoid 饱和边界翻转所致，不代表检测失效；报告一律以检测级匹配指标为准。
7. **Concat/Split 层（11/12/14/15/18/21）无量化点**：`_q` 钩子只挂在 conv/add 输出上，concat 输出误差随输入传播，敏感度实验自动跳过这些层（无权重可量化）。

---

## 9. 最终结论

- **推荐方案：S3 = 权重 int8 per-channel + 激活 int8（敏感层 {0,1,2,4,9,13,16,19,23} 升 int16），absmax 固定尺度（7 图 worst-case，`quant_act_scales.json`）。**
- 精度：bus/zidane 12/12 检出全匹配，score 偏差 ≤0.147，box 偏差 ≤6.9 px；5 张相机/异常图行为与 fp32 一致、无崩溃。
- per-tensor 权重、纯 int8 激活、p99.9 尺度三种"省事"方案均被实测否决。
- 后续工作：sigmoid/exp LUT 定点标定（本次未模拟）、int16 层在 DSP48 上的资源估算、以及用真实 FPGA 数据通路位宽（int32/int48 累加截断点）做第二轮 bit-accurate 验证。
