# 故障案例集索引（Troubleshooting Casebook）

> 本项目每个坑都是用整晚换来的。本索引按症状速查，指向各文档的完整实录。
>
> *English summary at the bottom.*

---

## 1. GigE 相机链路（19 章实录：[gige_debug_summary.md](gige_debug_summary.md)）

### 相机协议逆向（问题 1–18，每案含 Wireshark 证据与修复代码）

| 症状 | 根因 | 章节 |
|---|---|---|
| Discovery 无响应 | 海泰必须用 broadcast flag（非标准） | 问题 1/14 |
| WRITEREG 始终超时 | 海泰仅此一种有效 flags | 问题 2 |
| GVCP 响应解析错误 | 无前缀/flags 的非标准响应格式 | 问题 3 |
| READMEM 取不到 GenICam XML | count 字段必须为 0 | 问题 4/13 |
| 流通道 SCP 端口异常 | 真实地址 0x0D00（与标准不符） | 问题 5/12 |
| AcquisitionStart 地址未知 | 0x10000014（抓包实锤） | 问题 6/11 |
| 相机 IP 重启后变化 | 每次先 Discovery 从响应 payload 偏移 36-39 提取 | 问题 7 |
| 命令间歇无响应 | 相机保护机制 | 问题 8 |
| HuaTengVision 无法枚举 | — | 问题 9 |
| GVSP 一直收不到 / Wireshark 不可见 | 单播直通+网卡过滤 | 问题 10/15 |
| 停止后同端口无法重启 | 流会话楔死 | 问题 16 |
| 曝光/帧率/时间戳标定 | 定量实测表 | 问题 17 |

操作手册级成果：**最小取流命令序列（ground truth）**、迈德威视扩展寄存器地图、单帧抓取完整方法（§十四，全部实测验证）。

### 相机半锁死案（第十九章，含 GUARD 设计）<a name="case-gige"></a>

- **症状**：板上相机输出塌成 1.3fps 涓流，识别链路雪崩
- **根因**：消费端消失（烧板停滞期错过 GVCP 发现窗等）→ 相机流引擎楔死；**PC 直连 98fps 满血**，排除相机硬件
- **固化教训**：**"换 bit 必踢相机"**（写入烧板 SOP，见[部署指南 §5](deploy_guide.md)）
- **固件防护**：GUARD 病态检测（停驻率 EMA>2048 进入 / <1024 解除，回差防抖）→ 病态期冻结画框防"框生框"反馈回路；实测病态期 shown=0、识别维持 10.2fps；观测位 `SCRATCH[32/35/36]`（详见[调试指南 §4](debug_guide.md)）
- **自愈**：相机断电 60s 复插 → ~10.3s 零干预恢复（GVSP 看门狗 armed）

## 2. FPGA 工程坑（实录：[YoloV26M_FPGA_V1.0_总结.md §5](YoloV26M_FPGA_V1.0_总结.md) 与 [REARCH_V1_OPTIMIZATION_SUMMARY.md §3](REARCH_V1_OPTIMIZATION_SUMMARY.md)）

| 症状 | 根因 | 教训 |
|---|---|---|
| 烧板后引擎挂死/画框假死 | 重配置期 MIG 刷新中断 → DDR 14~16% bit 翻转 | 换 bit 必全量重灌 |
| UART 静默但程序在跑 | .vectors 缺席 / elf 未落盘 → 跑飞或 bootloop | 先看 vectors/.text 是否真在 DDR |
| "UART 静默"七轮调试冤案 | 预灌从未落盘（xsct mwr -bin 静默零执行），读回全是 LMB 自洽 | 写后读回要在另一个地址空间做 |
| 画面撕裂→顶行右旋→水平环绕 | 三个症状三个根因（overlay 重绘/topup 门控/FIFO 溢出） | 度量特异性必须目检复核 |
| 单帧检测全灭 | peadd 饱和位宽 RTL(±32767) vs C(±127) 不一致 | RTL 与 C 参考边界语义逐位对齐，不能目测 |
| 帧预算 ~400ms 幽灵段 | rom_blob 差分装载隐性开销 | 帧预算必须有全量账，幽灵段只是没编号 |
| 密集轮询帧变慢 18% | JTAG 观测挤占 AXI | 观测者效应；稀疏采样 |
| 冷启动跑进混合态 | DDR 上电残留置位 SCRATCH[7] 旁路字 | boot 自清 SCRATCH[4..39] 并编进 mcs |
| 提频前预估 2.79ns 缺口未兑现 | 工具重优化直接收敛 | 备好预案但如实记录"未启用" |

## 3. 主机/环境坑

| 症状 | 根因 | 规避 |
|---|---|---|
| QAT 训练 ep83 崩溃（ArrayMemoryError） | Vivado 8 并发构建挤占内存 | 构建永久 `-jobs 4`；训练 ckpt 续跑 |
| inline `python -c` 起 vivado 静默失败 | 进程启动限制 | 一律 .py 启动器 + Start-Process 分离 |
| Windows 构建路径过长 | MAX_PATH | 工程放短路径根目录 |
| Windows SDK 缺失 MSVC 不可用 | SDK 组件丢失 | 便携 zig cc 兜底 |

## 4. 求助前自检清单

1. 相机直连无交换机？Discovery 能拿到当前 IP？
2. TF 卡镜像版本与固件匹配（rom_rle ABSENT 是典型版本错配）？
3. 换过 bit 之后资产重灌了吗？相机踢了吗？
4. SCRATCH[7]=0？SCRATCH[32]（GUARD）非 1？
5. 判据验活了吗（B std≠0、帧差≠0）？

---

## English Summary

This index maps symptoms to full case records. Camera link: 19 chapters in `gige_debug_summary.md` covering the non-standard GVCP dialect reverse-engineering (broadcast discovery flag, WRITEREG flags, SCP 0x0D00, AcquisitionStart 0x10000014, READMEM count=0, dynamic IP recovery), the ground-truth minimal streaming sequence, and the chapter-19 half-wedged-camera case (1.3fps trickle vs 98fps PC-direct; GUARD firmware protection with dwell-rate EMA + hysteresis freezing box stamping; "every bit change must kick the camera" is now burn SOP). FPGA cases (V1.0 summary §5): DDR bit-flips during reconfiguration, bootloop/ctors mirage, the MMU wrongful conviction, the wrap trilogy, peadd saturation mismatch, phantom frame-budget segments, observer effect, and cold-start residue. Host pitfalls: OOM during concurrent Vivado builds, MAX_PATH, missing Windows SDK. A pre-escalation self-check list is provided in §4.
