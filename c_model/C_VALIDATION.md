# YOLO26m 纯 C 推理 — 验证报告（第二阶段）

日期：2026-07-20 ・ 工作目录：`TridentVision_auto_work/yolo26_c/`

## 1. 编译器与构建

| 项 | 值 |
|---|---|
| 机器编译器 | **MSVC 19.51.36248**（Visual Studio 18 Community，MSVC 工具集 14.51.36231，Hostx64/x64） |
| 环境说明 | 本机 `vcvars64.bat` 损坏（报"系统找不到指定的路径"），`build.bat` 手工注入 PATH/INCLUDE/LIB（MSVC + Windows SDK 10.0.26100.0）绕过 |
| gcc/clang | 无（未安装，按要求未自行安装） |
| 构建命令 | `build.bat` → `cl /nologo /utf-8 /O2 /fp:fast /arch:AVX2 yolo26.c /Fe:yolo26.exe` |
| OpenMP 可选 | `build_omp.bat` → 追加 `/openmp` 生成 `yolo26_omp.exe` |
| `/utf-8` 必须 | 源码含中文注释（UTF-8），不加时 MSVC 按 GBK 误读、多字节序列吞换行导致级联语法错误 |
| 第三方代码 | `stb_image.h` v2.30 / `stb_image_write.h`（公域，仅 jpg 解码与标注图写出）；**无任何 DL/BLAS 库**，全部算子手写 |

## 2. selftest 逐层对齐结果（`yolo26.exe --selftest`，基准 = numpy 黄金参考 npy）

输入：`intermediates/input.npy`（letterbox 后网络输入，绕过 resize 语义差异）。容差：特征图 max abs ≤ 2e-3，logits ≤ 5e-3，scores ≤ 1e-3，top-300 框 ≤0.5px/score ≤1e-3。

### 特征图（max abs diff / mean abs diff / maxrel）

| 层 | max abs | mean abs | 判定 |
|---|---|---|---|
| L0_out | 3.25e-04 | 1.9e-06 | OK |
| L1_out | 1.88e-04 | 2.2e-06 | OK |
| L2_out | 4.95e-05 | 6.7e-07 | OK |
| L3_out | 1.82e-05 | 1.0e-06 | OK |
| L4_out | 3.28e-05 | 5.1e-07 | OK |
| L5_out | 6.07e-05 | 9.9e-07 | OK |
| L6_out | 2.77e-05 | 6.0e-07 | OK |
| L7_out | 3.36e-05 | 1.0e-06 | OK |
| L8_out | 2.91e-05 | 1.4e-06 | OK |
| L9_out | 4.48e-05 | 1.9e-06 | OK |
| L10_out | 3.56e-05 | 6.9e-07 | OK |
| L13_out | 4.38e-05 | 5.7e-07 | OK |
| L16_out | 1.71e-04 | 1.0e-06 | OK |
| **L19_out** | **6.82e-04** | 1.5e-06 | OK（全表最大） |
| L22_out | 1.58e-04 | 1.4e-06 | OK |

### 检测头原始输出与解码

| 张量 | max abs diff | 判定 |
|---|---|---|
| L23_box_0/1/2 | 1.45e-04 / 6.75e-04 / 1.05e-04 | OK |
| L23_cls_0/1/2 | 3.74e-04 / 1.62e-03 / 7.63e-04 | OK |
| decode_boxes_xyxy_640 | 1.08e-02（px） | OK |
| decode_scores_640 | 3.63e-06 | OK |
| dets640_top300 | score 3.63e-06，box **2.38e-03 px** | OK |
| dets_orig_coords | score 3.63e-06，box **4.03e-03 px** | OK |

**结论：selftest PASSED，全层对齐（最深/最大漂移在 L19_out 6.8e-4，检测端到端框差 ≤4e-3 px、分差 ≤3.6e-6）。**

## 3. 端到端检测清单对比（conf ≥ 0.25，原图坐标）

### bus.jpg（810×1080）— C 版 6 个 = numpy 版 6 个，类别集合一致

| 类别 | C conf | numpy conf | C 框 (x1,y1,x2,y2) | numpy 框 | 框差 |
|---|---|---|---|---|---|
| person | 0.993 | 0.993 | 669.9, 396.7, 809.0, 880.6 | 669.8, 396.8, 809.0, 880.6 | ≤0.1px |
| person | 0.992 | 0.992 | 50.7, 399.1, 247.1, 902.0 | 50.7, 399.2, 247.1, 902.1 | ≤0.1px |
| **bus** | **0.989** | **0.988** | 21.1, 229.3, 800.7, 736.5 | 20.8, 229.2, 800.5, 736.7 | ≤0.3px |
| person | 0.986 | 0.986 | 223.7, 409.6, 343.3, 859.4 | 223.8, 409.6, 343.3, 859.4 | ≤0.1px |
| person | 0.951 | 0.950 | 0.1, 550.2, 79.2, 873.0 | 0.1, 550.3, 79.2, 873.0 | ≤0.1px |
| potted plant | 0.432 | 0.405 | 566.3, 22.5, 589.9, 53.4 | 566.5, 22.5, 590.0, 53.4 | ≤0.2px |

### zidane.jpg（1280×720）— C 版 6 个 = numpy 版 6 个，类别集合一致

| 类别 | C conf | numpy conf | C 框 | numpy 框 | 框差 |
|---|---|---|---|---|---|
| person | 0.991 | 0.991 | 122.7, 201.5, 1099.8, 714.3 | 122.6, 201.4, 1100.1, 714.4 | ≤0.3px |
| person | 0.986 | 0.986 | 748.3, 42.1, 1151.9, 713.9 | 748.2, 42.2, 1151.8, 713.7 | ≤0.2px |
| **tie** | **0.970** | **0.970** | 434.8, 435.2, 527.2, 717.5 | 434.6, 435.3, 527.2, 717.4 | ≤0.2px |
| tie | 0.441 | 0.457 | 991.6, 314.0, 1030.8, 417.4 | 991.5, 314.0, 1031.2, 417.1 | ≤0.4px |
| person | 0.437 | 0.440 | 0.2, 397.6, 169.2, 717.9 | 0.2, 397.1, 170.7, 717.9 | ≤1.5px |
| person | 0.320 | 0.304 | 1094.7, 399.1, 1279.0, 715.3 | 1094.8, 398.7, 1279.0, 715.2 | ≤0.4px |

**说明**：高分检测（bus/person/tie 主体）conf 差 ≤0.001、框差 ≤0.4px；个别低分边缘目标（potted plant 0.405→0.432、背景 person 0.304→0.320）conf 漂移 ≤0.03，源于 letterbox 双线性 resize 的实现差异（C 手写浮点 vs Pillow 定点，亚像素级，selftest 已证明网络本体数值一致）。类别集合与排序完全一致。

## 4. 耗时（单帧，bus.jpg/zidane.jpg 同量级）

| 构建 | 前向 | 后处理 | 说明 |
|---|---|---|---|
| `yolo26.exe`（单线程 /O2 /fp:fast /arch:AVX2） | **12.5–13.2 s** | <0.01 s | 满足 <60 s 要求 |
| `yolo26_omp.exe`（+ /openmp，GEMM o 维并行） | **3.49 s**（≈3.7×） | <0.01 s | 数值与单线程逐位一致（diff 值完全相同） |
| 权重加载 | 0.03 s（542 张量 / 82 MB，含 BN 折叠） | — | — |

## 5. 实现与黄金参考的对应（代码内中文注释）

- **BN 折叠**：加载时 `s=γ/√(var+1e-5)`，`W'=W·s`，`b'=β−mean·s`（`get_conv_bn`，注释含推导）；
  act=False 层（SPPF.cv1、Attention qkv/proj/pe、ffn.1）跳过 SiLU；检测头末层 Conv2d 走 `get_conv_plain`（有 bias 无 BN）。
- **卷积**：im2col（列序 (c,ky,kx) 与 torch 展平一致）+ 手写分块 GEMM（OB32/PB512/KB256，最内层 p 连续供自动向量化）；1×1 s1 免拷贝直用输入。
- **depthwise 3×3**：9 次移位乘加（`dwconv3_forward` ↔ `dwconv_bn3`）。
- **Attention**：N=400，heads=4，通道按 (head,[kd q|kd k|hd v]) 重排，`attn=softmax((q·scale)ᵀk)`，`out=v·attnᵀ+pe(v)`，`proj`。
- **top-k**：qsort 全排替代 argpartition（等分项顺序经 `cmp_det` 稳定化后与 numpy 完全一致）。
- **letterbox**：PIL 语义两遍分离三角核重采样（降采样核宽 ×1/scale 抗锯齿），填 114；坐标反映射 `(x−left)/r`。
- **结构实测修正**（同 numpy 版）：层 2/4 的 C3k2 内部为 C3k；层 22 Bottleneck 隐藏通道 128。

## 6. 调试记录（遇到的问题 → 定位 → 结论）

| 问题 | 定位手段 | 结论与修复 |
|---|---|---|
| 编译期 341 行起级联语法错误（报型张冠李戴） | 错误内容与源码行对不上 → 怀疑编码 | 中文注释 UTF-8 被 MSVC 按 GBK 误读吞换行；加 `/utf-8` 解决 |
| selftest 结束处段错误 | `SKIP_FREE` 二分：跳过清理即正常 | `free_all_taps` 去重后置 NULL，使后续重复指针（L23_in_0 别名 L16_out）找不到首记录 → **二次释放**；改为不置 NULL |
| L0_out 单点差 20（npy=100.009, C=80.000） | cmp 打印 argmax 处数值 | 80.000 恰是 SiLU 钳位值：**错把 SiLU 输出钳在 ±80**；正确语义是只钳 exp 输入（x>80 时 silu=x），修复后全层 1e-4 量级 |
| top-300 逐行比对大量 CLASS mismatch 且 box 差 498px | 观察 mismatch 行全是相邻行互换 | 等分/近等分项排序不稳定（qsort vs numpy argpartition）；两侧按 (score,cls,x1) 重排后比，diff 降到 2.4e-3px |
| MSVC OpenMP 报错 C7660/C3015 | 编译器提示 | 去 `omp simd`（需 experimental），并行 for 循环变量外置 |

## 7. 遗留问题

1. letterbox 双线性为浮点实现，Pillow 为定点：亚像素差导致个别低分目标 conf 漂移 ≤0.03（类别集合不变）；如需完全对齐可在 C 侧复刻 Pillow 定点系数。
2. `Detect` one2many 分支未导出/未实现（与 numpy 版一致，end2end 推理不需要）。
3. 单线程 12.5 s 为朴素分块 GEMM 水平（≈5 GFLOPS）；进一步提速可用 OpenMP（已验证 3.5 s）或手写 AVX2 intrinsics 微核。
4. `yolo26.exe <img>` 输出标注图固定落当前工作目录（basename_pred_c.jpg）。
