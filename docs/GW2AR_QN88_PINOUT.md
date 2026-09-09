# GW2AR-LV18-QN88C8 LVDS 引脚确定表

来源：[Gowin]UG115-1.7.2_GW2AR-18器件Pinout手册.xlsx（Pin List / True LVDS / Power 三个 sheet，权威）
交叉验证：DS226 v2.6 数据手册 "QN88 = 66 用户 IO / 22 对 True LVDS" ✓ 数量吻合

## 1. True LVDS 引脚对全表（22 对）

| # | Bank | P 端（焊盘号） | N 端（焊盘号） | 复用功能冲突 | 本项目可用性 |
|---|---|---|---|---|---|
| 1 | 0 | IOT4A (86) | IOT4B (85) | 无 | ✅ 自由 |
| 2 | 0 | IOT6A (84) | IOT6B (83) | 无 | ✅ 自由 |
| 3 | 1 | IOT30A (77) | IOT30B (76) | GCLKT_1/GCLKC_1 | ⚠️ 全局钟输入候选 |
| 4 | 1 | IOT34A (75) | IOT34B (74) | 无 | ✅ 自由 |
| 5 | 1 | IOT40A (73) | IOT40B (72) | 无 | ✅ 自由 |
| 6 | 1 | IOT44A (71) | IOT44B (70) | 无 | ✅ 自由 |
| 7 | 2 | IOR26A (6) | IOR26B (7) | **TCK/TDI** | ❌ JTAG 占用 |
| 8 | 3 | IOR33A (62) | IOR33B (61) | **MI/D7、MO/D6** | ❌ MSPI 启动占用 |
| 9 | 3 | IOR38A (54) | IOR38B (53) | DIN/DOUT（CPU 链式配置） | ⚠️ 纯 MSPI 启动时可用 |
| 10 | 3 | IOR49A (49) | IOR49B (48) | 无 | ✅ 自由 |
| 11 | 4 | IOB30A (35) | IOB30B (36) | GCLKT_4/GCLKC_4 | ⚠️ 全局钟输入候选 |
| 12 | 4 | IOB34A (37) | IOB34B (38) | 无 | ✅ 自由 |
| 13 | 4 | IOB40A (39) | IOB40B (40) | 无 | ✅ 自由 |
| 14 | 5 | IOB6A (25) | IOB6B (26) | 无 | ✅ 自由 |
| 15 | 5 | IOB8A (27) | IOB8B (28) | 无 | ✅ 自由 |
| 16 | 5 | IOB14A (29) | IOB14B (30) | 无 | ✅ 自由 |
| 17 | 5 | IOB18A (31) | IOB18B (32) | 无 | ✅ 自由 |
| 18 | 5 | IOB24A (33) | IOB24B (34) | 无 | ✅ 自由 |
| 19 | 6 | IOL29A (10) | IOL29B (11) | GCLKT_6/GCLKC_6 | ⚠️ 全局钟输入候选 |
| 20 | 6 | IOL47A (15) | IOL47B (16) | LPLL2 反馈脚 | ⚠️ PLL 外部反馈不用时可用 |
| 21 | 6 | IOL49A (17) | IOL49B (18) | 无 | ✅ 自由 |
| 22 | 6 | IOL51A (19) | IOL51B (20) | 无 | ✅ 自由 |

**残缺对（不可作 LVDS）**：IOR29A/GCLKT_3(pin63，B 端未引出)、IOR31A/MODE2(pin 内部接地)、IOR35A(pin57，B 端未引出)、IOB42B(pin42，A 端未引出)。

## 2. 关键约束（Pinout Power sheet 实测提取）

1. **Bank 电压锁定**：QN88（内嵌 SDR SDRAM 版）的 **VCCIO2/3/6/7 与内嵌 SDRAM 接口相连，必须 3.135~3.6V**；只有 **VCCIO0/1/4/5 可自由设定（1.14~3.6V）**。
   → **LVDS 输出（LVDS25，需 VCCIO=2.5V）只能放在 Bank0/1/4/5**（共 14 对：#1~6、#11~18）。
   → Bank2/3/6 的 LVDS 对（#7~10、#19~22）只能做 **LVDS 输入**（差分接收对 VCCIO 无此限制）或 3.3V TLVDS 模拟输出（需电阻网络，不推荐高速用）。
2. **固定功能脚**：JTAG = TDO(pin8)/TMS(pin5)/TCK(pin6)/TDI(pin7)；MSPI = MCS_N(60)/MCLK(59)/MI(62)/MO(61)；RECONFIG_N(pin9)；MODE0/1(pin88/87)；EXTR(pin47)。
3. **不耗 LVDS 对的时钟输入脚**：IOT27A/GCLKT_0(pin80)、IOT27B(pin79)、IOL7A/LPLL1_T_in(pin4)、IOL45A/LPLL2_T_in(pin13)、IOR45A/RPLL2_T_in(pin51)、IOR29A/GCLKT_3(pin63)。
   → **50MHz 有源晶振走 pin80（GCLKT_0），一对 LVDS 都不占用。**

## 3. 可用性汇总

- 总数 22 对；扣除 JTAG(#7)、MSPI(#8) → **20 对工程可用**（#9 在纯 MSPI 启动下也可用，计 21）。
- 其中**输出方向**（VCCIO 2.5V 的 Bank0/1/4/5）14 对；**输入方向**（Bank2/3/6，3.3V）6~7 对。

## 4. 六片方案引脚分配建议

| 片 | LVDS 需求 | 分配建议 |
|---|---|---|
| U1 预处理/显示/主控 | TMDS_TX ×4 + ACT_TX ×2 + BBOX_RX ×1 = 7 对 | TMDS → Bank5 #14~18（pin25~34 连续，VCCIO5=2.5V）；ACT_TX → Bank1 #4~5（pin70~75，VCCIO1=2.5V）；BBOX_RX → Bank3 #10（pin48/49，3.3V 输入无约束） |
| U2~U5 推理（每片） | ACT_RX ×2 + ACT_TX ×2 = 4 对 | RX → Bank3 #10 + #9（3.3V 输入）；TX → Bank5 #14~15（2.5V 输出） |
| U6 推理/尾片 | ACT_RX ×2 + BBOX_TX ×1 = 3 对 | RX → Bank3 #10 + #9；TX → Bank5 #14 |

每片余量 ≥13 对，留给后续双目/多相机/级联扩展。
单端 IO 需求（RGMII 12 + SDIO 6 + UART + 74CBT3251 选择线 S[2:0] 等）与上述分配无冲突，详见 Rev B 原理图。

---
2026-07-31 编制 · 对应原理图 Rev B · 若换封装/型号（如 EQ144）此表作废重查
