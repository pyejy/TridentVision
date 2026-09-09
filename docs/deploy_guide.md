# 部署指南（Deploy Guide）

> 目标：从零把 TridentVision 部署到 K325T 自定义板，达到"上电自启、HDMI 实时画框"的产线形态。
> 读者默认有 Vivado 基础。所有步骤在 Windows 10/11 + Vivado 2024.1 实测。
>
> *English summary at the bottom.*

---

## 1. 接线拓扑

| 连接 | 说明 | 检查点 |
|---|---|---|
| 相机 → 板 | 海泰 HT-GE34GC-T1-C，网线**直连**板上网口 | 两端卡扣到位，**勿经过交换机** |
| TF 卡 → 板 | ≥4GB SDHC，已刷 TF 镜像 | **运行全程严禁拔插** |
| HDMI → 显示器 | 板 HDMI 出 → 显示器（640×480@60） | 显示器提前开机、选对输入源 |
| 电源 | 板子电源 + 相机独立电源 | 两路都上电；相机可先于/同时于板上电 |
| JTAG（仅开发期） | Xilinx 下载器 → PC | 产线运行不需要 |

## 2. TF 卡镜像烧录

镜像由 `fpga/stage3_hdmi/tools/gen_tf_image*.py` 从 `assets/` 生成。布局（与 `tfload/tf_loader.v` 同步维护，改布局只需重跑工具重做卡）：

```
LBA 0        SUPER 超级块 512B：magic "TRIDENT3" + fmt_ver + total_lbas + 五元组区段表（各段 CRC32）
LBA 1..15    保留
LBA 16       WEIGHTS → DDR 0x80080000（int8 权重镜像，assets/mem_weights.bin 10MB）
LBA 62848    ROM 段  → DDR 0x8A04_0000 起（rom_blob/rom_rle 等，依镜像版本）
```

> 上表为 v1/v2 版实测布局实例；REARCH v3 镜像（11.4MB）布局以 `gen_tf_image_rearch.py` 头部注释为准。

烧录步骤（详版含排错见 [tf_card_flash.md](tf_card_flash.md)）：

```bat
python fpga/stage3_hdmi/tools/gen_tf_image_rearch.py   :: 生成 tf_image_v3.img
:: 用 Win32DiskImager（或 dd）把 img 原样写入 TF 卡物理起始扇区
```

验收：板端 boot 日志 `TF terminal: done=1 ...`；或 JTAG 读 DDR 0x80080000 首字应为 `0x00FBCFEE`（Y26F 镜像 magic）。

## 3. 位流构建与 QSPI 固化

```bat
cd fpga/stage3_hdmi
"C:\Xilinx\Vivado\2024.1\bin\vivado.bat" -mode tcl -source build_stage3_hdmi.tcl
:: 从零建工程（BD + MIG(mig_a.prj) + 引擎 RTL(rtl/) + display/gige/tfload + rgb2dvi），全量约 78min
:: 产物 stage3_hdmi_top.bit → write_cfgmem 生成 mcs（SPI x4，Macronix MX25L25645G 参数见工程脚本）
```

烧 QSPI：vivado `program_flash` 或 hw_server 流程；**固件已含在 bit 内**（LMB BRAM 初始化），无需单独烧。

## 4. 上电时序（验收锚点）

| 阶段 | 实测值 | 口径 |
|---|---|---|
| Flash 自配置 | ~2.6s | REARCH 固化版实测 |
| GVCP 初始化开流 → 相机画面上屏 | ~26s | V1.0 固化版 v5 实测锚点（断电自启验证，N≥3） |
| TF 加载 → 识别画框叠加 | ~33s | 同上 |
| 稳态帧率 | 产线 9.679 fps（REARCH）/ 3.4–3.5 fps（V1.0 v5） | 板上实测 |

客户话术（历史版）："上电约半分钟出图——前半分钟是 FPGA 自举和神经网络权重加载，全程无电脑参与。"

## 5. 烧板 SOP（开发期 JTAG，血泪纪律）

1. **每次换 bit 必走全量重灌**：`fpga -f` 重配置期 MIG 刷新中断 → DDR 权重/ROM 区 14~16% bit 翻转（坏描述符会喂出引擎真挂死）→ 烧 bit 后必须重灌 weights/rom/输入资产。
2. **`dow` 前必 `rst -processor`**：跑飞的 MicroBlaze 带野总线进新固件 = 假挂死。
3. **"换 bit 必踢相机"**：烧板停滞期相机错过 GVCP 发现窗 → 相机楔死（详见[故障案例集](troubleshooting_index.md#case-gige)）→ 烧板流程尾部断电重启相机或等待看门狗自愈。
4. `cam_pwr` 低有效（reg=3 保供电）。
5. 判固件死活先看 vectors 与 .text 是否真在 DDR（bootloop/ctors 假象）。

## 6. 验收清单

- [ ] 上电 26s 前后出相机画面、33s 前后出框（冷启口径）
- [ ] 左上角 FPS 数字每帧刷新
- [ ] 断相机电源复插 → ~10.3s 自愈（GVSP 看门狗）
- [ ] 断网复插 → 画面自动恢复
- [ ] （可选）JTAG 读状态页 0x83F00000 帧计数自增、SCRATCH[7]=0

---

## English Summary

Wiring: camera → board Ethernet **directly** (no switch), TF card seated (never hot-plug), HDMI out, two power rails. Generate the TF image with `gen_tf_image_rearch.py` (SUPER block "TRIDENT3" @LBA0, WEIGHTS @LBA16→0x80080000, ROM @LBA62848) and raw-write it to the card. Build the bitstream with `build_stage3_hdmi.tcl` (~78 min), then either JTAG-boot for development or write_cfgmem→QSPI for production. Boot anchors: self-config ~2.6s; camera picture ~26s, boxes ~33s (V1.0 fixed-image measurement). **Burn SOP**: after every bit change, re-flash all DDR assets, `rst -processor` before `dow`, and power-cycle the camera (it wedges when it misses the GVCP discovery window during reconfiguration).
