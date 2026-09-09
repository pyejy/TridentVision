# GW2AR-LV18-QN88C8 六片引脚分配表（引脚级约束，PCB 设计直接输入）

> 版本：Rev C 对应 · 2026-07-31 编制
> 依据：
> - `GW2AR_QN88_PINOUT.md`（22 对 LVDS 全表 / Bank 电压锁定 / 残缺对 / 免 LVDS 时钟脚）——**全部约束已遵守**
> - `[Gowin]UG115-1.7.2_GW2AR-18器件Pinout手册.xlsx` Pin List / Power sheet（88 焊盘全表、电源推荐值）
> - `[Gowin]UG206-1.9.3` 原理图指导手册：**GW2AR-18 MSPI = MODE[2:0]=000**（覆盖 TN712 小蜜蜂家族表的 010，器件专属文档优先）、TCK 4.7K 下拉、EXTR 10K(1%) 下拉、RECONFIG_N 4.7K 上拉、配置期间全 GPIO 高阻弱上拉
> - `[Gowin]UG289-2.2.1` GPIO 指南：**GW2AR-18 片内 100Ω 差分输入匹配仅在 Bank0/Bank1**（故全部 LVDS RX 落 Bank0/1）
> - `[Gowin]DS226-2.6` 数据手册 §2.4.1 I/O 电平标准表：**LVCMOS33D 伪差分输出 VCCIO=3.3V、驱动 4/8/12/16/24mA**（Rev C HDMI 前端依据）
> - `原理图/Tang_Nano_20K_3923_Schematics.pdf`（同款 GW2AR-LV18-QN88C8 官方量产板）：**Rev C 订正唯一外部依据**——VCCO4/5=3.3V、TMDS AC 耦合前端、DDC/HPD/CEC 辅助电路
> - `GW2AR_BOM_ROLES.md`（六片角色）、`GW2AR_6chip_schematic.png` Rev C（连接关系）

---

## 0. 六片通用节（固定功能脚 / 电源脚 / 全局注记）

### 0.1 固定功能脚（6 片完全相同）

| 焊盘 | 管脚名 | Bank | 功能 | 方向 | 电平 | 备注（电阻/约束） |
|---|---|---|---|---|---|---|
| 5 | IOR25B/TMS | 2 | JTAG_TMS | 输入 | 3.3V（锁定 Bank） | 内部弱上拉；接 J3（TCK/TMS 星型广播） |
| 6 | IOR26A/TCK | 2 | JTAG_TCK | 输入 | 3.3V | **PCB 4.7K 下拉（UG206 强制）**；J3 广播 |
| 7 | IOR26B/TDI | 2 | JTAG_TDI | 输入 | 3.3V | 内部弱上拉；经 U9a/b(74CBT3251) 选择 |
| 8 | IOR25A/TDO | 2 | JTAG_TDO | 输出 | 3.3V | 经 U9a/b 选择回 J3 |
| 9 | IOR31B/RECONFIG_N | 3 | RECONFIG_N | 输入 | 3.3V | 内部弱上拉 + **外 4.7K 上拉至 VCCIO3**（UG206 参考电路）；低脉冲触发重配置 |
| 59 | IOR34B/MCLK/D4 | 3 | MSPI_MCLK | 输出 | 3.3V | 到本片 W25Q128；普通读模式 **≤30MHz**（FASTRD_N 悬空为高，见注记 5.5） |
| 60 | IOR34A/MCS_N/D5 | 3 | MSPI_CS_N | 输出 | 3.3V | W25Q128 CS |
| 61 | IOR33B/MO/D6 | 3 | MSPI_MO | 输出 | 3.3V | |
| 62 | IOR33A/MI/D7 | 3 | MSPI_MI | 输入 | 3.3V | |
| 87 | IOR30B/MODE1 | 3 | MODE1 | 输入 | 3.3V | **外 1K 下拉 → 0**（内部弱上拉须克服，UG206 推荐下拉 1K） |
| 88 | IOR30A/MODE0 | 3 | MODE0 | 输入 | 3.3V | **外 1K 下拉 → 0**；MODE2 未引出、片内接地 → **MODE[2:0]=000 = MSPI 启动**（UG206 表 7，QN88 支持 MSPI ✓） |
| 47 | EXTR | — | 参考电流 | — | — | **10K(1%) 下拉到地（UG206 强制）**，非普通地脚 |
| 80 | IOT27A/GCLKT_0 | 0 | CLK50M | 输入 | 3.3V | 50MHz 有源晶振直驱，**免 LVDS 对**；UG206 晶振参考电路（磁珠 MH2029-221Y 可选） |

注：READY/DONE/JTAGSEL_N 在 QN88 **未封装引出**（已查 Pin List 核实），仅靠内部弱上拉，无需任何外部元件。

### 0.2 电源 / 地脚（22 焊盘，6 片完全相同）

| 焊盘 | 网络 | 电压 |
|---|---|---|
| 1, 22, 45, 66 | VCC（核） | **1.0V**（0.95~1.05） |
| 14, 50 | VCCPLLL1 / VCCPLLR1 | **1.0V**（建议磁珠+电容滤波自 VCC） |
| 3, 12, 64 | VCCX/VCCIO2/VCCIO6/VCCIO7（片内相连） | **3.3V**（3.135~3.6，给内嵌 SDR SDRAM；且 VCCX≥最大 VCCIO ✓） |
| 58 | VCCIO3 | **3.3V**（锁定） |
| 78 | VCCIO0 | 3.3V（本设计设定） |
| 67 | VCCIO1 | 2.5V（本设计设定） |
| 44 | VCCIO4 | 2.5V（本设计设定） |
| 23 | VCCIO5 | 2.5V（本设计设定） |
| 2, 21, 24, 43, 46, 65, 68 | VSS | GND |
| EPAD | 散热焊盘 | 强烈建议接地（非强制） |

### 0.3 全局注记

1. **Bank 电平一致性**：每 Bank 单一 VCCIO。U1：B0=3.3 / B1=2.5 / B2·B3·B6·B7=3.3（锁定） / B4=2.5 / **B5=3.3（Rev C 由 2.5 改，见注记 4）**；U2~U6：B5 维持 2.5V（ACT/BBOX LVDS25 输出刚需）—— 已逐 Bank 核对无冲突。
2. **LVDS P/N 极性（PCB 防反接）**：表中每对给出 P 端（A 脚）/N 端（B 脚）焊盘号；链路两端必须 P→P、N→N。TMDS 反接 = 无图像；ACT/BBOX 反接 = 数据极性全反、链路不通。
3. **LVDS RX 端接**：GW2AR-18 片内 100Ω 匹配**仅 Bank0/1 有**（UG289 3.3.2），故六片 LVDS RX 全部落 Bank0/1 并**使能片内 100Ω，外部免端接电阻**。若后续把 RX 扩到 Bank2/3/6，必须外加 100Ω 跨接。
4. **TMDS_TX（U1）（Rev C 订正）**：U1 Bank5 **VCCIO=3.3V**，IO 标准 **LVCMOS33D 伪差分输出**（DS226 §2.4.1：VCCIO 3.3V、驱动 4/8/12/16/24mA；约束写法 `IO_TYPE=LVCMOS33D`，**待 Gowin 工具实测验证**，若 QN88 工具链拒收则退 LVPECL33E 或在 RTL 并接反向输出 TLVDS_OBUF——见 cst 注释）。前端**改 AC 耦合**（Rev B "DC 耦合直连/源端无端接"结论作废）：FPGA → **100nF×8 AC 耦合** → **499Ω(1%)×8 下拉到 GND**（与显示器端 50Ω 上拉分压，把共模设在 ≈3.0V TMDS 标准点）→ **RCLAMP0524P ESD 阵列 ×2** → HDMI 座。依据 `原理图/Tang_Nano_20K_3923_Schematics.pdf`（同款 GW2AR-LV18-QN88C8 官方量产板）DVI 前端逐页核图。4 对走线 100Ω 差分阻抗、对内等长 ≤0.5mm、对间 ≤2mm。**HDMI 辅助信号（Rev C 新增）**：DDC_SCL/SDA 经 2N7002×2 双向电平转换到 5V 域（FPGA 侧 2.2K 上拉 3.3V、座侧 2.2K 上拉 +5V）；HPD 经 5.1K + ESD 输入；CEC 可选（27K 上拉 + 100R 串 + 肖特基）；座 +5V(pin18) 经肖特基馈电 + 100nF/16V。
5. **MSPI 启动**：MODE=000；MCLK ≤30MHz 普通读（FASTRD_N 内部弱上拉为高）；比特流 ≈1MB 级，启动 <0.5s，满足整机 ~5s 指标。启动后 59~62 转用户 IO，供用户逻辑读 W25Q128 内的权重缓存段。
6. **启动期间 IO 状态**：配置完成前全部 GPIO 高阻 + 内部弱上拉（UG206）——涉及外部默认态的网络（JTAG_S[2:0]、NRST 总线）已按下文配外部电阻确保确定态。

---

## 1. U1 预处理/显示/主控片

### 1.1 已用脚（49 用户 IO，Rev C +4：DDC/HPD/CEC）

| 焊盘 | 管脚名 | Bank | 分配功能 | 网名 | 方向 | 电平标准 | 备注 |
|---|---|---|---|---|---|---|---|
| 4 | IOL7A/LPLL1_T_in | 7 | RGMII 接收时钟 | RGMII_RXC | 输入 | LVCMOS33 | **LPLL1 直接输入**：125MHz 进 PLL 调相采样，RGMII 时序最稳 |
| 10 | IOL29A/GCLKT_6 | 6 | 复位分发 | NRST_OUT | 输出 | LVCMOS33 | **单根总线**星型到 U2~U6；源端串 22Ω；总线 4.7K 下拉（见 4.1） |
| 11 | IOL29B/GCLKC_6 | 6 | 相机电源控制 | CAM_PWR | 输出 | LVCMOS33 | 相机负载开关 EN，上电软件默认关 |
| 13 | IOL45A/LPLL2_T_in | 6 | RGMII 接收控制 | RGMII_RX_CTL | 输入 | LVCMOS33 | |
| 15 | IOL47A | 6 | PHY 管理时钟 | PHY_MDC | 输出 | LVCMOS33 | ≤12.5MHz |
| 16 | IOL47B | 6 | PHY 管理数据 | PHY_MDIO | 双向 | LVCMOS33 | 外 1.5K 上拉（MDIO 惯例） |
| 17 | IOL49A | 6 | RGMII 接收数据 | RGMII_RXD0 | 输入 | LVCMOS33 | |
| 18 | IOL49B | 6 | | RGMII_RXD1 | 输入 | LVCMOS33 | |
| 19 | IOL51A | 6 | | RGMII_RXD2 | 输入 | LVCMOS33 | |
| 20 | IOL51B | 6 | | RGMII_RXD3 | 输入 | LVCMOS33 | |
| 25 | IOB6A | 5 | HDMI TMDS | TMDS_D2_P | 输出 | **LVCMOS33D**（对 #14 P） | **AC 耦合：100nF + 499Ω 下拉 + RCLAMP0524P**（Rev C，仿 Tang Nano 20K） |
| 26 | IOB6B | 5 | | TMDS_D2_N | 输出 | LVCMOS33D（#14 N） | 同上 |
| 27 | IOB8A | 5 | | TMDS_D1_P | 输出 | LVCMOS33D（#15 P） | 同上 |
| 28 | IOB8B | 5 | | TMDS_D1_N | 输出 | LVCMOS33D（#15 N） | 同上 |
| 29 | IOB14A | 5 | | TMDS_D0_P | 输出 | LVCMOS33D（#16 P） | 同上 |
| 30 | IOB14B | 5 | | TMDS_D0_N | 输出 | LVCMOS33D（#16 N） | 同上 |
| 31 | IOB18A | 5 | | TMDS_CLK_P | 输出 | LVCMOS33D（#17 P） | 同上 |
| 32 | IOB18B | 5 | | TMDS_CLK_N | 输出 | LVCMOS33D（#17 N） | 同上 |
| 33 | IOB24A | 5 | 状态灯 | LED0 | 输出 | LVCMOS33 | LED+330Ω→GND，高有效（Rev C：B5 VCCO 升 3.3V，电平随升） |
| 34 | IOB24B | 5 | | LED1 | 输出 | LVCMOS33 | 同上 |
| 35 | IOB30A/GCLKT_4 | 4 | HDMI DDC 时钟 | DDC_SCL | 输出 | LVCMOS33 | **Rev C 新增**；经 2N7002 电平转换到 5V 域，FPGA 侧 2.2K 上拉 3.3V；开漏 OD 用法 |
| 36 | IOB30B/GCLKC_4 | 4 | HDMI DDC 数据 | DDC_SDA | 双向 | LVCMOS33 | **Rev C 新增**；同上（对 #11 B 端单端用，OD） |
| 41 | IOB43A | 4 | HDMI 热插拔检测 | HPD | 输入 | LVCMOS33 | **Rev C 新增**；经 5.1K 串 + ESD 小管；单端脚 |
| 42 | IOB42B | 4 | HDMI CEC（可选） | CEC | 双向 | LVCMOS33 | **Rev C 新增**；27K 上拉 3.3V + 100R 串 + 肖特基；残缺对单端脚（A 端未引出） |
| 51 | IOR45A/RPLL2_T_in | 3 | RGMII 发送时钟 | RGMII_TXC | 输出 | LVCMOS33 | |
| 52 | IOR39A/SCLK | 3 | 调试串口 | UART_RXD | 输入 | LVCMOS33 | SCLK 为 SSPI 专用，MSPI x1 不用 → 启动后 GPIO；接 J3(3.3V) |
| 53 | IOR38B/DOUT | 3 | RGMII 发送数据 | RGMII_TXD0 | 输出 | LVCMOS33 | 配置复用脚，启动后自动转用户 IO（MSPI x1 不占用） |
| 54 | IOR38A/DIN | 3 | | RGMII_TXD1 | 输出 | LVCMOS33 | 同上 |
| 55 | IOR36B/SSPI_CS_N/D0 | 3 | | RGMII_TXD2 | 输出 | LVCMOS33 | 同上 |
| 56 | IOR36A/SO/D1 | 3 | | RGMII_TXD3 | 输出 | LVCMOS33 | 同上 |
| 57 | IOR35A/FASTRD_N/D3 | 3 | | RGMII_TX_CTL | 输出 | LVCMOS33 | 上电采样 FASTRD_N：PHY 输入高阻 → 内部弱上拉为高 → 普通读 ≤30MHz ✓（残缺对，B 端未引出，只能单端） |
| 63 | IOR29A/GCLKT_3 | 3 | 调试串口 | UART_TXD | 输出 | LVCMOS33 | 残缺对单端脚，用于 UART 正合适；接 J3(3.3V) |
| 69 | IOT50A | 1 | JTAG 开关选择 | JTAG_S0 | 输出 | LVCMOS25 | 半对单端脚；**各 4.7K 下拉 → 上电 S=000 默认选 U1**（克服配置期内部弱上拉）；驱动 74CBT3251 选通（VIH≥2.0V，2.5V 摆幅满足，余量≥0.4V） |
| 70 | IOT44B | 1 | BBOX 回传接收 | BBOX_RX_N | 输入 | LVDS（对 #6 N） | **片内 100Ω 使能**（Bank1 支持） |
| 71 | IOT44A | 1 | | BBOX_RX_P | 输入 | LVDS（#6 P） | |
| 72 | IOT40B | 1 | 链路口发送时钟 | ACT_CLK_TX_N | 输出 | LVDS25（#5 N） | 到 U2 ACT_CLK_RX；1Gbps 对 |
| 73 | IOT40A | 1 | | ACT_CLK_TX_P | 输出 | LVDS25（#5 P） | |
| 74 | IOT34B | 1 | 链路口发送数据 | ACT_D_TX_N | 输出 | LVDS25（#4 N） | 到 U2 ACT_D_RX；跨片激活 ≤18KB/帧 |
| 75 | IOT34A | 1 | | ACT_D_TX_P | 输出 | LVDS25（#4 P） | |
| 76 | IOT30B/GCLKC_1 | 1 | JTAG 开关选择 | JTAG_S1 | 输出 | LVCMOS25 | 4.7K 下拉（同 S0） |
| 77 | IOT30A/GCLKT_1 | 1 | | JTAG_S2 | 输出 | LVCMOS25 | 4.7K 下拉（同 S0） |
| 79 | IOT27B/GCLKC_0 | 0 | TF 卡检测 | SD_CD | 输入 | LVCMOS33 | 低有效，外 10K 上拉 |
| 80 | IOT27A/GCLKT_0 | 0 | 主时钟 | CLK50M | 输入 | LVCMOS33 | 50MHz 有源晶振（见 0.1） |
| 81 | IOT17B | 0 | TF 卡数据 | SD_D3 | 双向 | LVCMOS33 | D[3:0] 各 10K 上拉（SD 规范） |
| 82 | IOT17A | 0 | | SD_D2 | 双向 | LVCMOS33 | |
| 83 | IOT6B | 0 | TF 卡命令 | SD_CMD | 双向 | LVCMOS33 | 外 10K 上拉（SD 规范） |
| 84 | IOT6A | 0 | TF 卡时钟 | SD_CLK | 输出 | LVCMOS33 | 50MHz 软实现 ≈20MB/s |
| 85 | IOT4B | 0 | TF 卡数据 | SD_D1 | 双向 | LVCMOS33 | |
| 86 | IOT4A | 0 | | SD_D0 | 双向 | LVCMOS33 | |

### 1.2 保留脚（6 个，Rev C：41/42 转 HDMI 用）

| 焊盘 | Bank | 说明 |
|---|---|---|
| 37/38, 39/40 | 4 | **LVDS 对 #12/#13 完整保留**（VCCIO4=2.5V，可作扩展输出） |
| 48, 49 | 3 | LVDS 对 #10 保留（Bank3 锁定 3.3V，仅输入向；扩展时需外 100Ω） |

### 1.3 统计与 RGMII 论证

- **用户 IO 已用 49/66**（功能分配 49 + 固定功能 11 = 60，保留 6）
- **LVDS 对：TX 6 对（TMDS×4 + ACT×2）+ RX 1 对（BBOX）= 7/22**
- **Bank VCCIO**：B0=3.3V（SDIO+晶振） / B1=2.5V（ACT_TX+BBOX_RX+S） / B2·B3·B6·B7=3.3V（锁定） / B4=2.5V（保留+DDC/HPD/CEC） / **B5=3.3V（TMDS+LED，Rev C 由 2.5 改）**
- **RGMII 电平与 Bank 论证**：RTL8211 的 RGMII 支持 3.3V/2.5V 两种 VDDIO。本设计选 **3.3V**，理由：①QN88 的 Bank2/3/6/7 被锁定 3.3V 且**不能作 LVDS 输出**——把 14 根 RGMII 放进这些"LVDS 输出无能"的 Bank，等于废物利用，把 4 个可 2.5V 的 Bank（0/1/4/5）全部留给 LVDS/TMDS；②3.3V 摆幅噪声余量最大，MDIO/MDC 与 PHY 管理惯例一致；③PHY VDDIO 与 MAC 同压免电平转换。Bank 分配：RX 组 → Bank6/7（**RXC 落 pin4 = LPLL1_T_in，125MHz 直接进 PLL 做 90° 调相**，是 RGMII 源同步接收的最稳做法）；TX 组 → Bank3（51~57），**避让同 Bank 的 MSPI(59~62)/MODE(87/88)/RECONFIG_N(9)**，53~57 借用配置复用脚（MSPI x1 模式下 DOUT/DIN/D0/D1/FASTRD_N 均不参与配置，启动完成后自动转用户 IO）；RX/TX 分 Bank 也降低 SSO 同时开关噪声。

---

## 2. U2 / U3 / U4 / U5 推理片（**四片共用同一张表 = 同构设计**）

> **同构声明：U2~U5 引脚分配逐脚完全相同，同一份约束文件、同一块 PCB 模块可复用 4 次**（产品化加分项：贴片/测试/备料全部归一）。

### 2.1 已用脚（11 用户 IO，每片相同）

| 焊盘 | 管脚名 | Bank | 分配功能 | 网名 | 方向 | 电平标准 | 备注 |
|---|---|---|---|---|---|---|---|
| 13 | IOL45A/LPLL2_T_in | 6 | 复位输入 | NRST_IN | 输入 | LVCMOS33 | 来自 U1 NRST_OUT 总线；总线 4.7K 下拉 |
| 25 | IOB6A | 5 | 链路口发送数据 | ACT_D_TX_P | 输出 | LVDS25（#14 P） | 到下一片 ACT_D_RX |
| 26 | IOB6B | 5 | | ACT_D_TX_N | 输出 | LVDS25（#14 N） | |
| 27 | IOB8A | 5 | 链路口发送时钟 | ACT_CLK_TX_P | 输出 | LVDS25（#15 P） | |
| 28 | IOB8B | 5 | | ACT_CLK_TX_N | 输出 | LVDS25（#15 N） | |
| 76 | IOT30B/GCLKC_1 | 1 | 链路口接收时钟 | ACT_CLK_RX_N | 输入 | LVDS（#3 N） | **片内 100Ω 使能**；GCLKC_1 全局钟资源 |
| 77 | IOT30A/GCLKT_1 | 1 | | ACT_CLK_RX_P | 输入 | LVDS（#3 P） | **GCLKT_1 直连全局钟**，转发时钟拓扑最稳 |
| 79 | IOT27B/GCLKC_0 | 0 | 状态灯 | LED0 | 输出 | LVCMOS33 | LED+330Ω→GND，高有效 |
| 80 | IOT27A/GCLKT_0 | 0 | 主时钟 | CLK50M | 输入 | LVCMOS33 | 50MHz 有源晶振 |
| 85 | IOT4B | 0 | 链路口接收数据 | ACT_D_RX_N | 输入 | LVDS（#1 N） | **片内 100Ω 使能**（Bank0 支持） |
| 86 | IOT4A | 0 | | ACT_D_RX_P | 输入 | LVDS（#1 P） | |

固定功能脚（11）与电源脚（22）同 §0.1/§0.2。

### 2.2 保留脚（44 个，每片相同）

| 区域 | 焊盘 | 数量 |
|---|---|---|
| Bank0 | 81, 82, 83, 84（含 LVDS 对 #2） | 4 |
| Bank1 | 69, 70, 71, 72, 73, 74, 75（含 LVDS 对 #4/#5/#6，2.5V 输出向） | 7 |
| Bank3 | 48, 49, 51, 52, 53, 54, 55, 56, 57, 63（含 LVDS 对 #9/#10，3.3V 输入向） | 10 |
| Bank4 | 35~42（含 LVDS 对 #11/#12/#13） | 8 |
| Bank5 | 29, 30, 31, 32, 33, 34（含 LVDS 对 #16/#17/#18，2.5V 输出向） | 6 |
| Bank6 | 10, 11, 15, 16, 17, 18, 19, 20（含 LVDS 对 #19/#20/#21/#22） | 8 |
| Bank7 | 4 | 1 |

### 2.3 统计（每片）

- **用户 IO 已用 11/66**（+固定 11 = 22，保留 44——为双目/多相机/级联留足扩展）
- **LVDS 对：RX 2 + TX 2 = 4/22**
- **Bank VCCIO**：B0=3.3V / B1=2.5V / B2·B3·B6·B7=3.3V（锁定） / B4=2.5V / **B5=2.5V（ACT_TX 输出刚需，Rev C 不随 U1 改）** —— 2.5V 轨（B1/B4/B5）六片统一，仅 U1 的 B5 在 Rev C 移去 3.3V 轨

---

## 3. U6 推理/尾片

> 与 U2~U5 **引脚兼容**：除 BBOX_TX 取代 ACT_TX（同 Bank5 焊盘 25/26）并多启用 2 根 UART 外逐脚相同 → **PCB 可与 U2~U5 共用同一模块**（27/28 留空、52/63 接测试点/调试座），仅固件不同。

### 3.1 已用脚（11 用户 IO）

| 焊盘 | 管脚名 | Bank | 分配功能 | 网名 | 方向 | 电平标准 | 备注 |
|---|---|---|---|---|---|---|---|
| 13 | IOL45A/LPLL2_T_in | 6 | 复位输入 | NRST_IN | 输入 | LVCMOS33 | 同 U2~U5 |
| 25 | IOB6A | 5 | BBOX 回传发送 | BBOX_TX_P | 输出 | LVDS25（#14 P） | 回 U1 BBOX_RX；坐标回传 1Gbps |
| 26 | IOB6B | 5 | | BBOX_TX_N | 输出 | LVDS25（#14 N） | |
| 52 | IOR39A/SCLK | 3 | 调试串口（预留） | UART_RXD | 输入 | LVCMOS33 | MSPI x1 不用 SCLK；可留空 |
| 63 | IOR29A/GCLKT_3 | 3 | 调试串口 | UART_TXD | 输出 | LVCMOS33 | 接 J3(3.3V)；残缺对单端脚 |
| 76 | IOT30B/GCLKC_1 | 1 | 链路口接收时钟 | ACT_CLK_RX_N | 输入 | LVDS（#3 N） | 片内 100Ω 使能 |
| 77 | IOT30A/GCLKT_1 | 1 | | ACT_CLK_RX_P | 输入 | LVDS（#3 P） | GCLKT_1 直连全局钟 |
| 79 | IOT27B/GCLKC_0 | 0 | 状态灯 | LED0 | 输出 | LVCMOS33 | |
| 80 | IOT27A/GCLKT_0 | 0 | 主时钟 | CLK50M | 输入 | LVCMOS33 | |
| 85 | IOT4B | 0 | 链路口接收数据 | ACT_D_RX_N | 输入 | LVDS（#1 N） | 片内 100Ω 使能 |
| 86 | IOT4A | 0 | | ACT_D_RX_P | 输入 | LVDS（#1 P） | |

固定功能脚（11）与电源脚（22）同 §0.1/§0.2。

### 3.2 保留脚（44 个）

同 U2~U5，唯二差异：Bank5 多保留 27, 28（LVDS 对 #15）；Bank3 少保留 52, 63（已用于 UART）。

### 3.3 统计

- **用户 IO 已用 11/66**（+固定 11 = 22，保留 44）
- **LVDS 对：RX 2（ACT）+ TX 1（BBOX）= 3/22**
- **Bank VCCIO**：与 U1~U5 完全一致

---

## 4. 系统级布线注记

### 4.1 nRST 分发（决策：单根总线，非 5 根独立线）

U1 的 NRST_OUT（pin10，推挽输出）→ 星型到 U2~U6 的 NRST_IN（各 pin13）：
- 复位为低速电平信号，1 驱 5（每片 CMOS 输入 ≤10pF）毫无压力，省 4 根 IO；
- 总线 **4.7K 下拉**：上电/配置期间 U1 输出为高阻弱上拉，外部下拉确保 U2~U6 确定处于复位态，直到 U1 完成 TF 模型分发后主动拉高、全线开跑；
- 源端串 22Ω 阻尼；星型走线、各支路等长非必需（电平信号）。

### 4.2 LVDS 链路

- ACT 菊花链（U1→U2→…→U6）与 BBOX 回传（U6→U1）：100Ω 差分阻抗、对内等长 ≤0.5mm、对间 ≤5mm、跨片连接器处 P/N 丝印双标注防反接；
- RX 全部使用 Bank0/1 片内 100Ω（六片均在约束中使能），外部不贴端接电阻；
- 链路速率 1Gbps/对，LVDS25 输出摆幅满足；跨片激活 ≤18KB/帧。

### 4.3 JTAG 星型 + 开关

- TCK/TMS 六片星型广播（等长 ≤10mm，TCK 源端 22Ω + 各片 4.7K 下拉）；
- TDI/TDO 经 U9a/b(74CBT3251)：U1 的 JTAG_S[2:0]（Bank1, 2.5V 摆幅）驱动选择线，开关 VIH≥2.0V 满足（余量 ≥0.4V）；**S[2:0] 各 4.7K 下拉 → 空白上电默认 000 选 U1**；
- JTAG 过开关降频 1~10MHz 使用。

### 4.4 TF 卡（U1）

SDIO 4bit 全部落 Bank0（3.3V）：CMD/D[3:0] 各 10K 上拉（SD 规范），CD 10K 上拉；CLK 源端串 22~33Ω；卡座 J5 就近 U1 放置。

### 4.6 HDMI 前端（U1，Rev C 全新按厂商参考设计）

四对 TMDS（pin25~32）**AC 耦合**出 J2，链路：FPGA → **100nF(0402)×8** → **499Ω(1%,0402)×8 下拉 GND**（与显示器端 50Ω 上拉分压，共模 ≈3.0V TMDS 点）→ **RCLAMP0524P ESD 阵列 ×2** → HDMI 座。

辅助三路（均落 Bank4）：
- **DDC_SCL(35)/DDC_SDA(36)**：经 **2N7002×2** 双向电平转换到 5V 域；FPGA 侧 **2.2K 上拉 3.3V**、座侧 **2.2K 上拉 +5V**；I2C 开漏；
- **HPD(41)**：显示器热插拔检测输入，经 **5.1K 串 + ESD 小管**；
- **CEC(42)（可选）**：**27K 上拉 3.3V + 100R 串 + 肖特基**；
- **座 +5V(pin18)**：经肖特基二极管馈电 + **100nF/16V**。

依据：`原理图/Tang_Nano_20K_3923_Schematics.pdf`（同款 GW2AR-LV18-QN88C8 官方量产板，DVI 前端逐页核图）。走线阻抗/等长仍按 §5.2/§5.5。

### 4.5 FASTRD_N（仅 U1 需注意）

U1 pin57 复用为 RGMII_TX_CTL：上电 READY 采样时 PHY 侧输入为高阻，内部弱上拉使 FASTRD_N=高 → 普通读模式（≤30MHz）✓；U2~U6 的 pin57 直接悬空（同为高 → 普通读）✓。

---

## 5. PCB 叠层与阻抗要求

### 5.1 叠层定案：JLC04161H-3313（嘉立创 4 层）

```
Top    信号 1oz(35µm)
       3313 PP 0.0994mm      ← 外层到参考地仅 ~0.1mm
L2     GND（完整地平面）
       1.265mm 芯板
L3     PWR（1.0V/2.5V/3.3V 分割）
       3313 PP 0.0994mm
Bottom 信号 1oz(35µm)
成品板厚 1.56mm ±10%
```

100Ω 差分几何（Si9000 同叠层算例）：线宽 5.16mil / 间距 4.16mil（≈ **0.13mm / 0.10mm**）。

### 5.2 阻抗要求

| 网络类别 | 阻抗 | 容差 | 备注 |
|---|---|---|---|
| LVDS（ACT 链 6 对、BBOX 回传 1 对） | **100Ω 差分** | ±10% | 参考 L2 GND，禁止跨平面分割 |
| TMDS（U1→J2，4 对，Rev C 改 AC 耦合） | **100Ω 差分** | ±10% | 同上；前端 100nF+499Ω+RCLAMP0524P，见 §4.6 |
| RGMII（U1，14 根） | **50Ω 单端** | ±10% | 组内等长 ±1mm |
| 其余单端（SDIO/UART/JTAG/MSPI/控制） | 不控阻抗 | — | 常规走线 |

**打板备注必写**：「阻抗控制（LVDS/TMDS 100Ω 差分、RGMII 50Ω 单端，±10%）+ 附 TDR 测试条报告」。
**线宽/间距必须用嘉立创阻抗神器按 JLC04161H-3313 叠层实填，禁止手算外推。**

### 5.3 容差论证（为何 ±10% 即可）

阻抗 ±10% → 反射系数 Γ≈5%（Γ=|ΔZ|/(2Z)），对 1Gbps LVDS / 742Mbps TMDS / 125MHz DDR RGMII 均不构成薄弱环节。链路中**最大失配源其实是片内端接电阻自身的 ±20~30% 容差**，远大于走线 ±10% 的贡献 —— 故走线按标准 ±10% 下单即可，无需加严到 ±8%/±5%（白付加急费）。

### 5.4 DNP 100Ω 规则（端接双保险）

- 每片每对 LVDS RX **预留 0402 100Ω(1%) 焊盘位**，紧贴接收引脚 P/N 之间放置；
- **默认不贴（DNP）**：使用片内 100Ω 匹配（`Diff_RESISTOR=ON`，见 .cst）；
- **若贴片**：必须重新生成**关闭片内匹配**的位流 —— 片内/片外二选一，禁止同时生效（并联变 50Ω 反而失配）；
- 共 **11 处**：U1×1（BBOX_RX）、U2~U5 各×2（ACT_D_RX+ACT_CLK_RX）、U6×2（同左）。

### 5.5 参考平面与等长规则（重申）

- 所有 100Ω 差分对以 L2 GND 为参考，**下方禁止跨分割**；换层必须伴随地过孔（每对 ≤2 个换层点）；
- 等长：差分**对内 ≤0.5mm**；LVDS **对间 ≤2mm**；RGMII **组内 ±1mm**（RX 组 6 根、TX 组 6 根分别等长，TXC/RXC 与数据同组）；
- 50MHz 晶振走线 <10mm，远离 LVDS/TMDS 对 ≥3W。

---

## Rev 变更记录

- **Rev C（2026-07-31）**：HDMI 前端按 `原理图/Tang_Nano_20K_3923_Schematics.pdf`（同款 GW2AR-LV18-QN88C8 官方量产板）订正——①U1 Bank5 VCCO 2.5V→3.3V，TMDS 由 LVDS25 真差分**改 LVCMOS33D 伪差分**（DS226 §2.4.1，约束写法待 Gowin 工具实测验证）；②TMDS 由"DC 耦合直连"**改 AC 耦合**（100nF×8 + 499Ω×8 下拉 + RCLAMP0524P×2），Rev B"源端无端接"结论作废；③U1 新增 DDC_SCL/DDC_SDA/HPD/CEC 四脚（Bank4），用户 IO 45→49；④LED0/1 电平随 B5 升 LVCMOS33。LVDS 链路、引脚分配、叠层阻抗、电源四轨、存储体系等其余定案**全部不变**。
- **Rev B（2026-07-31）**：六片定名 U1~U6；TF 卡挂 U1、JTAG 星型+74CBT3251 开关、NOR 升 W25Q128；新增 §5 叠层/阻抗。

---

*2026-07-31 编制 · Rev C · 对应原理图 Rev C 与 GW2AR_QN88_PINOUT.md · 换封装（如 EQ144）时本表作废重查*
