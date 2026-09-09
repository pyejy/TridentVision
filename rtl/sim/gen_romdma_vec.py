# gen_romdma_vec.py — engine_rom_dma burst 16→64 回归向量生成
# 产出（accel/sim/vec/）：每个向量 ddr.memh（DDR 字镜像）+ gold_addr/gold_data.memh（期望 cfg 写）+ meta.txt（SA/NW/RN/BASE/期望err）
import os, struct

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vec")
os.makedirs(OUT, exist_ok=True)

def emit(name, sa_byte, chunks, rn, base=0, pad_words=0, expect_err=0):
    """chunks = [(Z, [lit words...]), ...]；pad_words = 流尾附加字数（测 DRAIN/截短）"""
    stream = []
    gold_addr, gold_data = [], []
    addr = base
    produced = 0
    for z, lits in chunks:
        stream.append((len(lits) << 16) | z)
        addr += z; produced += z
        for w in lits:
            stream.append(w & 0xFFFFFFFF)
            gold_addr.append(addr); gold_data.append(w & 0xFFFFFFFF)
            addr += 1; produced += 1
    nw = len(stream) + pad_words
    for i in range(pad_words):
        stream.append(0xDEAD0000 | i)          # 尾垫（应被 DRAIN 丢弃或触发截短判 err）
    # DDR 镜像：SA 所在页起铺满（覆盖跨界），word 索引 = byte/4
    img_words = (sa_byte // 4) + len(stream) + 64
    mem = [0xBAD0_0000 | (i & 0xFFFF) for i in range(img_words)]   # 非流区填哨兵
    off = sa_byte // 4
    for i, w in enumerate(stream):
        mem[off + i] = w
    d = os.path.join(OUT, name)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "ddr.memh"), "w") as f:
        for w in mem: f.write("%08x\n" % w)
    with open(os.path.join(d, "gold_addr.memh"), "w") as f:
        for a in gold_addr: f.write("%03x\n" % a)
    with open(os.path.join(d, "gold_data.memh"), "w") as f:
        for w in gold_data: f.write("%08x\n" % w)
    with open(os.path.join(d, "meta.txt"), "w") as f:
        f.write("SA=%08x NW=%d RN=%d BASE=%d ERR=%d NGOLD=%d\n" %
                (sa_byte, nw, rn, base, expect_err, len(gold_addr)))
    print("%-8s SA=%#06x NW=%-4d RN=%-4d gold=%-4d err=%d" %
          (name, sa_byte, nw, rn, len(gold_addr), expect_err))

# vec1 基本：长 L 跨多段(70>64) + Z=0 chunk + 大跳过 + 尾垫触发 DRAIN
emit("vec1", 0x00000100,
     [(5, list(range(0x1000, 0x1000+70))),
      (0, [0xAAAA0001, 0xAAAA0002, 0xAAAA0003]),
      (1000, list(range(0x2000, 0x2000+130))),
      (2, [])],
     rn=5+70+0+3+1000+130+2, pad_words=3)

# vec2 4KB 页界：SA=4064 → 首段 room_w=8（burst 64 被页余量截），流跨界
emit("vec2", 0x00000FC0,
     [(1, list(range(0x3000, 0x3000+20))),
      (3, [0xBBBB0001]*5),
      (0, [])],
     rn=1+20+3+5)

# vec3 chunk 头恰在段尾拍（word63=64 段最后一拍），lit 跨段续解
emit("vec3", 0x00000200,
     [(2, list(range(0x4000, 0x4000+62))),
      (7, list(range(0x5000, 0x5000+10))),
      (0, [])],
     rn=2+62+7+10)

# vec4 空流：NW=0 RN=0 → 立即 DONE，无写
emit("vec4", 0x00000400, [], rn=0)

# vec5 截短流：rn 大于实际产出 → dma_err sticky（负向）
emit("vec5", 0x00000600, [(0, [0x11111111, 0x22222222, 0x33333333])], rn=10, expect_err=1)

print("OK ->", OUT)
