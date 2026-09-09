#!/usr/bin/env python3
# prf_ref.py — DNA license PRF 的 Python 参考实现（未来 license_keygen 的核心）
# 必须与 ip_core/rtl/dna_license.v 的 prf/fp_of/key_of 逐位一致。
# 用法: python prf_ref.py --dna 1F123456789ABC   → 打印 FP/FULL/TRIAL 三个 96bit hex
M32 = 0xFFFFFFFF
SALT1 = 0x54524944454E5431   # "TRIDENT1"
SALT2 = 0x54524944454E5432   # "TRIDENT2"

def rotl(x, r):
    return ((x << r) | (x >> (32 - r))) & M32

def prf(a, b, c):
    for i in range(24):
        k = (0x9E3779B9 + i * 0x7F4A7C15) & M32
        a = (a + b) & M32; a = rotl(a, 7);  a ^= c
        c = (c + a) & M32; c = rotl(c, 9);  c ^= b
        b = (b + c) & M32; b = rotl(b, 13); b ^= (a + k) & M32
    return a, b, c

def fingerprint(dna):          # dna: int, 57-bit
    a = (SALT1 & M32) ^ 0x444E4101 ^ (dna & M32)
    b = (SALT1 >> 32)  ^ 0x444E4102 ^ (dna >> 32)
    return prf(a, b, 0x9E3779B9)

def key_of(fp, ktype):         # fp: (a,b,c) tuple
    a = fp[0] ^ (SALT2 & M32) ^ ktype
    b = fp[1] ^ (SALT2 >> 32)
    c = fp[2] ^ 0xA5A55A5A
    return prf(a, b, c)

def h96(t):
    return "%08X%08X%08X" % t

def main():
    import argparse
    p = argparse.ArgumentParser()
    p.add_argument("--dna", help="57-bit DNA hex（离线预知 DNA 时用）")
    p.add_argument("--fp", help="96-bit 指纹 hex（板上读出后的正式 keygen 路径）")
    a = p.parse_args()
    if a.fp:
        v = int(a.fp, 16)
        fp = ((v >> 64) & M32, (v >> 32) & M32, v & M32)
    elif a.dna:
        dna = int(a.dna, 16) & ((1 << 57) - 1)
        fp = fingerprint(dna)
    else:
        p.error("need --dna or --fp")
    print("FP=%s"    % h96(fp))
    print("FULL=%s"  % h96(key_of(fp, 0xF1)))
    print("TRIAL=%s" % h96(key_of(fp, 0x7E)))

if __name__ == "__main__":
    main()
