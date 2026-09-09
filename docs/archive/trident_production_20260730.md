# TridentVision 现役生产程序（2026-07-30 固化版）

本目录 = 当前板子上运行的完整程序集。旧 stage-2 工程已归档于
`backups/trident_stage2_full_archive_20260730.tar.gz` 与 `backup_stage2_20260720/`。

## 文件清单

| 文件 | 大小 | 用途 |
|---|---|---|
| `stage3_hdmi_top_rr3_qspi_fw_v5.bit` | 8.6MB | 正式比特流（75MHz 引擎域，含 v5 固件于 LMB BRAM），即 QSPI Flash 中烧录内容 |
| `stage3_hdmi_top_rr3_qspi_fw_v5.mcs` | 24.3MB | QSPI Flash 烧写镜像（Macronix MX25L25645G，SPI x1/x2/x4） |
| `stage3_hdmi_top_rr3_qspi_fw_v5.prm` | 407B | write_cfgmem 参数文件 |
| `tv3h_fw.elf` | 140KB | MicroBlaze 固件 v5（已含在 bit 内；单独留档供 JTAG 开发调试用） |
| `tf_image_v2.img` | 32.7MB | TF 卡镜像（Win32DiskImager 刷入 ≥4GB SDHC 卡）：WEIGHTS@LBA16（31MB→0x80080000, CRC 0x04cf63ff）+ ROM 合并段@LBA62848（→0x8A000000, CRC 0x6934f86d） |

## 版本基线

- 硬件：rr3 构建（pll↔eth CDC 约束正式切断，时序 WNS -1.475 全为既有文档化类别）
- 固件：v5（修复冷启动 .ddrbss 垃圾画框假死：g_ndet 显式初始化 + cam_rect 坐标钳位）
- 启动链：上电 → Flash 自配置（数秒）→ GVCP 初始化开流（相机画面上屏 ~26s）→ TF 加载器读卡（~52s，CRC 逐区校验）→ MicroBlaze 放行 → 识别画框（~33s）
- 性能：识别 3.4–3.5 fps（三采样均值 3.46），相机 ~16.6fps，四帧闸门 134/134×4 逐位一致
- 可靠性：GVSP 看门狗 armed（流静默 3s 检出，断电场景复电后 ~10.3s 零干预自愈）；cam_power 低有效极性已修正
- 验证：首次真实断电自启成功（26s 出图 / 33s 画框），N=3 循环进行中

## 相关文档

- 演示流程：`../演示checklist.md`
- 工程全程记录：`../accel/M4C_INTEGRATION.md`（§34 固化章节）
- 项目总结：`../YoloV26M_FPGA_V1.0_总结.md`
