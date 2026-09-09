# TF 卡镜像 Windows 写卡说明（M5d-TFLOAD）

> 目的：把 `tools/gen_tf_image.py` 生成的 `tf_image.img`（约 31 MB）按 raw 方式写入 TF 卡。
> FPGA 端 `tf_loader` 上电从固定 LBA 裸读，**无文件系统**——必须用 raw/扇区级写卡工具，
> 直接复制文件到 TF 卡盘符 **无效**。

## 0. 准备

- TF 卡一张：**SDHC，≥ 4 GB**（加载器按 SDHC 块寻址；老 ≤2GB SDSC 卡不支持）
- USB 读卡器（板载卡槽亦可）
- 生成镜像：
  ```
  cd stage3_hdmi/tools
  python gen_tf_image.py
  ```
  看到 `自检: OK` 再继续；FAIL 绝对不要写卡。

## 1. 确认物理盘号（防呆关键步骤）

1. 插入 TF 卡。
2. `Win+X` → **磁盘管理**（diskmgmt.msc），找到 TF 卡对应的**磁盘编号**
   （如"磁盘 2"，按容量/可移动介质辨认，通常显示为一个可移动磁盘）。
3. 或命令行（管理员 PowerShell）：
   ```powershell
   Get-Disk | Format-Table Number, FriendlyName, Size, BusType
   ```
   记下 `Number`（例如 2）。

**⚠️ 写错物理盘 = 抹掉该盘全部数据，不可恢复。三确认再动手。**

## 2. 写卡（推荐 HDD Raw Copy Tool，图形化最稳）

**方式 A：HDD Raw Copy Tool（免费，推荐）**
1. 下载安装（Roadkil / hddguru 版均可），**右键 → 以管理员身份运行**。
2. SOURCE：双击 `File` → 选 `tf_image.img` → Continue。
3. TARGET：双击选中**第 1 步确认的 TF 卡物理盘** → Continue。
4. 点 `START`，等进度条完成（31 MB 约 1 分钟）。

**方式 B：Rufus（开源）**
1. 管理员运行 Rufus。
2. 设备：选 TF 卡盘符；引导类型选择：点"选择"→ 文件类型切到 `*.img` → 选 `tf_image.img`。
3. 点开始（Rufus 会以 dd 模式逐扇区写入；若提示下载额外组件，取消并改用方式 A）。

**方式 C：dd for Windows（命令行，熟手）**
```
dd if=tf_image.img of=\\.\PhysicalDrive<N> bs=1M --progress
```
`<N>` = 第 1 步的磁盘编号。bs=1M 分块写。

## 3. 写后验证（可选但建议首次做）

用 HDD Raw Copy 反向读回：SOURCE 选 TF 卡物理盘，TARGET 选文件 `readback.img`，
对比前 32,473,088 字节与 `tf_image.img`：
```powershell
fc /b tf_image.img readback.img
# 或只比头部：python -c "a=open('tf_image.img','rb').read();b=open('readback.img','rb').read(len(a));print('MATCH' if a==b else 'DIFF')"
```

## 4. 上板

1. 板子**断电**插卡（不支持热插拔）。
2. 上电。`tf_loader` 自动：SD 初始化（150 kHz）→ 读超级块 → 校验 magic/CRC
   → 高速 18.75 MHz 逐扇区读 → 写 DDR → 区段 CRC 比对 → 完成放行 MicroBlaze。
3. 预计耗时 **18~21 s**（31 MB @ 18.75 MHz SPI）。
4. JTAG 观测（xsct）：
   ```
   mrd 0x44A00090     # TF_STAT: bit31 done / bit30 err / [29:26] err_code / [25:22] state
   ```
   - `0x80000000` 附近值（bit31=1）= 加载完成
   - err_code：1=卡内容错 2=weights CRC 3=rom CRC 4=无卡/init 超时 5=读超时 6=DDR 写错 7=内部溢出
   - 失败会自动重试 3 次，之后每 30 s 后台重试；`mwr 0x44A00094 0x1` 立即重试（kick）。
5. 开发旁路（不走卡，用 JTAG 预灌 weights 的老流程）：
   ```
   mwr 0x44A00094 0x2    # bypass=1 → 立即放行 MB
   ```

## 5. 常见问题

| 现象 | 排查 |
|---|---|
| TF_STAT err_code=4 | 卡没插好 / 非 SDHC 卡 / 卡槽供电；重新插拔后 kick |
| err_code=1 | 卡内不是本镜像（复制文件≠写镜像；或写错了盘）→ 重走第 2 节 |
| err_code=2/3 | 写卡过程出错 / 卡坏块 → 重写或换卡 |
| 一直 0（state=0） | bit 不是含 M5d-TFLOAD 的构建 → 重烧新 bit |
