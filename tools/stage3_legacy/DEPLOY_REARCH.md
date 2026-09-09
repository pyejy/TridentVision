# REARCH-v1 K325T 上板部署包（stage3 线 1）

> 生成日期：2026-08-05。模型：REARCH-v1（85 jobs：72 conv + 10 add + 2 ups + 1 pool，全 ReLU）。
> 与 V1.0（139 jobs，SiLU）资产**不兼容**；V1.0 资产已备份于 `stage3/assets/v1_silu/`、
> `stage3/fw/main_v1_silu.c.bak`、`stage3/lut_silu_*.mem.silu.bak`、
> `stage3/vivado/.../stage3_top.bit.silu_v1.bak`。

## ReLU 方案（拍板：LUT 内容重烧，RTL 零改动）

引擎激活路径（`accel/rtl/requant_pipe.v` S3）：`v13 = cfg_act ? silu_lut(y13) : y13`。
`cfg_act=0` 只是**恒等旁路，不是 ReLU**（负值会漏过去）→ 运行时旁路不可行。
`silu_lut.v` 是 $readmemh ROM（256 段插值，域 [-8,24] Q6.13），而 **ReLU 在该结构下精确可表**：
x=0 恰在段边界（idx=64），负段 Y=0/DY=0、正段 Y=x0/DY=1024（斜率 1）→ 逐点 max(0,x)。
`stage3/tools/gen_relu_lut.py` 生成表项并**穷举 267K 点验证**（唯一例外 x=196608 固有 1-LSB
角点，RTL mux 边界所致，SiLU 表同构，G4 容差内）。
故：只换 `stage3/lut_silu_{y,dy}.mem` **内容**为 ReLU，文件名/RTL/固件/job 语义全不动，
重建 bitstream 即得精确 ReLU。新 job 表 65 层 act=1 走 LUT=ReLU，20 层 act=0（add/pool/ups/
head 输出层）旁路恒等——与 golden C 语义一致。

## 一条命令

```bat
cd stage3\tools && burn_rearch.bat
```

链路：① `gen_stage3_assets_rearch.py`（training/export/sim_net → assets/*.bin + prog_table.h，
85 jobs，含 V1.0 资产自动备份与头字回验表）→ ② `build_fw_gcc.sh`（mb-gcc 直编固件，
**必须保留** `-mno-xl-barrel-shift -mno-xl-pattern-compare`（极简 MB 硅上实证））→
③ 检查 bitstream 存在 → ④ `start_rearch_flow.py`（分离启动 UART 监听 + xsct 烧录）。

bitstream 重建（仅 LUT 内容变化时仍需）：

```
python stage3/tools/gen_relu_lut.py          REM 已跑过则跳过（表已在 stage3/ 根目录）
python stage3/tools/start_rebuild_relu.py    REM 分离启动，20~40min；轮询 build_run_stage3.log
```

## 烧录后观测

- UART COM10 @115200：`=== FW: ALL 85 JOBS DONE ===` → `[STAT] cyc_tot=… cyc_mac=… util=… engine=…ms`
  → `[SLOW] top5: …` → `[FRAME] n tot=… mac=… eng=…ms` 连续流（行率 = 实测 fps）。
- `uart_fps_rearch.py` 退出时自动汇总 fps mean/min/max（`tools/uart_fps_out.txt`）。
- 停止监听：`echo. > stage3\tools\uart_stop.flag`。

## 数值对拍（硅上 vs golden C，可选但强烈建议）

```
python stage3/tools/run_xsct.py dump_board_rearch.tcl dump_rearch_out.txt
python stage3/tools/check_stage3_rearch.py
```

期望 `PASS=82 FAIL=0 / 82`（golden = rearch_fixed.exe --dump，与 numpy 整数黄金 83/83 bit-exact；
本对拍同时坐实 ReLU LUT 在硅上的正确性）。

## 关键口径

- DDR 映射（与 V1.0 相同）：input @0x8000_0000（288KB）、weights @0x8008_0000（10.19MB）、
  rom_blob @0x8400_0000（864KB，72×3072 u32）；激活区 @0x8200_0000 起 1.81MB。
- 引擎时钟 50MHz（BD clk_wiz clk_out3；stage3_top.v 头注释）。
- 帧时对照（规格书 §4）：util27% 档 118.8ms/8.42fps；util40% 档 81.9ms/12.21fps；G6 门 ≥8.0fps。
- 实测判读：`[STAT]` 的 engine=Σcyc_tot/50MHz 应对照 ~90ms（util27 档引擎段），
  util=Σcyc_mac/Σcyc_tot 对照 27%→40% 红利兑现度；[FRAME] 行率含 MB 调度+UART 开销（NE 28.7ms 口径）。
