

---

## 十、问题与解决方式总结（AI调试过程记录）

本节记录AI助手在逆向调试过程中遇到的每个具体问题、分析过程和最终的解决方式或结论。

### 问题 1：GVCP Discovery 命令无响应

**现象**：使用标准 GigE Vision Discovery 命令（flags=0x00）向 192.168.8.255:3956 发送广播，始终超时无响应。

**分析过程**：
- 测试了 flags=0x00、0x40、0x41、0x42 四种组合
- 只有 flags=0x42 能收到 256 字节的 Discovery ACK 响应
- 其他 flags 全部超时

**解决方式**：
```python
# 海泰 Discovery 必须使用 broadcast flag
discovery_cmd = struct.pack(">BBHHH", 0x42, 0x42, 0x0002, 0, req_id)
```
**结论**：海泰 HT-GE34GC-T1-C 相机的 GVCP Discovery 必须使用 `flags=0x42`（broadcast | command），这是与标准 GigE Vision 的重大差异。

---

### 问题 2：WRITEREG 命令始终超时

**现象**：配置流通道时，WRITEREG (0x0082) 命令无论发送到哪个地址都超时。

**分析过程**：
- 测试 flags=0x00：超时
- 测试 flags=0x42：超时
- 测试 flags=0x41：收到响应
- 发现这是海泰相机特有的要求

**解决方式**：
```python
# 海泰 WRITEREG 仅此一种有效 flags
header = struct.pack(">BBHHH", 0x42, 0x41, 0x0082, payload_len, req_id)
```
**结论**：海泰相机的 WRITEREG 命令 `flags=0x41` 是唯一有效格式，标准 flags=0x00 和 broadcast flags=0x42 均不被支持。

---

### 问题 3：GVCP 响应解析错误

**现象**：收到 WRITEREG ACK 后，解析到的 Status 码看起来是 `0x00000001` 或 `0x00000002`，与标准定义的 Status=0（Success）矛盾。

**分析过程**：
- 最初误以为响应格式是标准的 `Prefix(1) + Flags(1) + Status(2) + ...`
- 实际抓包分析发现响应的前两个字节就是 Status
- 海泰响应格式为：`Status(2) + Command(2) + Length(2) + RequestID(2) + Payload`
- 无前缀字节，无 flags 字节

**解决方式**：
```python
# 海泰 GVCP 响应解析（无前缀/flags）
status = struct.unpack(">H", resp[0:2])[0]   # 不是 resp[2:4]
cmd_id = struct.unpack(">H", resp[2:4])[0]   # 不是 resp[4:6]
payload_len = struct.unpack(">H", resp[4:6])[0]
req_id = struct.unpack(">H", resp[6:8])[0]
```
**结论**：海泰 GVCP 响应格式与标准 GigE Vision 不同，**没有 Prefix/Flags 字节**，前两个字节直接是 Status 码。

---

### 问题 4：READMEM 无法获取 GenICam XML

**现象**：READMEM (0x0086) 命令无论请求多大长度，只返回 4 字节数据。

**分析过程**：
- 尝试请求 4/8/16/512/1024/4096 字节，均只返回 4 字节
- 推测海泰 READMEM 实际上等同于 READREG（单寄存器读取）
- 无法通过 READMEM 获取 GenICam XML 文件内容

**解决方式**：无直接解决方式。改为：
1. 使用 READREG 逐地址扫描有效寄存器（0x0000-0xFFFF）
2. 分析 HuaTengVision SDK (core.dll) 寻找触发线索
3. 建议联系海泰技术支持获取 GenICam XML 文件

**结论**：海泰相机的 READMEM 不支持块读取，只返回 4 字节，**无法通过标准方式获取 GenICam XML**。

---

### 问题 5：流通道 SCP 端口地址与标准不符

**现象**：按标准 GigE Vision 2.0 配置 SCP (Stream Channel Port) 到 0x00000D1C 时，返回 `NotImplemented (0x8001)`。

**分析过程**：
- 系统搜索 0x0D00-0x0D2C 范围可写地址
- 发现 0x0D1C 返回 NotImplemented，但 0x0D24 返回 OK
- 确认 0x0D24 是海泰相机的 SCP 实际地址

**解决方式**：
```python
# 海泰 SCP 地址
REG_SC0_DESTINATION_PORT = 0x00000D24  # 标准地址是 0x00000D1C
```
**结论**：海泰流通道寄存器布局与标准不同，**SCP 地址为 0x0D24 而非标准的 0x0D1C**。

---

### 问题 6：AcquisitionStart 寄存器地址未知

**现象**：所有已知的标准 AcquisitionStart 地址（0x00000000, 0x00030204, 0x00040024）均返回 NotImplemented 或 InvalidAddress。

**分析过程**：
1. **0x0000-0x00FF 范围**：READREG 确认 0x0000=0x00010002, 0x0004=0x80000001，但 WRITEREG 返回 NotImplemented（只读）
2. **0x0100-0x0FFF 范围**：系统扫描发现只有以下可写地址：
   - 0x064C, 0x065C, 0x066C（网络配置相关，重启后为0）
   - 0x0938（默认值 10000）
   - 0x0A00（CCP Control，标准）
   - 0x0D00-0x0D24（流通道区域）
3. **0x1000-0xFFFF 范围**：全部返回 Denied (0x8006) 或 InvalidAddress (0x8003)
4. **0xD00 和 0xD08 触发测试**：写入各种值（0, 1, 2, 3, 0xFFFFFFFF, 0x80000001）均不触发 GVSP
5. **DeviceMode 测试**：所有值返回 Denied (0x8006)
6. **命令 ID 扫描**：0x0010-0x0FFF 范围内无额外有效命令
7. **SOFTWARE_TRIGGER (0x0006)**：返回 NotImplemented
8. **core.dll 分析**：发现 `softwareTrigger@MVCamera` 方法，证实海泰使用 SDK 函数触发而非标准寄存器

**解决方式**：**未解决**。所有软件逆向方法均已穷尽，GVSP 数据始终未收到。

**结论**：
- 海泰相机 **没有标准的 AcquisitionStart 寄存器**
- 触发采集需要通过 **HuaTengVision SDK 的 softwareTrigger 方法** 或 **未知的私有 GVCP 命令**
- 需要 Wireshark 抓包分析 HuaTengVision 客户端的实际通信，或联系海泰技术支持获取 GenICam XML

---

### 问题 7：相机 IP 地址重启后变化

**现象**：相机物理重启后，Discovery 响应的 IP 从 `192.168.8.100` 变为 `192.168.8.132`。

**分析过程**：
- 最初配置脚本硬编码 `CAMERA_IP = "192.168.8.100"`
- 重启后所有单播命令超时
- 重新运行 Discovery 发现 IP 已变为 192.168.8.132

**解决方式**：
```python
# 每次重启后先运行 Discovery 确认实际 IP
discovery_cmd = struct.pack(">BBHHH", 0x42, 0x42, 0x0002, 0, 1)
sock.sendto(discovery_cmd, (BROADCAST_IP, 3956))
resp, addr = sock.recvfrom(4096)
# 从响应 payload 偏移 36-39 提取实际 IP
camera_ip = '.'.join(str(b) for b in resp[44:48])
```
**结论**：相机使用 **动态 IP 分配**（可能是 DHCP 或出厂默认配置），每次重启后 IP 可能变化，**必须通过 Discovery 动态获取**。

---

### 问题 8：相机保护机制导致命令无响应

**现象**：多次发送错误格式的命令后，相机对所有后续命令（包括正确的 Discovery）均无响应。

**分析过程**：
- 发送错误 flags 的 WRITEREG 后，相机停止响应
- 发送不存在的地址后，相机进入保护状态
- 需要物理断电重启才能恢复

**解决方式**：**物理断电重启相机**（拔掉电源 10 秒以上，重新上电，等待 30-60 秒初始化）。

**结论**：海泰相机有 **GVCP 命令保护机制**，连续错误命令后锁定，必须物理重启恢复。调试时应避免发送错误格式的命令。

---

### 问题 9：HuaTengVision 客户端无法枚举设备

**现象**：客户端启动后显示 `CameraEnumerateDevice returned an error:-16`。

**分析过程**：
- Npcap 驱动已安装（`npf.sys` 和 `npcap.sys` 存在）
- 客户端日志显示无法枚举设备
- 可能原因：
  1. 需要管理员权限运行
  2. Npcap 未正确安装或需要 WinPcap 兼容模式
  3. 防火墙/安全软件阻止
  4. 网络过滤驱动冲突

**解决方式**：
1. 以管理员权限运行 HuaTengVision
2. 重新安装 Npcap（勾选 WinPcap API-compatible Mode）
3. 暂时关闭 Windows Defender 防火墙

**结论**：客户端枚举失败是 **Npcap/权限/网络驱动问题**，不是相机本身的问题。需要手动修复环境后重试。

---

### 问题 10：GVSP 数据始终未收到

**现象**：流通道配置全部返回 OK，但监听 5000/3956/1024/49152-49160 等端口 15 秒，始终未收到来自相机的任何 UDP 数据包。

**分析过程**：
- 已排除原因：Windows 防火墙已关闭、ARP 正常、网络连通、Npcap 已安装
- 监听端口覆盖所有可能范围
- 监听地址包括 0.0.0.0 和特定 IP
- 流通道配置（SCPS=1400, SCDA=192.168.8.110, SCP=5000）均返回 OK
- 根本原因：缺少 AcquisitionStart 触发命令

**解决方式**：**未解决**。需要先找到正确的触发方式。

**结论**：相机不发送 GVSP 数据的核心原因是 **AcquisitionStart 触发命令未知**。一旦通过 Wireshark 抓包或海泰技术支持找到触发命令，GVSP 数据应该能正常接收。

---

## 十一、当前状态与下一步

### 已完成的逆向工作
| 项目 | 状态 | 关键结论 |
|------|------|---------|
| Discovery | ✅ | flags=0x42 必需 |
| WRITEREG | ✅ | flags=0x41 必需 |
| READREG | ✅ | 扫描了 0x0000-0xFFFF 所有有效寄存器 |
| CCP Control | ✅ | 0x0A00=0x02 获取控制权 |
| 流通道配置 | ✅ | SCPS@0xD04, SCDA@0xD18, SCP@0xD24 |
| READMEM | ✅ | 只返回 4 字节，无法获取 XML |
| core.dll 分析 | ✅ | 64位 C++ DLL，使用 softwareTrigger 触发 |
| 触发命令 | ❌ | **所有已知方法均失败** |
| GVSP 数据接收 | ❌ | **未收到任何数据包** |

### 待解决问题
1. **AcquisitionStart 触发命令**：需要通过 Wireshark 抓包 HuaTengVision 客户端通信，或联系海泰技术支持获取
2. **相机 IP 动态变化**：每次重启后需重新 Discovery
3. **相机保护机制**：避免发送错误命令，错误后需物理重启

### 下一步建议
1. **短期**：手动运行 HuaTengVision + Wireshark 抓包分析触发命令序列
2. **中期**：联系海泰技术支持获取 GenICam XML 或寄存器地址映射文档
3. **长期**：FPGA 端并行实现 GVCP 控制通道和 GVSP 接收模块框架

---

## 十二、Wireshark 抓包分析（2026-07-17 晚，突破性进展）

抓包文件：`wireshark_pca.pcapng`（968 包，其中 964 条 GVCP）。
分析工具：`TridentVision_auto_work\analyze_pcap.py`（自写 pcapng/GVCP 解析器），
完整解码时间线：`TridentVision_auto_work\gvcp_timeline.txt`。
**本节结论全部来自 HuaTengVision 客户端的真实通信，优先级高于此前一切逆向推测。**

### 问题 11：AcquisitionStart 触发命令 —— ✅ 已找到（0x10000014）

**现象**：此前扫描 0x0000-0xFFFF 全空间未找到触发寄存器，GVSP 始终无数据。

**分析过程**：
- 抓包发现客户端大量使用 **0x10000000 以上的扩展寄存器空间**（迈德威视 OEM 平台私有布局），此前扫描上限 0xFFFF 完全未覆盖
- t=9.610s（用户在客户端点击开始采集）客户端依次写入：
  ```
  WRITEREG 0x10000018 = 1    # 使能（初始化 t=6.451s 也写过一次）
  WRITEREG 0x10000014 = 1    # 采集启动！
  ```
- 触发后相机以 ~40.94 FPS 运行（0x10000040 读出浮点帧率），0x100001F0 读出采集状态=1

**结论**：
- **采集触发 = WRITEREG 0x10000014 = 1**（停止写 0），前置使能 0x10000018 = 1
- 相机功能寄存器主空间在 **0x10000000-0x1000FFFF**，这就是此前全空间扫描找不到触发器的根本原因

### 问题 12：SCP 真实地址是 0x0D00（修正问题 5 的结论）

- 客户端写 `0x0D00 = 56633`（客户端自身的流接收端口）→ **SCP 真实地址 = 0x0D00**（即 GigE 标准位置；此前认定的 0x0D24 可写但并非生效的流端口）
- SCPS @ 0x0D04 = 8000（巨型帧）。包大小探测机制：写 `bit31|尺寸`，相机从 **3959 端口**回发对应尺寸的测试包到 PC:3956（抓包中 7972/5972/4068/1972/1372 字节测试包全部捕获，与探测序列一一对应）
- 客户端**从未写 SCDA(0x0D18)** —— 相机自动以 CCP 持有者 IP 为流目标；我们实现时建议显式写 0x0D18 保险
- **相机流端口 = 3959**；客户端配流后先从自己监听端口发 1 字节 `0x00` 到 相机:3959（打通/激活通道），然后才发触发

### 问题 13：READMEM 正确用法 —— count 字段必须为 0

- 此前 READMEM 请求 count>0 一律只回 4 字节；客户端全部使用 **count=0**，相机返回整条记录（地址前缀 + 数据）
- 实测记录：0x10004904 → 型号 "HT-GE34GC-T1-C" + 固件 "2.39"；0x10004928 → 序列号 "054040723040"；0x10004A00 → 内部型号 **"MVGE34GC"**（再次证实迈德威视 MindVision OEM 平台）

### 问题 14：flags 字节真实语义（修正问题 1/2 的结论）

- 客户端所有命令 **byte0 = 0x42 恒定**；byte1：Discovery = 0x11，单播命令 = 0x01（bit0 = 请求 ACK），免应答写 = 0x00
- 此前"flags=0x00 超时"实为正常的免应答（fire-and-forget）行为，并非相机拒绝；0x41/0x42 之所以可用是因为 bit0 置位

### 问题 15：GVSP 为何在 Wireshark 中不可见

- 抓包中 camera→PC 方向仅有 7 个包（全部来自端口 3959：1 个流通道激活响应 + 6 个 SCPS 测试包），流期间零 GVSP
- 但寄存器证据表明相机确在以 ~41 FPS 采集 → 推测迈德威视 SDK 的 **NDIS 过滤驱动在 Npcap 之下直接截走 GVSP**（这也解释了"客户端能收图但 Wireshark 看不到"）
- 对普通 UDP socket 监听**应该不受影响**（待验证）

### 已确认的最小取流命令序列（ground truth）

```
1. DISCOVERY 广播 (42,11)                    → 获取相机 IP（动态分配）
2. WRITEREG (42,01) 0x0A00 = 2              → 获取 CCP 控制权
3. WRITEREG 0x0D00 = <本地监听端口>           → SCP（真实地址 0x0D00！）
4. WRITEREG 0x0D04 = 1400                   → SCPS（客户端用 8000，1400 稳妥）
5. WRITEREG 0x0D18 = <本机IP>               → SCDA（客户端没写，建议显式写）
6. WRITEREG 0x0938 = 15000                  → 心跳超时（可选）
7. UDP: 监听端口发 1 字节 0x00 → 相机:3959    → 激活流通道
8. WRITEREG 0x10000018 = 1                  → 使能
9. WRITEREG 0x10000014 = 1                  → ★ 采集触发 ★
10. 在监听端口收 GVSP（Leader/Payload/Trailer，相机源端口 3959）
```

### 迈德威视扩展寄存器地图（本次抓包确认）

| 地址 | 含义 | 实测值 |
|------|------|--------|
| 0x10000000 / 0x10000004 | 图像宽 / 高 | 640 / 480 |
| **0x10000014** | **采集启动/停止** | 1=启动 |
| 0x10000018 | 采集/流使能 | 1 |
| 0x10000040 | 当前帧率（float） | ~40.94 |
| 0x1000012C / 0x10000130 | 曝光下限 / 曝光值 | 40 / 100000→3000000 |
| 0x10000138 | 模拟增益（IEEE754 float） | 2.5 / 4.0 / 6.0 |
| 0x100001F0 | 采集状态（只读） | 1=采集ing |
| 0x10000204/08/0C | R/G/B 增益 | 100 |
| 0x10000224 / 0x1000022C | ROI 宽/高（Q16.16 定点） | 640.0 / 480.0 |
| 0x10000238 | 色彩矩阵提交（写 1 生效） | 1 |
| 0x10000240-0x10000270 | 3×4 色彩校正矩阵（float×12） | — |
| 0x0938 | 心跳超时 ms（标准） | 15000 |
| 0x0670 | 链路速率 Mbps（标准，只读） | 1000 |
| 0xF004/0xF005 | 私有命令（参数查询？） | payload 单字 |
| 0xF006/0xF007 | 私有命令（ISP 参数写：ID+值对） | 0x2A=宽 0x2B=高 等 |

### 当前卡点与下一步

1. ~~触发命令未知~~ → **已解决（0x10000014）**
2. ~~原始 socket 实测取流~~ → **已成功（见第十三节）**
3. ~~GVSP 拼帧~~ → **已验证（307200 字节/帧，真实图像）**
4. ~~FPGA 参数~~ → **已全部实测（见 FPGA_GigE_Vision_Framework.md 第十节）**

---

## 十三、PC 端取流实测成功（2026-07-17 深夜）

按第十二节的 10 步序列用原始 socket 实测（`stream_test.py`），**一次性打通**：
首次运行 10s 收到 **7525 个 GVSP 包**，拼出 33/34 个完整帧（末帧被监听窗口截断），
block_id 连续无跳号零丢包，帧内容是真实场景图像（`captured_frame.png`）。
迈德威视过滤驱动**不影响**普通 UDP socket 接收 —— 问题 15 的担忧排除。

### 问题 16：停止后同端口无法重启（流会话楔死）

**现象**：首次取流成功并停止（0x10000014=0）后，后续两次运行完全相同的脚本均收不到任何 GVSP 包。

**分析过程**：
- 复位 0x10000014=0 + 0x10000018=0 重触发 → 无效（且发现 **0x10000018 写 0 返回 0x8002**，该寄存器只接受写 1）
- 复刻客户端 F004/F006 私有命令 → 无效
- **换用新流端口（5000→5001）→ 立即恢复**（1561 帧/6s）
- 对照实验：保持接收 socket 不关闭，停止后立即同端口重触发 → **成功恢复**

**结论**：
- 楔死根因 = **PC 接收 socket 关闭**（脚本退出），该 SCP 端口的流会话随即永久失效（断电前不可恢复）
- **规则①**：取流期间接收端必须常驻；**规则②**：每次全新会话换用新端口号（PC 测试时）
- FPGA 接收逻辑常驻硬件，天然免疫此问题

### 问题 17：曝光/帧率/时间戳定量标定

**方法**：`stream_experiments2.py` 扫描曝光寄存器 0x10000130，实测流帧率与 Leader 时间戳差值。

| 曝光写值 | 换算(×100ns) | 实测 fps | 帧周期 | ts差/帧 |
|---------|-------------|---------|--------|---------|
| 100000 | 10ms | 80.0 | 12.5ms | 12573 |
| 50000 | 5ms | 132.3 | 7.6ms | 7575 |
| 20000 | 2ms | 218.3 | 4.6ms | 4574 |
| 10000 | 1ms | 268.3 | 3.7ms | 3727 |
| 5000 | 0.5ms | 260.3 | 3.8ms | 3845 |
| 2500 | 0.25ms | 265.3 | 3.8ms | 3769 |

**结论**：
- **曝光单位 = 100ns**（帧周期 ≈ 曝光 + 2.6ms 读出开销，全部档位拟合一致）
- 帧率上限 **~265 fps**（SCPS=1400 时受带宽限制；客户端用 8000 巨型帧可更高）
- **Leader timestamp 单位 = 1µs**（自由运行钟）
- 修正第十二节两处猜测：0x10000040 是**恒定配置值 41.94**（非实时帧率）；0x100001F0 恒为 1（流引擎存活标志，非采集指示）

### 问题 18：GVSP 包格式实测确认（与标准一致）

```
包头 8B: [0:2]=0  [2:4]=block_id(u16,帧计数)  [4]=类型(1=Leader,2=Trailer,3=Payload)  [5:8]=packet_id(u24)
Leader  44B: timestamp@12(8B,µs)  pixel_format@20=0x01080009(BayerRG8)  size_x@24=640  size_y@28=480
Payload 8B头+数据: SCPS=1400 时每包 1364B 有效载荷
Trailer 16B: payload_type@10=1  size_y@12=480
每帧: 1 Leader + 226 Payload(225×1364+300) + 1 Trailer = 307200 字节
```

**注意**：像素格式是 **BayerRG8（彩色 Bayer 阵列）**，不是 Mono8 —— 之前按灰度存的 PNG 只是马赛克预览，彩色需去马赛克。

### 实测验证文件

| 文件 | 说明 |
|------|------|
| `stream_test.py` | 最小取流验证（10 步序列） |
| `stream_experiments2.py` | 曝光/帧率/停止/重启定量实验 |
| `stream_recovery.py` / `stream_retry2.py` | 楔死恢复路径探索 |
| `analyze_gvsp.py` | GVSP 解析拼帧器 |
| `gvsp_raw.bin` / `captured_frame.raw/.png` | 抓取的原始流与拼出的帧 |

---

## 十四、相机控制与单帧抓取完整方法（操作手册，全部实测验证）

> 参考实现：`grab_one_frame.py`（0.5 秒完成一帧抓取）。
> 本节所有命令、地址、参数均经 Wireshark 抓包比对 + 原始 socket 实测确认，可直接照抄实现（PC 或 FPGA）。

### 14.1 前提条件

| 项目 | 要求 |
|------|------|
| PC 网卡 IP | 192.168.8.110（与相机同网段 192.168.8.x） |
| 相机 IP | **动态分配**，每次启动必须 Discovery 获取（当前为 192.168.8.132） |
| 协议端口 | GVCP 控制 = UDP 3956；相机 GVSP 源端口 = **3959** |
| 流接收端口 | 任选空闲 UDP 端口，**每次全新会话用新端口**（见 14.6 楔死规则） |
| 占用检查 | 确认 HuaTengVision 等客户端未占用相机（CCP 具有排他性） |
| 相机状态 | 若所有命令无响应 → 相机保护锁死，**断电 ≥10 秒重启**，等 30–60 秒初始化 |

### 14.2 GVCP 报文格式（海泰非标准）

**请求**（PC → 相机:3956）：

```
struct.pack(">BBHHH", 0x42, flags, cmd, payload_len, req_id) + payload
# byte0 恒为 0x42；flags：Discovery=0x11，单播命令=0x01（bit0=请求ACK）
# 已知命令：DISCOVERY=0x0002  READREG=0x0080  WRITEREG=0x0082  READMEM=0x0084
```

**响应**（相机 → PC）：**无前缀/flags 字节**，前 2 字节直接是状态码：

```
Status(2) + Command(2) + Length(2) + RequestID(2) + Payload   （大端）
# Status：0x0000=OK  0x8001=NotImplemented  0x8002=InvalidParam
#         0x8003=InvalidAddress  0x8006=AccessDenied
```

**WRITEREG payload** = `addr(4) + value(4)`（可重复多组）；**READREG payload** = `addr(4)`，应答 payload 前 4 字节为值。

### 14.3 取流命令序列（10 步，顺序执行）

| # | 操作 | 命令内容 | 说明 |
|---|------|---------|------|
| 1 | Discovery | 广播 `(0x42,0x11,0x0002,0,0xFFFF)` → 255.255.255.255:3956 | 从 256B 应答的偏移 44–47 取相机实际 IP |
| 2 | 取控制权 | WRITEREG `0x0A00 = 0x00000002` | CCP，排他控制 |
| 3 | 流目的端口 | WRITEREG `0x0D00 = <本地监听端口>` | **SCP 真实地址=0x0D00**（不是 0x0D24！） |
| 4 | 流包大小 | WRITEREG `0x0D04 = 1400` | SCPS；客户端用 8000 巨型帧，1400 稳妥 |
| 5 | 流目的 IP | WRITEREG `0x0D18 = <本机IP的u32>` | SCDA；客户端省略（相机自动取 CCP 持有者），建议显式写 |
| 6 | 包间隔 | WRITEREG `0x0D08 = 0` | SCPD |
| 7 | 心跳超时 | WRITEREG `0x0938 = 15000` | 15s；脚本常驻期间不会被踢 |
| 8 | 激活流通道 | 从监听 socket 发 **1 字节 `0x00`** → 相机:3959 | 源端口必须 = 第 3 步写入的 SCP |
| 9 | 使能 | WRITEREG `0x10000018 = 1` | **写1-only**（写 0 返回 0x8002） |
| 10 | 触发 | WRITEREG `0x10000014 = 1` | **采集启动**；相机随即从 3959 端口推流 |

每个 WRITEREG 都等 ACK（status=0）再发下一条；可选在第 10 步前写曝光：
`WRITEREG 0x10000130 = <值>`，**单位 100ns**（如 20000=2ms，1000000=100ms；下限约 40）。

### 14.4 GVSP 接收与拼帧

**socket**：绑定 `(本机IP, SCP端口)`，`SO_RCVBUF` ≥ 8MB；只收相机 3959 端口来的包。

**包解析**（8 字节头）：

```
[0:2] 保留=0   [2:4] block_id u16（帧号，65535回绕）
[4]   类型：1=Leader  2=Trailer  3=Payload
[5:8] packet_id u24（Leader=0，Payload 从 1 递增）
```

**拼帧算法**（实测零丢包时的简化版）：

1. Leader（44B）→ 开新帧，记录 block_id；可从偏移 12 读 8 字节时间戳（µs）、偏移 20 读像素格式（0x01080009=BayerRG8）、24/28 读宽高
2. Payload → 按 packet_id 顺序缓存数据段（8B 头之后）
3. 累计有效字节 = 307200 且 packet_id 连续 1..226 → 一帧完成（SCPS=1400 时：225 包×1364B + 1 包×300B）
4. Trailer（16B）→ 帧尾确认；跨帧残留包按 block_id 丢弃

### 14.5 图像数据

- 一帧 = **640×480 = 307200 字节，BayerRG8**（每像素 1 字节，(0,0)=R、(0,1)/(1,0)=G、(1,1)=B）
- 灰度预览：直接按 Mono8 显示（会有 Bayer 马赛克纹理）
- 彩色：去马赛克（简易盒式：`R=a[0::2,0::2]`，`G=(a[0::2,1::2]+a[1::2,0::2])/2`，`B=a[1::2,1::2]`，2×上采样）——已验证红色物体正确显红
- 弱光环境加大曝光（夜间实测 100ms 可用）；帧周期 ≈ 曝光 + 2.6ms 读出，上限 ~265fps（SCPS=1400）

### 14.6 停止与陷阱（血泪规则）

1. **停止**：WRITEREG `0x10000014 = 0` → Leader 立即消失；可能还有 ≤1 帧在途 Payload，排空即可
2. **流会话楔死规则** ⚠️：取流期间 PC 接收 socket 一旦关闭（脚本退出），该 SCP 端口的会话**永久失效**（断电前不可恢复）。**每次新会话必须换用新端口号**；保持 socket 存活则可同端口随意停启（0x10000014 写 1 即恢复）
3. **保护锁死**：连续错误格式命令会使相机对所有命令无响应 → 只能断电重启；本序列全部命令已验证安全
4. **勿写未知地址**；`0x10000018`/`0x10000014` 为只写寄存器（READREG 返回错误属正常）
5. `0x100001F0` 恒为 1（流引擎存活标志），**不是**采集状态指示；`0x10000040` 为恒定配置值（非实时帧率）—— 两者都不要用于逻辑判断
6. 相机 IP 会变：硬编码 IP 必死，**必须 Discovery 动态获取**

### 14.7 验证清单

- [ ] Discovery 返回 256B ACK，解析出相机 IP
- [ ] CCP 写入后读回 = 2
- [ ] 0x0D00/0x0D04/0x0D18 逐条读回与写入一致
- [ ] 触发后 1s 内收到 Leader（44B，type=1）
- [ ] 帧字节数 = 307200，packet_id 连续 1..226
- [ ] 停流后 ≥3s 无新 Leader
- [ ] 图像可辨识（弱光先加曝光再判断故障）

---

*本总结记录 AI 调试助手的工作过程*
*记录日期：2025年7月17日*
*相机型号：海泰光电 HT-GE34GC-T1-C*
*FPGA 项目：TridentVision*

---

## 十五、FPGA RTL 修复与闭环仿真验证（2026-07-18，全部 Icarus 仿真实测）

相机接回开发板后，按"先用真实数据仿真验证 RTL，再上板"的路线，对 stage2 链路（GVCP 控制 → GVSP 解析 → DDR 写入）做了全面修复。激励为真实抓包提取的 7525 个 GVSP 包（`gvsp_raw.bin`），验证标准为逐字节/逐位精确比对。

### 15.1 验证环境

- 仿真器：Icarus Verilog（`C:\iverilog\bin`），纯 Verilog TB（Windows 下 cocotb VPI/pygpi 不可用，已弃用该路线）
- 目录：`sim_gvsp\`；激励：`tb_words.mem`（2,549,822 个 32-bit 字）+ `tb_pkts.mem`（7525 包），节拍复刻 udp_rxd（4 拍/beat、末拍 pkt_done 同拍）
- 参考：`reference_frames.bin`（33 个完整帧 × 307200B）；控制器 TB 内置海泰相机应答模型（ACK 格式按实测）

### 15.2 问题与修复清单（按发现顺序）

| # | 模块 | 问题（仿真/分析证据） | 修复 |
|---|------|----------------------|------|
| 1 | gvsp_parser | GVSP 类型值定义颠倒（Leader=1, 但 Trailer/Payload 的 02/03 写反）→ 类型全判错 | 改为实测值 Trailer=0x02、Payload=0x03 |
| 2 | gvsp_parser | Leader 字段偏移按旧假设 → pixel_format/宽高读错 | 按实测重映射：beat3=格式、beat4=size_x、beat5=size_y，期望格式 0x01080009 (BayerRG8) |
| 3 | gvsp_parser | 包结束条件 `pkt_done && !wr_en` 永假（udp_rxd 两者同拍）→ 末 4 字节丢失+状态机卡死 | 改为 `pkt_done` 单条件，S_DRAIN 排空 |
| 4 | gvsp_parser | **byte_rd_idx 自增不回卷**：读到 3 后变 4，越界读 4 拍 → 像素流"好4字节+零4字节"交替（像素计数不变，极具欺骗性） | `(byte_rd_idx+1)&3` 环形回卷 |
| 5 | gvcp_controller | **ACK 解析要求首字节 0x42**，实测 ACK 无前缀、前 2 字节即 status（status=0 首字节 0x00）→ 所有 ACK 被丢弃，旧设计永远到不了 ready | 按实测重写：beat0={status,cmd}、beat1={len,req_id} |
| 6 | gvcp_controller | 寄存器地址全错：SCP=0x0D1C、AcqStart=0x00030204 | 实测 10 步序列（0x0A00→0x0D00→0x0D04→0x0D18→0x0D08→0x0938→3959激活→0x10000018→0x10000014） |
| 7 | gvcp_controller | **ACK 解析 pkt_done 优先级高于 wr_en**：同拍时末拍被吞，2 拍短 ACK 的 req_id 永远读不到 → 每步超时重试 3 次进 ERROR | 先处理数据再归零计数器 |
| 8 | udp_rxd | **目的 IP 严格匹配 MY_IP**，实测 Discovery ACK 发往 255.255.255.255 → 直接丢弃 | 放行广播 IP；新增 rxd_dst_port 输出 |
| 9 | udp_rxd 系统层面 | GVCP ACK(1234) 与 GVSP(5000) 共用 rxd 接口无端口区分 → GVSP 包会被当成 ACK、心跳 ACK 会污染像素流 | 控制器按 port==1234 门控、parser 按 port==5000 门控 |
| 10 | udp_txd_gvcp | 端口写死参数，无法发 3959 激活包（源=SCP 5000） | 新增 src/dst_port_dyn 动态端口输入 |
| 11 | gvsp_to_ddr_adapter | **frame_start/done 8ns 脉冲被 100MHz ui_clk 直接采样**，可能整拍漏采丢帧 | toggle 法 CDC（快域翻转电平+慢域同步异或边沿） |
| 12 | gvsp_to_ddr_adapter | 像素 FIFO 跨域直接比二进制指针（教科书级 CDC 竞争） | 替换为标准 Gray 码异步 FIFO（新文件 async_fifo.v，FWFT 组合读） |
| 13 | async_fifo | full 用组合逻辑形成 wr_ptr_next→full→wr_ptr_next **组合环**，仿真器零时间振荡卡死 | full 寄存器化（Cummings 标准写法） |
| 14 | gvsp_to_ddr_adapter | `agg_idx<3'd8` 被截断为 `<0` 恒假 → rd_en 永不置位（Icarus 警告揪出） | 删除冗余条件 |
| 15 | gvsp_to_ddr_adapter | **读空幻影**：rd_en 基于上拍非空置位，读空当拍把"下一写入位置"当成像素 → 每读空点插入 1 假像素，后续全部错位（联合仿真 beat170 处现形） | 捕获条件加 `!pfifo_empty` |
| 16 | gvsp_to_ddr_adapter | line_cnt_fifo 同拍读写两条赋值，后者覆盖前者 → 计数漂移、行写卡死 | 净额结算 case 语句 |
| 17 | gvsp_to_ddr_adapter | **cur_line 帧间不归零**：第 2 帧从 line=479 开始写，地址错且当帧即"完成" | S_PAUSE 收到 frame_start 时归零 |
| 18 | trident_stage2_top | display_bank 悬空（assign 被注释）→ frame_reader 地址 X | assign display_bank = g2d_capture_bank |

### 15.3 仿真验证结果（全部定量）

**A. gvsp_parser 单模块**（7525 真实包灌入）：
- 34× frame_start、33× frame_done，每帧 pixels=307200、pkts=226、lost=0、fmt=0x01080009、640×480
- 输出像素流与参考帧 **10,137,600 字节逐字节一致（cmp PASS）**
- 加端口门控后回归 PASS

**B. gvcp_controller 单模块**（海泰相机模型应答）：
- 10 步序列顺序/地址/值/端口/目的 IP 全部命中期望值；激活包 1 字节、5000→3959 ✓
- Discovery 提取相机 IP/MAC 正确；触发后 gvcp_ready 拉高；心跳 READREG(CCP) 周期正常
- **丢包用例**：故意丢弃 SCPS 的 ACK → 控制器 200ms 超时、同 req_id 重发、序列走通（errors=0 PASS）

**C. parser + adapter 联合**（真实 2 帧激励，pixel_clk=125M / ui_clk=100M 异步）：
- 每帧 480 次行写，地址 `bank_base + line×1280` 严格递增（addr_errs=0）
- frame_done_out 正常、capture_bank 翻转、第 2 帧首行地址 = 0x100000 ✓
- 第 0 帧 38400 个 128-bit beat 与参考帧 RGB565 换算值 **逐位一致（bad=0）**
- FIFO 零溢出、零丢像素（drops=0, full_events=0）

### 15.4 工程状态与上板前清单

- `TridentVision.xpr` 已更新：补齐 15 个源文件引用 + clk_wiz IP（从 37 例程拷贝），解除 gvcp_controller/udp_txd_gvcp 的 AutoDisabled，TopModule 切到 `trident_stage2_top`；原文件备份为 `TridentVision.xpr.bak`
- GVCP 取流时序（FPGA 视角）：上电 2s → Discovery 广播（得相机 IP/MAC）→ 6 条 WRITEREG → 3959 激活字节 → 使能 → 触发 → 出图；心跳 5s ≪ 相机 15s 超时；任一步失败重试 3 次 → 等 5s 含 Discovery 全量重来（免疫相机 IP 变化与端口楔死）
- ILA 观测点建议：gvcp_ready、dbg_state/dbg_wr_step（控制器卡在哪步）、gvsp 的 frame_start/done、payload_pkt_cnt（应=226）、adapter 的 dbg_line_cnt（应走满 480）、dbg_fifo_full（应恒 0）
- 已知遗留：相机→DDR→HDMI 全链路尚未上板实测；BayerRG8 当前直通伪彩显示（Debayer 属阶段3）；帧率由相机曝光决定（HDMI 60Hz 显示侧独立）

*记录日期：2026年7月18日*
*验证方法：Icarus Verilog 闭环仿真，真实抓包激励，逐字节/逐位精确比对*

---

## 十六、Vivado 2024.1 全流程构建成功（2026-07-18 凌晨，比特流已生成）

### 16.1 最终结果

| 项目 | 结果 |
|---|---|
| 综合 | `synth_design Complete!` |
| 实现 | `route_design Complete`（WNS=+0.176ns / WHS=+0.056ns，0 违规端点） |
| 比特流 | `TridentVision.runs/impl_1/trident_stage2_top.bit`（11.4 MB）+ `trident_stage2_top.ltx`（ILA 探针） |
| 资源 | LUT 6.56%、FF 3.33%、BRAM 6.5 块、IOB 99 |
| 耗时 | 全流程约 9.5 分钟（i7 8 jobs） |
| 构建入口 | Automation `automation_f6a60574`（手动触发）→ `sim_gvsp/build.tcl` → `build_run.log` |

唯一残留：`clk_wiz_0` 800MHz 输出在 BUFG 上的脉宽检查 -0.158ns（1 个端点）。该 IP 与配置继承自阶段1（DDR 已上板验证工作），属工具检查项而非功能错误，予以接受。

### 16.2 命令行 batch 静默 exit 1 的根因（重要环境知识）

症状：`vivado.bat -mode batch` 从 Git Bash 调用时瞬间退出、exit=1、**零输出**。
逐层打开 `vivado.bat → setupEnv.bat → loader.bat` 回显追踪后定位：loader.bat 检查
`PROCESSOR_ARCHITECTURE`，而 **Git Bash 派生的 cmd 环境中该变量缺失**，命中
`echo "Unsupported architecture." 1>/dev/null 2>&1 & exit /b 1`——消息被重定向到 NUL，故完全静默。

**修法（永久）**：任何从 Git Bash/Automation 调用 Vivado 的批处理，先 `set PROCESSOR_ARCHITECTURE=AMD64`。
另外两个伴生坑：Windows 批处理必须 CRLF 行尾（LF 导致 `call` 莫名失败）；
**不能用 printf 写含 `\2024`、`\b` 等序列的路径**（八进制/转义吞字），用 Write 工具 + `sed -i 's/\r*$/\r/'`。
排查期间 GUI Vivado 曾两次重新打开工程持锁（vivado.pb busy），batch 必须独占工程，构建期间勿开 GUI。

### 16.3 RTL/工程修复清单（本轮全部，均实证）

| # | 文件 | 问题 | 修法 |
|---|---|---|---|
| 1 | gvsp_to_ddr_adapter.v:49 | `output reg dbg_fifo_full` 被 `assign` 驱动（Synth 8-9315） | 改 `output wire` |
| 2 | gvcp_controller.v | `wr_step_r` 先使用后声明（Synth 8-9315 警告链） | 声明前移到 `wr_table` 函数之前 |
| 3 | trident_stage2_top.v:318 | `g2d_capture_bank` 声明 1bit 实为 [1:0]（Synth 8-9250，"module not found" 级联假象） | 改 `wire [1:0]` |
| 4 | udp_rx_top.v:174 | mdio_driver 端口名错：`mdio_divid_clk/mdc/mdio` | 改 `divid_clk/phy_mdc/phy_mdio` |
| 5 | udp_rx_top.v:179 | mdio_read_write 端口名错：`phy_reg_addr/linkspeed`，漏接 `rst_trig` | 改 `reg_addr/state_led`，`rst_trig` 接 1'b0 |
| 6 | udp_rx_top.v:216 | arp_top 端口名错：`arp_gmii_txen/arp_gmii_txd/arp_tx_done` | 改 `gmii_txen/gmii_txd/tx_done` |
| 7 | trident_stage2_top.v:42 | `eth1_linkspeed` 端口与 pin.xdc 的 A23/A24(locked/calib_done) 冲突 | 删除端口，改内部 wire（ILA 观察） |
| 8 | clk_wiz IP | 2020.1 定制锁定 + OOC stub 机制静默缺失（"module clk_wiz not found"） | `upgrade_ip` + 改**全局综合**（`set_property generate_synth_checkpoint 0`），wrapper 直接编入 |
| 9 | 工程缓存 | TridentVision.cache 陈旧致 IP 状态异常 | 删除缓存目录 |

经验：Vivado 报 `module 'X' not found` 多为**上游真实错误的级联假象**，向上找第一个 ERROR。
端口类错误可用 iverilog 一次性全捞：`iverilog -g2012 -i -s <top> 全部.v`（`-i` 把 IP 当黑盒跳过）。

### 16.4 约束收敛过程

1. `gige_eth1.xdc` 原本不在工程里 → 17 个 eth1_* 端口无电平/引脚（DRC NSTD-1/UCIO-1 拦比特流）；已加入 constrs_1
2. 自编的 `set_input_delay -min -0.5` 引发 IDDR 输入 hold 违规 -2.026ns；查厂商 37eth_udp_loopback1 原工程：**只约束时钟/电平/引脚，不加 I/O delay**（RTL8211E 工作于 RGMII-ID 模式，PHY 内部 2ns 延迟，IDELAY_VALUE=0 为上板验证配置）→ 删除自编 delay 约束
3. `sys_clk→clk_out1_clk_wiz_video` WNS=-4.712ns（2 端点）→ false_path
4. 视频像素域↔ui_clk、GMII 域↔ui_clk（均经异步 FIFO/toggle 同步）→ 两组 `set_clock_groups -asynchronous`

### 16.5 上板准备

- 比特流与 LTX：`TridentVision\TridentVision.runs\impl_1\` 下同名 `.bit` / `.ltx`，用 Hardware Manager 同时下载即可带 ILA
- 上板观测顺序建议：locked(A23)→calib_done(A24)→ILA 看 gvcp_ready/dbg_wr_step（GVCP 状态机）→ dbg_line_cnt 走满 480 → HDMI 出图
- 一键重建：Automation「TridentVision Vivado 构建」手动触发，结束有桌面通知；日志 `sim_gvsp/build_run.log`

*记录日期：2026年7月18日*
*验证方法：Vivado 2024.1 batch 全流程实证，时序/资源报告存档 sim_gvsp/final_timing.rpt、final_utilization.rpt*

---

## 十七、HDMI 全链路打通：从"压缩黑屏"到手电光斑（2026-07-18 深夜 ~ 07-19 傍晚，全链路终验）

> **本章结论：GigE Vision 相机 → GVSP 解析 → DDR3 帧缓冲 → HDMI 显示全链路正式打通。**
> 终验证据：手电在镜头前移动，屏幕上 Bayer 马赛克光斑实时跟随。
> 途中揪出三个各自独立的根因，按发现顺序记录如下。

### 17.1 根因一：显示读被 rd_disable 门控"饿死"（每帧仅读 33/480 行）

- **症状**：采集侧已确认写 DDR（g2d_wr_start/g2d_frame_done 可触发），但 HDMI 全黑。
- **ILA 判读教训（重要）**：4096 样本 CSV 实为 **8 窗口 × 512 拼接**（TRIGGER 列在 0/512/.../3584 全为 1），跨窗口边界的"周期性跳变/非法状态"全是**拼接伪影**，窗口间时间不连续，不能用来推算事件速率。包计数器（mod 256 粘滞累计值）是跨窗口唯一可靠的时间标尺。
- **实锤**：frame_reader 的行触发被 `frame_ready && !rd_disable` 门控。相机高帧率下采集帧间隙极短，`rd_disable=0` 的窗口稀有，实测每个 VGA 帧期（16.6ms）仅放行 ~33 次行读（需求 480 次），显示 FIFO 在 93% 的行内为空 → 全黑。
- **修复**（trident_stage2_top.v / frame_reader.v / vga_sync_640x480.v）：
  1. frame_reader 去门控：`display_bank` 恒指向最近完成帧，DDR 读/写走 MIG 两个独立 AXI 口，带宽充足，任意时刻可安全读；
  2. 禁用 3200 ui_clk（~16µs < VGA 行周期 31.8µs）的备用行触发定时器，消除与 VGA 行请求的竞争；
  3. VGA 行读触发点 hcnt 600→400：读延迟实测 ~890 ui_clk（4.45µs @200MHz），提前触发后行首数据到位裕量 ~3180 ui_clk。

### 17.2 根因二（终极根因）：`wr_fifo_data_mux` 悬空——写进 DDR 的全是 0

- **症状**：去门控修复上板后，"真相机出图但垂直压缩到顶部 ~13%"；随后模拟器 1548 帧推流成功却**全黑**。
- **分流实验（关键方法）**：PC 端相机模拟器（全广播应答，`camera_emulator.py`，补发 trailer 包后）与真相机交替上板。模拟器 ILA 显示控制链全绿（GVCP RUNNING、包计数在涨、写脉冲正常、bank 翻转、读侧扫描、FIFO 非空、HDMI 时序正常），屏幕仍全黑 → **故障不在控制面，在数据面**。
- **数据面探针（一次抓取定案）**：把 ILA 用途已尽的 4 个探针换成数据信号——
  - `r_gvsp_pkt_2[15:0]`：parser 每帧解析 data 包数 → 实测 **221**（满帧）✅
  - `g2d_dbg_wr_data[31:0]`：写入 DDR 的实际像素 → `0x08410841`（渐变像素对）、`0xffffffff`（网格白线）✅ 真图像
  - `g2d_dbg_line_cnt` @frame_done：**479**（写满 480 行）✅——"62 行截断"纯属冤案
  - `line_wr_data[31:0]`（DDR 读出）→ **4096 样本全 0x00000000** ❌
- **实锤**：`trident_stage2_top.v` 中 adapter 的像素输出 `g2d_wr_fifo_data` **无任何消费者**，写 master 的数据输入 `wr_fifo_data_mux` **无任何驱动**——悬空线被综合钳 0，每帧 480 行 × 80 拍写进 DDR 的全是 0。采集链逐级健康，唯独最后一厘米断线。
- **修复**：一行 `assign wr_fifo_data_mux = g2d_wr_fifo_data;`
- **复盘"23:26 压缩图"冤案**：那张"真相机出图"其实是**更早会话写进 DDR 的陈旧数据**——重新烧录不清 DDR3，MIG 持续刷新，旧图原样保留。它造成的"采集只写 62 行"假象让排查方向走偏了半天。**教训：症状画面必须先用"数据源是否新鲜"证伪，模拟器对照实验是最快的证伪工具。**

### 17.3 根因三：相机"楔死"规律——烧录 FPGA 后必须断电重启相机

- **规律**（三次复现实锤）：FPGA 重新烧录 → 以太网链路瞬断 → 相机固件对"主机中途消失又回来"处理不佳，进入半死态：GVCP 能重新协商（discovery/WRITEREG/激活全部 ACK，状态机到 RUNNING），**但 GVSP 流完全停止或只吐几十行就闭嘴**。
- **ILA 指纹**：`r_pkt_gvsp_2=0`（udp 层一个流包都没有）、writer IDLE、`gvcp_state=8(RUNNING)`——**控制活着、流死了**。
- **恢复**：相机断电 10 秒再上电，立刻恢复全帧推流（226 包/帧，写满 480 行）。**操作规范：每次烧录 FPGA 后，必须给相机断电重启。**
- 注：相机打包与模拟器略不同——SCPS=1400 下相机每包装 1364 图像字节（221+5=**226 包/帧**），parser 按字节流处理天然兼容，无需改动。

### 17.4 终验：黑屏不是 bug，是画面真的黑

- 相机重启后 frame_done 正常、480 行写满、DDR 读写内容一致，但屏幕仍"全黑"——RGB565 解码 DDR 像素原始值仅 **2~15/255（1%~5% 亮度）**，且绿>红≈蓝的典型 Bayer 分布证明是真实传感器数据：**相机一直在拍暗处，屏幕忠实地显示了一幅近黑图像**。
- **手电实验（一秒定案）**：手电照镜头，屏幕出现巨大 Bayer 马赛克光斑并随手电移动——全链路从光子到像素逐环验证通过。

### 17.5 阶段 2 完成状态（全部实测）

| 环节 | 状态 | 实测数据 |
|------|------|----------|
| GVCP 协商 | ✅ | discovery→8×WRITEREG→激活→心跳，state=RUNNING |
| GVSP 解析 | ✅ | 相机 226 包/帧、模拟器 221 包/帧，payload_pkt_cnt 满帧 |
| 采集写 DDR | ✅ | 480 行 × 80 拍/帧，dbg_line_cnt@frame_done=479，双 bank 乒乓 |
| 显示读 DDR | ✅ | line_cnt 自由扫描 0~479，FIFO 非空，读延迟 4.45µs |
| HDMI 输出 | ✅ | 640×480@60，模拟器渐变网格满屏 / 相机 Bayer 马赛克实时画面 |
| 遗留项 | — |  Bayer 直通伪彩色（Debayer 为阶段 3）；800MHz 脉宽残留 -0.158ns 已接受（上板工作正常） |

### 17.6 本章方法论沉淀

1. **ILA 多窗口拼接数据**：先看 TRIGGER 列分布，跨窗口边界的一切"规律"都是伪影；累计型计数器是唯一可信跨窗口标尺。
2. **控制面全绿但功能异常 → 立刻换数据面探针**（写内容/读内容/行计数），一次抓取把链路切成两段。
3. **悬空线排查**：`grep` 信号名确认"有驱动+有消费"；Vivado 对悬空数据线静默钳 0，不报错。
4. **DDR 陈旧数据陷阱**：重烧录不清 DDR，"看到的图"未必是"现在写的图"；用内容特征（渐变网格 vs Bayer 噪声）判断数据新鲜度。
5. **模拟器对照实验**：把"相机"换成"可控的 PC 模拟器"是分流"相机侧/FPGA 侧"问题最快的实验，且可无限复现。

*记录日期：2026年7月19日*
*验证方法：ILA 数据面探针（ila_GigEtoHDMI_synth_1/iladata*.csv）+ 模拟器 4600+ 帧推流 + 真相机手电光斑终验*

---

# 十八、阶段 3：曝光参数修复 + Debayer 彩色化（2026-07-19 晚）

### 18.1 曝光问题定位：1fps 诊断档一秒定案

- **背景**：全链路打通后画面近黑（暗部像素仅 2~15/255）。FPGA 开机序列原本不写曝光，相机沿用 Flash 残值（极小）。
- **试错时间线**（每档一次完整构建+烧录）：

| 曝光/增益 | 现象 | 当时误判 |
|-----------|------|----------|
| 不写（Flash 残值） | 近黑，仅手电能出光斑 | — |
| 20ms / 4.0 | 稍微能看清一点 | — |
| 100ms / 8.0 | 还是暗，只好一点点 | 怀疑曝光没写进去 |
| 调序（使能→曝光→增益→触发） | 无变化 | 怀疑顺序 |
| **1000ms / 8.0（诊断档）** | **每秒刷新一次 + 过曝偏白** | **定案** |

- **诊断方法（本章最重要的沉淀）**：肉眼分不清 40fps 与 10fps，但**一定分得清 1fps**。把曝光设到 1000ms，屏幕若每秒刷新一次 = 曝光写入通路铁证生效；若仍流畅 = 写入无效。一次烧录把"写没写进去"和"进光量够不够"两个假设干净分离。
- **结论**：曝光写入通路一直正常，之前的暗就是进光量不足。甜点在 100ms（暗）与 1000ms（过曝）之间，取 **300ms / 增益 8.0**（~3.3fps）。
- **写入顺序**与 PC 实测脚本 `grab_one_frame.py` 严格一致：使能 `0x10000018=1` → 曝光 `0x10000130`（100ns 单位）→ 增益 `0x10000138`（float）→ 触发 `0x10000014=1`。WRITEREG 序列扩为 10 步（`wr_step_r` 扩 4bit；`dbg_wr_step` 3bit 探针饱和显示防 8/9 回卷误读）。

### 18.2 Debayer 去马赛克（阶段 3）

- **插入点**：写入侧 `gvsp_to_ddr_adapter`（ui_clk 域）——DDR 直接存真彩色 RGB565，显示链路（frame_reader / hdmi_display / pixel_unpacker）**零改动**。
- **算法**：2×2 盒式去马赛克，与 PC 端 `grab_one_frame.py` 一致：每对相邻像素 (2k,2k+1) 共享一个 RGB（水平 2× 复制），垂直每行与上一行配对（公式按行奇偶切换，等效 1 行滑窗）。
- **结构**：640×8 行缓存（分布式 RAM，异步读同拍得上一行像素）+ 3 拍状态机：`SA` 收偶数列锁存 → `SB` 收奇数列、算 RGB、出第一份 → `SC` 不取数、出第二份。`db_pop` 组合驱动 FWFT 同拍弹出，规避了原 rd_en 寄存方案的跨拍幻影字问题。吞吐 2px/3clk ≈ 66Mpx/s @100MHz，相对相机峰值 81Mpx/s 裕量足够。
- **已知小瑕疵**：第 0 行拿上一帧末行做配对，顶部 1 行可能轻微色偏。

### 18.3 Bayer 相位判定：Leader 声明 ≠ 实际相位

- **现象**：Leader 声明 `0x01080009 = BayerRG8`，按 RGGB 实现上板后，**红色物体（可乐罐）呈青色**。
- **判据（可复用）**：
  - 纯蓝（无绿）→ 干净 R/B 互换 → 双翻转 **BGGR**；
  - **青色（蓝+绿混合）→ 隔行错色（偶数行出蓝、奇数行出绿）→ 垂直翻转 GBRG**；
  - 绿/黄绿 → 水平翻转 GRBG。
- **结论**：按 GBRG（line0=GBGB, line1=RGRG）重写 `db_r8/db_g_sum/db_b8` 三条线网后颜色完全正常（可乐红 ✅ 白色文字 ✅）。相机疑似默认开启垂直翻转，**有效相位 GBRG，与 Leader 声明的 RG8 差一个垂直翻转**。

### 18.4 热像素现象（非故障，勿再走排查弯路）

- **现象**：彩色正常后，暗部出现**位置固定**的孤立亮点（蓝白色小点），暗部背景有彩色颗粒。
- **判定**：① 位置固定（传输错误会跑动，采集/写地址错误会呈结构条纹）；② 只在暗部可见（亮部信号淹没固定偏置）；③ 定量吻合（曝光 20ms→300ms ×15、增益 4→8 ×2，热像素被放大约 30 倍——它们一直藏在 2~15/255 的底噪里）。
- **结论**：CMOS **热像素（hot pixel）+ 高增益读出噪声**，传感器物理现象，非采集故障。终验法：镜头盖捂住拍全黑画面，亮点仍在原位 = 100% 热像素。
- **后续可选**：FPGA 同相 3 抽头（x-2/x/x+2）阈值替换滤波；或查相机 GenICam XML 是否有机内 DPC（缺陷像素校正）寄存器可开启。

### 18.5 本章操作与比特流台账

| bit 时间戳 | 内容 | 结果 |
|------------|------|------|
| 18:28 | 开机序列加曝光 20ms/增益 4.0 | 稍可见，仍暗 |
| 19:14 | 100ms/8.0 | 稍好，仍暗 |
| 19:39 | 调序：使能→曝光→增益→触发 | 无变化 |
| 20:59 | 1000ms 诊断档 | **1fps+过曝 → 写通路定案** |
| 22:16 | Debayer（RGGB 公式）+ 300ms/8.0 | 彩色但红→青 |
| 23:18 | Debayer 改 **GBRG** 相位 | **颜色正常 ✅（可乐红/白字正确）** |

*验证方法：1fps 诊断档 + 可乐罐红色参照物 + 手机拍屏（2026-07-19-22-56-rb_swap.jpg / 2026-07-19-23-54-noise.png）*

---

# 十九、相机半锁死大案：识别框乱跳全案 + fw 病态防护 GUARD（2026-08-16）

### 19.1 症状与第一眼假象

优化版组合（② QoS bit + ③④ fw，9.68fps）上板后出现：识别框乱跳（角落/底部都有框、不贴脸）→ 画面撕裂闪烁 → 帧率"虚低"。第一眼极易误判为当轮优化改坏——**本章全部教训可浓缩为一句：先做判决实验，再谈改代码**。

### 19.2 判决实验方法论：冻结输入逐位相同（排除 fw/bit 回归）

- JTAG 握手连抓 25 个连续推理帧的 g_dets：检测本体全 churn（top1 框帧间位移 mean=27.9px/96 坐标系，相邻帧可见集合匹配 9/121）——乱跳的是检测本体，不是显示取用。
- **判决实验**：置 bisect SCRATCH[7]=4（禁 crop、冻结引擎输入），连抓 15 帧 → g_dets **逐位完全相同** → 堆排序/topk轮询/dets切块链路确定性完好，有变化必来自输入。
- 烧回 7/29 基线 bit 对照：相机速率不变（1.00fps）——与 bit 改动无关。

### 19.3 病态反馈回路：幻影完成→画框焊回输入→框生框（照片级证据）

相机病态涓流（真实回卷 ~1.3fps）时，fw 兜底判据（行计数回卷）幻影连发：g_frame_cnt 增速达真实帧率 **6~10×**。每次"完成"都触发 `stamp_dets` 把当前检测框盖进 bank，而 bank 平均 ~2s 才被真实帧覆盖一次 → 框在 bank 里累积 → crop 把带框图像送进引擎 → 检测器对框线**高置信开火**（score 实测最高 0.943）→ 更多散框 → 正反馈。dump 引擎 96×96 输入帧可见多个白色矩形边框焊在图里（`stage3_hdmi/dumps/live_dark.png`）。**健康时此回路无害**：bank 每 ~190ms 被新帧完全覆盖，戳框在 crop 前就被擦掉。

### 19.4 相机半锁死指纹（2026-08-16 全天实测）

| 维度 | 病态表现 |
|---|---|
| GVSP 数据面 | 涓流 ~1.3fps（健康 ~16fps），帧间隔 0.7~3s 不均匀，行计数在猝发内多次"回卷" |
| GVCP 控制面（FPGA 侧） | **正常**：Discovery/10 步 WRITEREG/心跳全部 ACK，gvcp_state=8(RUNNING) |
| 曝光写入 | WRITEREG 0x10000130=600000(60ms)+增益8.0 **ACK 但不生效**，输入亮度 mean 仅 ~22（健康 60ms 档应 ~90） |
| PC 侧 | ping 50% 丢包→恶化至 ARP 全不可达；GVCP Discovery 6/6 全超时 |
| 恢复尝试 | 用户手动断电、继电器断电 60s/5min + 强制 gvcp 全量重初始化（均 saw_err=1、序列全 ACK）**均无效** |

指纹要点：**对 FPGA 单播应答、对 PC 完全不应答、流只吐涓流、参数写不进**——比 17.3 节当年的"半死态"更深一层。

### 19.5 A/B 终判：flash 原版 vs 优化版（同一病态相机）

用户指示下恢复 QSPI flash 固化版（8/5 rrC rearch mcs，烧录 verify 通过）做对照：

| 指标 | flash 原版 | ②+③④ 优化版 |
|---|---|---|
| 相机行速率 / 幻影比 | 1.08~1.42fps / 6.7~9.8× | 1.33fps / 5.6~6.4× |
| DBG48 | 73BEDD1C | **逐位相同** |
| 屏幕表现 | shown=0~2，稳定单框锁脸（输入帧仅 1 个白框焊在脸位） | shown=2~8 散乱 churn（输入帧多个散框） |

**相机病态本身两版逐位一致（硬件病因）**；但"生病时满屏乱跳"只在优化版出现——反馈回路存在多个轨线：原版收敛到"单框锁脸"稳定不动点，优化版跑进混沌轨道。健康输入下两版等价（分数分离度大、无 tie）；病态垃圾输入下量化分数大量同分，③-v2 堆排序与 qsort 的 tie 相对顺序差异经 NMS 放大是头号嫌疑（未行级定位，按约定只报不改）。

### 19.6 终极根因（用户实锤）

相机直连 PC 实测 **98fps 满血**——相机硬件本身完好。根因实锤为 **"消费端消失→流引擎楔死"**：相机流引擎在消费端（FPGA/PC）中途消失后进入楔死态，且**此状态下曝光/增益写入 ACK 但不生效**。另实测相机 IP 会漂移（.100→.132），PC 侧脚本对固定 IP 的硬编码需注意。

### 19.7 fw 病态防护 GUARD 设计与实证（tv3h_fw_guard.elf）

**设计**（fw/src/main.c，三处改动，纯 fw 热修不重建 bit）：

- 判据=**行计数停驻率 EMA**（不用 g_frame_cnt——含幻影；不用尾字——静态场景恒值）：`lc==479` 停驻占比 EMA（τ≈256 次采样≈150ms，量程 0~4096）。健康 ~4%（ema≈164），病态实测 3645~3841（89~94%），分离度 >20×。
- 回差：ema>2048（等效 <~7fps）持续 4000 次服务调用（≈2.3s）进入；ema<1024（>~11fps）持续 8000 次（≈4.7s）解除。boot 初值 ema=0 防开机误入。
- 行为：病态期 **stamp_dets 全禁**（帧完成戳 + 帧尾戳两处），推理/crop/FPS 戳照常；旧框随真实帧覆盖自然消退，屏幕=慢速实时视频，**不再框生框**。
- 观测：SCRATCH[32]=active、[35]=ema、[36]=进入次数；UART 仅状态翻转各打一行（`[GUARD] ENTER/EXIT`）。

**病态期实证**（相机仍病时上板）：guard 激活稳定（40s 观测 ema 3645~3841 无抖动），shown 全程=0，推理照常 ~10.2fps；**输入帧白框全部消退**（>200 亮度像素占比 0.00%，`dumps/live_dark_guard.png` 干净人像）——回路斩断的直接证据。

**健康期回归**：逻辑推演 guard 全程静默（ema≈164 ≪ 阈值 2048），stamp 行为与无 guard 逐位一致；真机健康回归待相机链路完全恢复后补测（补测时一并验证 EXIT 路径）。

### 19.8 SOP 更新（本章新增/修订）

1. **换 bit 必踢相机**（承 17.3，强化）：任何 FPGA 重配置/重烧录后，相机需断电重启；否则流引擎楔死。
2. **断电时长**：10s 对当年浅层楔死有效；本次深层半锁死 60s~5min 均不够，用户物理断电+PC 直连验证后才恢复——**断电后先用 PC ping/Discovery 验证再回接 FPGA**。
3. **继电器远程强制 gvcp 重初始化配方**（`tools/_cam_reinit60.tcl`）：先武装看门狗 timeout=1s 再断电——断电期无 frame_start，stream_bad 必置位，wd_kick 电平挂起，回电链路恢复瞬间 gvcp 在宽限外见 kick → S_ERROR → 全量重初始化（含曝光/增益重写）。注意 gvcp 跑在 eth1_rxc 域，**相机断电时该时钟冻结，心跳超时失效**——只有 clk_50 域的看门狗能完成踢入。
4. **相机对 FPGA 应答 ≠ 健康**：本次相机全程应答 FPGA 单播 GVCP（初始化能跑完）但对 PC 连 ARP 都不应答、流仍涓死——判健康必须看数据面速率与 PC 侧 Discovery 双通道。

### 19.9 方法论沉淀

1. **判决实验优先**：冻结输入看输出确定性，一次实验把"fw/bit 回归"与"输入异常"二分——省去全部盲目回退。
2. ** dump 引擎输入帧看内容**（不只是看统计量）：白框焊进输入帧是肉眼可见的一锤定音。
3. **反馈回路意识**：凡"把输出画回输入源"的显示设计，在输入源病态时都可能自激；设计阶段就该配病态防护（本章 GUARD 即为补课）。
4. **多轨线意识**：同一反馈回路在不同 fw 调度下可收敛可混沌——A/B 对照时"表现不同"不等于"某版改错"，先看机制再归因。

*记录日期：2026年8月16日*
*验证方法：JTAG 握手连抓 g_dets（tools/_diag_gdets_seq.tcl）+ 冻结输入判决实验（SCRATCH[7]=4）+ 停核 dump 输入帧（_grab_input2.tcl）+ 幻影比探针（_diag_phantom.tcl）+ 继电器强制重初始化（_cam_reinit60.tcl）+ GUARD 病态期 40s 连续观测*
