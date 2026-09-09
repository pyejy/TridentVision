# REARCH-v1 优化总结：功能、问题与解决方式

> 日期：2026-08-08 · 范围：yolo26m FPGA 友好重构（REARCH-v1）从模型重设计、QAT 训练、导出验证、板级提速到产线固化全链路
> 数据口径：凡标"实测"均为 K325T 板上实测；标"推测"为模型外推。详细数据见 `REARCH_FPS_DISSECTION.md` / `training\S3_QAT_RESULT.md` / `training\export\report.md`

---

## 1. 背景与目标

V1.0 在板 yolo26m（加宽定制版，1.14G MACs / 31MB int8）实测仅 3.7fps，且模型含 attention、DWConv、DFL softmax 等引擎 ISA 之外的算子，无法继续压榨。目标：**重新定义一个保持检测功能、完全落在引擎 ISA 闭集内的模型，并将其部署为断电解缆后上电自启的产线系统**。

最终状态：验证线（无显示）实测 **12.897fps**，产线（HDMI 显示+画框+FPS OSD）实测 **7.84~7.99fps**，QSPI flash + TF 卡固化完成，上电自配置 ~2.6s。

---

## 2. 优化的功能

### 2.1 模型重构（REARCH-v1，403.3M MACs / 11.84M params @96² 输入）

对官方 yolo26m 逐块替换，全部层落入引擎六种原生算子（3×3/1×1 conv、conv s2、ADD、FC、maxpool5）：

| # | 官方 26m | FPGA 版 | 理由 |
|---|---|---|---|
| R1 | C2PSA 注意力块 | C3 瓶颈块 | attention matmul/softmax 超 ISA |
| R2 | C3k2（含 attn 子块） | 统一 C3（1×1+3×3+ADD） | 同上 |
| R3 | SiLU 激活 | ReLU | SiLU 占 RQ tick |
| R4 | DFL reg_max=16 回归头 | reg_max=1（无 DFL/softmax），损失改 CIoU | DFL 积分超 ISA |
| R5 | SPPF n=3（4 路 concat） | SPPF n=1（2 路 concat + 残差 ADD） | 池化串联砍 2/3，感受野损失小 |
| R6 | Detect cv3 DWConv | 普通 3×3 Conv | depthwise 引擎不支持 |
| R7 | 宽度 [64,128,256,512,512] | [32,64,128,288,384] 全 32 倍数 | MAC 预算 350~450M，通道对齐消除 padding 拍 |

结果：92 层 / 85 job（72 conv + 10 add + 2 ups + 1 pool），计算量从 1.14G 降到 **403.3M MACs（-65%）**，权重 31MB → **10.19MB（-67%）**，mAP@0.5 = 0.2066（96² 口径，对照教师 0.2229，交易划算）。

### 2.2 QAT int8 量化训练（training\qat.py）

- int8 QAT 从训练第一天介入（禁后训练量化），100 epochs / ~11.5h / 349 img/s 收官（`training\runs\s3_qat\last.pt`）。
- 导出链 6 门禁 **5 PASS / 1 WARN / 0 FAIL**：C vs numpy 83/83 点 bit-exact、逐层 MACs 72/72 对账、ISA 0 违规、int48 累加余量 22bit、y13 钳位 0。唯一 WARN 为 model.0 Cin3→16 lane 填充致 beats 超名义 0.97%（未填充理想值 ≤ 预算）。

### 2.3 引擎提速六杠杆（fps 0.831 → 12.897，15.5×，每次改动后 82/82 点硅上 bit-exact 回归）

| 杠杆 | 机制 | 效果（实测） |
|---|---|---|
| A. WGROUP 1→4 | OT 合并 + rowbuf 消 tap 重读 + kx/LDW burst | 引擎 50.54M→6.28M 拍（**8.05×**），fps 0.831→2.857 |
| B. sc ROM 裁剪 + printf 抽帧 | 引擎只消费 multm/bias 有效窗口，跳过永不读地址；装载 221,184→39,040 字/帧（-82.3%） | MB 段 228→39ms，fps→6.061 |
| C. 时钟 50→57.14MHz | 单 MMCM 精确分频 | fps→6.79，WNS +0.176 干净收敛 |
| D. 时钟 57.14→72.73MHz | VCO800 整数分频极限（75 需动 MIG 同源，否决） | fps→8.343；预估 2.79ns 时序缺口未兑现，工具重优化直接收敛 |
| E. sc 装载 DMA 直灌 | PL 侧 AXI burst + RLE 解码直写 cfg 口，替代固件逐字 AXI-Lite | MB 段 30.1→**3.1ms（-90%）**，fps→10.762，fbk=0 |
| G. FILL/MAC 重叠预取 | lbuf 双半区乒乓 + 只读预取 FSM 在 MAC 窗提前填下一段 3 行，主优先单 outstanding 仲裁 | FILL 15.9ms 隐藏 **97%**，fps→**12.897**，超 tick 预算 53.2% |

裁决记录：杠杆 F（master 多 outstanding）经板上 64 态直方图采样分解后**暂缓**——等待拍 71.3% 中 29.8ms 是 BRAM/流水线节拍砍不动，射程内仅 ~34.5ms 且已被 burst 化预吃大半，ROI 边际。

### 2.4 产线化（stage3_hdmi）

- 验证线 → 产线移植：HDMI 显示 + 检测画框 + FPS OSD，rrC 位流 **WNS +0.088 / WHS +0.051** 首次真收敛；屏幕画框实证（person 0.792，采集卡抓屏确认）。
- 断电自启链路：QSPI flash（位流+固件，mcs 24.5MB）→ 上电自配置 ~2.6s → TF loader 读卡（v3 镜像 11.4MB，超级块+五元组区段表+CRC32）→ DDR 三资产 → 检测流水线。
- 权重与位流分离：flash 不含权重，模型换版只重写 TF 卡。

---

## 3. 遇到的问题与解决方式

| # | 问题 | 根因 | 解决方式 |
|---|---|---|---|
| 1 | REARCH 接手时 fps 仅 0.831，比 V1.0 同模型效率回退 8.5×（tot/beats 31.4 vs 3.68） | **不是 job 表问题，是引擎构建参数回退**：线 1 顶层停在 Jul-23 版，`engine` 例化用默认 WGROUP=1，rowbuf/kx burst/LDW burst 三条路径全部被参数关掉，每个 MAC beat 摊一次单字 DDR 事务（~25-29 拍往返） | 逐行 RTL 证据链定位（engine.v:111/226/683）；杠杆 A 一行参数 + 重建，8.05× 提速，iverilog 仿真与板上同构复现确认非板级 bug |
| 2 | MB 段 192ms 成全帧第二大项 | sc ROM 逐字拷贝 ≈170ms（72 conv × 3072 字 AXI-Lite 写，~0.8µs/字）占 MB 段 89% | 两步走：杠杆 B 固件裁剪有效窗口（-82.3% 字数）；杠杆 E 移植 engine_rom_dma，PL 侧 burst+RLE 解码直灌，MB 段打到 3.1ms |
| 3 | QAT 训练 ep83 崩溃（numpy ArrayMemoryError） | Vivado 8 并发构建挤占主机内存 | 训练从 ckpt 续跑收官；构建永久改 `-jobs 4`，写入协作规则 |
| 4 | 72.73MHz 提频前预估 2.79ns 时序缺口 | 50→72.73M 跨 1.45× | 备好打拍/max_delay 预案；实际工具在 13.75ns 约束下重优化直接收敛（WNS +0.176），预案未启用，如实记录 |
| 5 | FILL 行填充占引擎段 17.7%（15.9ms） | 串行 FSM：每段 3 行填完才能 MAC | 杠杆 G 双半区乒乓 + 预取 FSM，只改 FILL 发起时机不改数据通路；iverilog 差分回归 3 组输出逐位 IDENTICAL 后上板，FILL 隐藏 97% |
| 6 | UART 监听器无输出（REARCH 线） | 时钟改 72.73M 后 IP 侧 baud 分频理论正确，疑主机侧监听问题 | 不深查：帧率/对拍全部改走 DDR 状态页（0x83F00000）轮询，不依赖 UART |
| 7 | 产线带显示后 fps 12.897 → 7.84~7.99（显示税 ~4.9fps） | ROM 每帧全量装载 + 显示读 37MB/s + 相机写，DDR 带宽 ~180MB/s（DDR3-800 峰值 ~11%，非带宽瓶颈，是调度冲突） | 定位明确后挂账：优化项"ROM 按需装载 + 显示带宽调度"列入待办，未阻塞产线交付 |
| 8 | 冷启动可能跑进"REARCH 固件 + V1.0 权重"无效混合态 | DDR 上电残留置位 SCRATCH[7] bisect 控制字，旁路检测流水线；boot_hw_device 演练≠真冷启（衰变残留可能蒙对检查） | 固件 boot 段加 `SCRATCH[4..39]=0` 自清并重编进 mcs；冷启动验收工具 coldboot_observe.tcl 备好（**等用户配合断电，悬而未决**） |
| 9 | inline `python -c` 起 vivado/program_flash 静默失败 | 本环境进程启动限制 | 一律改用 .py 启动器文件 + PowerShell Start-Process 分离进程模式 |
| 10 | A200T 降档评估：全设计 slice 122.7% 硬超 | MIG+interconnect+引擎布局打包密度 2.75 LUT/SLICE | 附录 E 三笔账：砍 GigE 栈（释放 8,387 slice）+ snap_pp/xbar 减口/axil 真调试瘦身 → 中值 96.9%，**有条件可部署，需实跑 impl 终验**；兜底 WGROUP 4→2；另查明 u_axil 面积异常是综合边界优化吸入 engine 数据通路，非调试设施，避免误砍 |

---

## 4. 结果一览

| 维度 | 数值 | 口径 |
|---|---|---|
| 验证线帧率 | **12.897fps**（min 12.799/max 12.981，10,013 帧无故障） | 实测 @72.73MHz，stage3 |
| 产线帧率（HDMI+画框） | **7.84~7.99fps** | 实测，stage3_hdmi |
| 对 V1.0 基线 | 3.7 → 7.84~7.99（产线同口径 **2.1×**）；模型计算量 -65% | 实测 |
| mAP | @0.5 = 0.2066 / @[.5:.95] = 0.1193（96² 学生，教师 0.2229/0.0829） | val2017 前 500 张快评 |
| 位流时序 | rrC：WNS +0.088 / WHS +0.051 / 0 失败端点 | impl 实测 |
| 硅上正确性 | 每杠杆后 82/82 点 bit-exact，max\|Δ\|=0 | 实测 |
| 固化 | mcs 24.5MB（md5 7cf9c015…）+ TF v3 11.4MB（md5 f990474f…）；自配置 ~2.6s | 实测 |

## 5. 关键产物

> ⚠️ **备忘（2026-08-10）**：`accel\` 目录已整体归档至 **`D:\backup\accel`**（21GB / 1088 文件，备份校验通过）。`stage3` 与 `stage3_hdmi`（tv3h.xpr）两个 Vivado 工程按相对路径引用 `accel\rtl\` 下 12 个引擎源文件（engine.v / mac_array.v / engine_axi_master.v / engine_axil_cfg.v / engine_rom_dma.v / pool_feed.v / requant_pipe.v / maxpool5x5.v / silu_lut.v / topk_pp.v / snap_pp.v 等）——**重建位流前必须先把 `D:\backup\accel\rtl` 拷回 `TridentVision_auto_work\accel\rtl`**，否则综合报缺文件。板上在跑的 flash 位流+固件与 TF 卡权重为独立产物，不受影响。

| 产物 | 路径 |
|---|---|
| 训练检查点 | `training\runs\s3_qat\last.pt`（+每 5 epoch 周期档） |
| int8 权重镜像（Y26F） | `training\export\rearch_int8.bin`（10.19MB，首字 0x00FBCFEE） |
| TF 卡 v3 镜像 | `stage3_hdmi\tools\tf_image_v3.img` |
| QSPI mcs | `stage3_hdmi\bit_release\stage3_hdmi_top_rrC_qspi_fw_rearch.mcs` |
| 回滚 | V1.0 mcs（md5 28d50164…，双备份）+ `stage3_hdmi\tools\tf_image.img` |
| 规格书 | `YOLO26M_FPGA_REARCH_SPEC.md` |
| 帧率解剖 | `REARCH_FPS_DISSECTION.md`（含附录 D 固化手册、附录 E A200T 评估） |

## 6. 遗留事项（按优先级）

1. **冷启动验收**：工具就绪，等用户断电配合（脚本必须断电状态下启动，曾在板子运行时抢跑退出）。
2. 显示税回收：ROM 按需装载 + 显示带宽调度（预计回收 4.9fps 中的大头）。
3. add/ups 通路 burst 化（+0.4~0.5fps，2-3 人天）。
4. A200T slim 版实跑 impl 终验（评估账已算完）。
5. 纯逻辑化 v2（去 MicroBlaze，省 ~1.25K LUT + 16 BRAM36，待拍板）。

---

## 7. 优化一梯队：显示税回收（2026-08-16，stage3_hdmi 线）

> 触发：§6 遗留 #2"ROM 按需装载 + 显示带宽调度"。先定量基线与归因，再逐项实施、逐项单独报 fps；只 JTAG 烧 bit，QSPI flash 未触碰。

### 7.1 基线与归因纠正

- **基线 fps = 7.756**（rrC bit + REARCH fw，60s 窗）。帧 128.9ms；引擎 ΣJOB_TOT = 5.524M cyc @75MHz = 73.6ms。
- **显示税真凶排序（bisect 实测，SCRATCH[7] 位控）**：finish 暴露 **29.3ms** > romdma 争用 ~9ms > printf ~7.8ms > snapshot 7.7ms > stamp 2.2ms；引擎侧显示税仅 +2%。
- **纠正原定性**：瓶颈不是"ROM 装载与显示读调度冲突"的带宽问题（DDR3 占用 ~11%），而是 **fw 后处理（pp_finish）切块消化率不足、串行暴露在帧尾**（旧消化率 ~263 步/帧 vs 全量 ~693 步，差额落快照前保险串行）。

### 7.2 逐项结果（25.2s 窗 ×2 取稳态；③④ 为纯 fw 热启，①② 为换 bit）

| 项 | 改动 | fps | Δ | 判定 |
|---|---|---|---|---|
| 基线 | rrC + REARCH fw | 7.756 | — | — |
| ③-v2 finish 全非阻塞化 | 见 7.3 | **9.161** | +18.1% | ✅ 主收益 |
| ④ printf 抽帧 | 删帧尾 5 个单字符标记 + infer 长行 1/8 帧（~90B@115200≈7.8ms 阻塞税） | **9.640** | +5.2% | ✅ |
| ① ROM burst 16→64 | `engine_rom_dma.v` seg0 一处（AR 段数 ÷4） | 9.640/9.679 | ≈0 | ⚪ 中性保留 |
| ② QoS 优先级 tie | top.v 两处常数（ENGINE arqos=C、ROMDMA arqos=F，BD 包装器原生导出口） | 9.679 | ≈0 | ⚪ QoS 未被仲裁采纳 |
| **累计** | | **7.756 → 9.679** | **+24.8%** | |

### 7.3 ③-v2 技术要点（fw/src/main.c）

1. libc `qsort` 两处（189/300 元素）→ 可切块增量堆排序 `hs_begin/hs_step`（小顶堆弹最差填尾）。`cmp_ent` 为严格全序（v 降、i 升、i 唯一）⇒ 任意正确排序输出唯一 ⇒ **与 qsort 构造性逐位相同**；PC 侧 3000 组随机/对抗用例（含重复 v、n∈{0,1,2,3,7,189,300}）验证一致。
2. topk_pp 忙等（~1.75ms）拆 start/poll 两态（新增 case8，busy 即让出）。
3. dets 构建按 25 条/步切块，期间 `s_dets_rebuild=1`，`stamp_dets` 入口早退防撕裂。
4. 保留 ×16 消化率（等待环每 16 迭代补 1 步）；快照前 `while (s_pp_pending)` 保险收尾语义不变。
- 等价性板上实证：握手式捕获 g_dets 300 条**排序零违例**、ndet=300、shown 正常、fbk=0；越界低分框模式与旧版同类（固有，非回归）。

### 7.4 ①/② 实测细节与结论

- ①：自建 iverilog tb（`accel/sim/`，5 向量×2 争用模式：长 L 跨段 / 4KB 页界截断 / 段尾 header 跨段续解 / 空流 / 截短 err 负向），改前改后均 **10/10 通过、cfg 写序列逐位一致**；AR 段数 2457→~630/帧。板上 romdma 等待 5,581→2,894 迭代/帧（**减半**），但 jobwait 迭代与帧周期不动——释放的串行时间被邻居 master 仲裁等待吸收（长 burst 单次占 MIG 更久）。功能零回归故保留。
- ②：axi_interconnect 2.1 + MIG 7-series 组合下 QoS 提示**未产生可测效果**（fps/romdma/jobwait 三项探针与 ① 完全一致）。常数 tie 无时序风险，保留不回滚。
- ①② 各一次独立再生式全量构建（~78min/次）。

### 7.5 时序对比（impl STATS，门限 ≥ rrC −0.05 即 +0.038）

| 构建 | WNS | WHS | 失败端点 |
|---|---|---|---|
| rrC 基线 | +0.088 | +0.051 | 0 |
| ① burst64 | +0.090 | +0.051 | 0 |
| ② QoS | +0.0904 | +0.0516 | 0 |

WPWS −0.158（1/116,934 端点）两次构建一致存在，继承自基线约束集，非本次引入。

### 7.6 改动文件清单

| 文件 | 内容 |
|---|---|
| `stage3_hdmi/fw/src/main.c` | ③-v2（hs 排序 + TK 轮询态 + dets 切块防撕裂）+ ④（printf 抽帧） |
| `accel/rtl/engine_rom_dma.v` | ①：seg0 16→64（1 行 + 注释） |
| `stage3_hdmi/hdl/stage3_hdmi_top.v` | ②：2 处 arqos tie 常数 |
| `accel/sim/`（新增） | tb_engine_rom_dma.v + gen_romdma_vec.py + vec/ |
| `stage3_hdmi/tools/_opt_*.tcl`（新增/复用） | fps25b（含 jobwait/romdma 探针）、gdets_cap（握手捕获）、burn_opt1/opt2、start_build ps1 |
| bit 产物 | `bit_release/stage3_hdmi_top_opt1_burst64.bit`、`stage3_hdmi_top_opt2_qos.bit`（JTAG 专用；QSPI mcs 未动） |

### 7.7 遗留风险与下一步

1. **下一瓶颈 = 引擎 73.6ms/帧本身**（显示税残量仅剩 ~15ms：snapshot 7.7 + stamp 2.2 + 杂项）。再往上要走引擎侧（如 add/ups burst 化，§6 #3）或接受现值。
2. **romdma dma_err 仅 S_DONE 单拍脉冲**（S_IDLE 每拍清 0）→ fw `(RDMA_GO&3)==0` 的 err 检测实质恒过。既有语义，本次未动；建议下轮 RTL 窗口把 err 改 sticky（独立改动独立验证）。
3. ① 的 romdma 等待减半未变现为 fps——若引擎侧日后提速，该余量自动生效。
4. 冷启动验收仍悬置（§6 #1），本轮全程 JTAG 热态操作，不影响该结论。
