# keygen 工具说明（厂商内部）

## ⚠️ 保密警告

`prf_ref.py` 是 TridentVision license 体系的**厂商私钥等价物**：
它完整实现了 PRF（ARX 24 轮）+ 盐值（SALT1/SALT2 = "TRIDENT1"/"TRIDENT2"）。
**泄露 = 任何人可为任意芯片伪造 key = license 体系作废。**

- 严禁放入任何客户交付包、公开仓库、邮件明文
- 建议仅存于厂商内部受控机器，访问留痕
- 每次签发 key 应登记（见《厂商操作手册》§4）

## 用法

```bat
:: 正式路径：客户从板上读指纹（FP0:FP1:FP2 拼接成 24 个 hex 字符）发来后
keygen.bat 0123456789ABCDEF01234567
:: 输出：
:: FP=0123456789ABCDEF01234567
:: FULL=F0E1D2C3B4A5968778695A4B    ← 正式授权 key（发客户）
:: TRIAL=A1B2C3D4...               ← 试用 key（4000 帧配额）

:: 离线路径：预知芯片 DNA 时（产线预烧场景）
keygen.bat --dna 1F123456789ABC
```

依赖：Python 3（无第三方库）。

## 与 RTL 的一致性

本工具与 `dna_license.v` 的 PRF/种子构造逐位一致（仿真对拍验证）。
**修改 dna_license.v 的 SALT/轮数/种子常量时，必须同步修改本工具并重新对拍。**

## 输出说明

| 输出行 | 含义 | 用途 |
|---|---|---|
| `FULL` | 正式 key | 永久解锁；客户写 KEY0/1/2 后 STATUS=0x47 |
| `TRIAL` | 试用 key | 配合试用配额（4000 帧）使用；耗尽后引擎重新门控 |

key 拆分给客户的写法：FULL 的 24 hex 按 8+8+8 拆为 KEY0(高)/KEY1/KEY2(低)。
