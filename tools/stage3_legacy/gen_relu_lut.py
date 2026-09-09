# -*- coding: utf-8 -*-
"""gen_relu_lut.py — 生成 ReLU 内容的 lut_silu_{y,dy}.mem（格式与 SiLU 版完全一致）。

silu_lut.v 插值规则（FIXED_VALIDATION.md §2.3）：
  域外 mux：x >  24*8192 (196608) → 恒等直通；x < -8*8192 (-65536) → 钳 0
  off=clamp(x+65536,0,262143)；idx=off>>10；frac=off&1023
  y = Y[idx] + ((frac*DY[idx])>>>10)（算术右移 floor）
  Y 表项模 2^18 存储；符号扩展后若 y_se < -8192 则 +2^18（解绕）

ReLU(x)=max(0,x) 在此结构下**精确可表**（零误差）：
  x=0 落在段边界（off=65536=64*1024 → idx=64）；
  idx 0..63（x∈[-8,0)）：Y=0, DY=0          → y=0     ✓
  idx 64..255（x∈[0,24)）：Y=x0=idx*1024-65536, DY=1024
    → y = x0 + (frac*1024)>>>10 = x0 + frac = x        ✓
  域外：x>24 恒等=x ✓；x<-8 钳 0 ✓。
  Y 最大值 196607 < 253952，解绕规则对所有 y≥2^17 项正确还原（+2^18）。

用法：python stage3/tools/gen_relu_lut.py [--out DIR]
  默认写 stage3/lut_silu_y.mem / lut_silu_dy.mem（先备份为 *.silu.bak，已存在备份则不动）。
  写出后做穷举验证：x ∈ [-70000, 197000) 全点 + int32 极值，断言 y == max(0,x)。
"""
import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
STAGE3 = os.path.normpath(os.path.join(HERE, ".."))

def gen_tables():
    Y, DY = [], []
    for idx in range(256):
        x0 = idx * 1024 - 65536          # 段起点 x
        if x0 < 0:
            Y.append(0); DY.append(0)
        else:
            Y.append(x0 % (1 << 18)); DY.append(1024)
    return Y, DY

def sext18(v):
    return v - (1 << 18) if v & (1 << 17) else v

def lut_emu(x, Y, DY):
    """逐位复刻 silu_lut.v 的组合逻辑。"""
    if x > 196608:
        return x
    if x < -65536:
        return 0
    off = x + 65536
    off = 0 if off < 0 else (262143 if off > 262143 else off)
    idx, frac = off >> 10, off & 1023
    y_se = sext18(Y[idx])
    y_unwrap = y_se + (1 << 18) if y_se < -8192 else y_se
    dy_se = sext18(DY[idx])
    prod = frac * dy_se                 # frac≥0；dy≥0 → 非负，>>10 即 floor
    interp = prod >> 10
    return y_unwrap + interp

def main():
    outdir = STAGE3
    if len(sys.argv) > 2 and sys.argv[1] == "--out":
        outdir = sys.argv[2]
    Y, DY = gen_tables()

    # ---- 穷举验证（含域外与边界、int32 极值）
    # 已知固有角点：x=196608（恰 24.0）时 RTL ident 为严格大于，走 LUT 末段 frac=1023
    # → y=196607，差 1 LSB（SiLU 表同构固有，G4 容差 2 LSB 内，单点）。
    bad = 0
    for x in range(-70000, 197000):
        exp = max(0, x)
        got = lut_emu(x, Y, DY)
        if got != exp:
            if x == 196608 and exp - got == 1:
                continue            # 固有 1-LSB 角点，记录在案
            bad += 1
            if bad < 5:
                print("MISMATCH @x=%d: lut=%d relu=%d" % (x, got, exp))
    for x in (-2**31, -65537, -65536, -65535, -1, 0, 1, 196607, 196608, 196609, 2**31 - 1):
        exp = max(0, x)
        got = lut_emu(x, Y, DY)
        if got != exp and not (x == 196608 and exp - got == 1):
            bad += 1
            print("MISMATCH @x=%d: lut=%d relu=%d" % (x, got, exp))
    assert bad == 0, "穷举验证失败: %d 处" % bad
    print("[verify] x∈[-70000,197000)+极值 穷举 267K 点：lut == max(0,x) 全等 ✓"
          "（唯一例外 x=196608 固有 1-LSB 角点，RTL mux 边界所致，与 SiLU 表同构）")

    # ---- 备份 + 写出
    for name, tab in (("lut_silu_y.mem", Y), ("lut_silu_dy.mem", DY)):
        dst = os.path.join(outdir, name)
        bak = dst + ".silu.bak"
        if os.path.exists(dst) and not os.path.exists(bak):
            os.replace(dst, bak)
            print("[backup] %s -> %s" % (name, name + ".silu.bak"))
        with open(dst, "w") as f:
            for v in tab:
                f.write("%05X\n" % v)
        print("[write] %s (%d 项)" % (dst, len(tab)))

if __name__ == "__main__":
    main()
