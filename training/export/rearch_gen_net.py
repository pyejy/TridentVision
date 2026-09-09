#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""rearch_gen_net.py — REARCH-v1 引擎编译器（改编自 accel/scripts/gen_net.py，M3 规划器）
解析 training/export/rearch_int8.bin，镜像 rearch_export.forward_int，为 96×96 输入生成
training/export/sim_net/ 下：
  mem_input.hex / mem_weights.hex  : 预载镜像（$readmemh 到 addr 0 / 0x4000）
  prog.hex    : 作业程序，每行 16×32bit 字（128 hex），字段见 pack_job
  points.hex  : golden 点表：base(8) flags(2) tiles(2) H(4) W(4) C(4) job(4) name(96hex)
  points_names.txt / sc_JJJJ.hex（每 conv job 尺度 ROM：multM g0[1024]+g1[1024]+bias[1024]）
  net_params.vh / compile_report.json（逐 job MACs/beats/ISA/wbuf 多趟标注）
作业模式：0=CONV 1=ADD 2=UPSAMPLE 3=POOL5（REARCH 无 4=ATTN / 无 dw）
布局约定（与 V1.0 相同）：
  激活 tile-major：addr = base + (ch/16)*H*W + y*W + x，通道 lane = ch%16
  concat 零拷贝：2 区输入 conv（in0/in1 + split=tiles(in0)）
  SPPF 2 区 concat：cv1/pool1 显式写入同一连续 cat 区的 2 个 slab
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))      # training/export/
EXP = HERE
NET = os.path.join(EXP, "sim_net")
os.makedirs(NET, exist_ok=True)
BIN = os.path.join(EXP, "rearch_int8.bin")
TBV = os.path.join(EXP, "tb_vectors")

# ============================================================ bin 解析（Y26F v1，与 V1.0 parser 相同）
d = open(BIN, "rb").read()
assert d[:4] == b"Y26F"
_, ver, nc, np_, na, nt, ns, _ = struct.unpack("<4s7I", d[:32])
off = 32
CONVS = {}
for _ in range(nc):
    name = d[off:off + 48].rstrip(b"\x00").decode(); off += 48
    kind, act, ng, bits = struct.unpack("<4B", d[off:off + 4]); off += 4
    O, C, kh, kw, sh, sw, pad = struct.unpack("<7I", d[off:off + 28]); off += 28
    scale, multY, shiftY = struct.unpack("<f2i", d[off:off + 12]); off += 12
    groups = []
    for _g in range(ng):
        ch0, ch1, shiftM, sx = struct.unpack("<2Iif", d[off:off + 16]); off += 16
        groups.append(dict(ch0=ch0, ch1=ch1, shiftM=shiftM))
    multM = []
    for g in groups:
        multM.append(list(struct.unpack("<%di" % O, d[off:off + 4 * O]))); off += 4 * O
    bias = list(struct.unpack("<%di" % O, d[off:off + 4 * O])); off += 4 * O
    nw = O * C * kh * kw
    w = struct.unpack("<%db" % nw, d[off:off + nw]); off += nw
    CONVS[name] = dict(name=name, kind=kind, act=act, bits=bits, O=O, C=C,
                       k=kh, s=sh, pad=pad, multY=multY, shiftY=shiftY,
                       groups=groups, multM=multM, bias=bias, w=w)
for _ in range(np_):
    off += 56
ADDS = {}
for _ in range(na):
    name = d[off:off + 48].rstrip(b"\x00").decode(); off += 48
    bits, scale, mA, sA, mB, sB = struct.unpack("<B3xf4i", d[off:off + 24]); off += 24
    ADDS[name] = dict(bits=bits, multA=mA, shiftA=sA, multB=mB, shiftB=sB)
assert nt == 0, "REARCH 应无 attn 记录"
print("bin: %d convs %d adds %d attns" % (nc, na, nt))

# ============================================================ 布局
INPUT_BASE, W_BASE, ACT_BASE = 0, 0x4000, 0x100000
jobs, regions, points, w_lines = [], {}, [], []
w_off = [0]
act_off = [0]
cur_job = [0]

def alloc_at(name, base, C, H, W, point=True):
    regions[name] = (base, (C + 15) // 16, H, W, C)
    if point:
        points.append((name, cur_job[0], 0))

def alloc(name, C, H, W, point=True):
    base = ACT_BASE + act_off[0]
    act_off[0] += ((C + 15) // 16) * H * W
    alloc_at(name, base, C, H, W, point)
    return name

def pack_w(c):
    O, C, k, w = c["O"], c["C"], c["k"], c["w"]
    def at(o, i, ky, kx):
        if o >= O or i >= C:
            return 0
        return w[((o * C + i) * k + ky) * k + kx]
    ot, it = (O + 15) // 16, (C + 15) // 16
    lines = []
    for to in range(ot):
        for ti in range(it):
            for tap in range(k * k):
                ky, kx = tap // k, tap % k
                for i8 in range(8):
                    word = 0
                    for o2 in range(2):
                        row = 0
                        for c16 in range(16):
                            row |= (at(to * 16 + i8 * 2 + o2, ti * 16 + c16, ky, kx) & 0xFF) << (c16 * 8)
                        word |= row << (o2 * 128)
                    lines.append("%064x" % word)
    return lines

JOB_STATS = []   # compile_report.json 用

def conv_job(name, g0, g1=None, out_base=None, out_alias=None):
    cur_job[0] = len(jobs)
    c = CONVS[name]
    b0, t0, H, W, C0 = regions[g0]
    if g1 is not None:
        b1, t1, _, _, C1 = regions[g1]
    else:
        b1, t1, C1 = 0, 0, 0
    assert c["C"] == C0 + C1, (name, c["C"], C0, C1)
    assert g1 is None or t0 * 16 == C0, (name, "2 区输入时 g0 必须整 tile")
    k, s, pad = c["k"], c["s"], c["pad"]
    Ho, Wo = (H + 2 * pad - k) // s + 1, (W + 2 * pad - k) // s + 1
    wl = pack_w(c)
    wb = W_BASE + w_off[0]
    w_lines.extend(wl)
    w_off[0] += len(wl)
    jid = len(jobs)
    sc = ["%08x" % (m & 0xFFFFFFFF) for m in c["multM"][0]] + ["%08x" % 0] * (1024 - c["O"])
    if len(c["groups"]) > 1:
        sc += ["%08x" % (m & 0xFFFFFFFF) for m in c["multM"][1]] + ["%08x" % 0] * (1024 - c["O"])
    else:
        sc += ["%08x" % 0] * 1024
    sc += ["%08x" % (b & 0xFFFFFFFF) for b in c["bias"]] + ["%08x" % 0] * (1024 - c["O"])
    assert len(sc) == 3072
    with open(os.path.join(NET, "sc_%04d.hex" % jid), "w") as f:
        f.write("\n".join(sc) + "\n")
    if out_base is None:
        alloc(out_alias or name, c["O"], Ho, Wo)
        ob = regions[out_alias or name][0]
    else:
        alloc_at(out_alias or name, out_base, c["O"], Ho, Wo)
        ob = out_base
    jobs.append(dict(mode=0, act=c["act"], bits=c["bits"], k=k, s=s, pad=pad,
                     H=H, W=W, Ho=Ho, Wo=Wo, cit=(c["C"] + 15) // 16,
                     cot=(c["O"] + 15) // 16,
                     split=t0, shM0=c["groups"][0]["shiftM"],
                     shM1=c["groups"][1]["shiftM"] if len(c["groups"]) > 1 else 0,
                     multY=c["multY"], shY=c["shiftY"], tiles=0,
                     in0=b0, in1=b1, wb=wb, out=ob, sc=jid,
                     multA=0, shA=0, multB=0, shB=0, aux=0))
    it, ot = (c["C"] + 15) // 16, (c["O"] + 15) // 16
    padded = it * 16 * ot * 16 * k * k * Ho * Wo
    w_bytes = c["O"] * c["C"] * k * k
    JOB_STATS.append(dict(jid=jid, mode=0, name=name, C=c["C"], O=c["O"], k=k, s=s,
                          Ho=Ho, Wo=Wo, macs=c["O"] * c["C"] * k * k * Ho * Wo,
                          padded_macs=padded, beats=padded // 256,
                          w_bytes=w_bytes, wbuf_multi_pass=bool(w_bytes > 512 * 1024),
                          isa=dict(k_ok=k in (1, 3), s_ok=s in (1, 2),
                                   cin16=(c["C"] % 16 == 0) or name == "model.0",
                                   cout16=(c["O"] % 16 == 0) or c["O"] in (4, 80),
                                   groups_le2=len(c["groups"]) <= 2)))
    return out_alias or name

def add_job(name, a, b):
    cur_job[0] = len(jobs)
    ar = ADDS[name]
    ba, ta, H, W, C = regions[a]
    bb, tb, _, _, _ = regions[b]
    assert ta == tb, (name, ta, tb)
    alloc(name, C, H, W)
    jobs.append(dict(mode=1, act=0, bits=ar["bits"], k=0, s=0, pad=0, H=H, W=W,
                     Ho=H, Wo=W, cit=0, cot=0, split=0, shM0=0, shM1=0, shY=0,
                     multY=0, tiles=ta, in0=ba, in1=bb, wb=0,
                     out=regions[name][0], sc=0, multA=ar["multA"], shA=ar["shiftA"],
                     multB=ar["multB"], shB=ar["shiftB"], aux=0))
    JOB_STATS.append(dict(jid=len(jobs) - 1, mode=1, name=name, C=C, H=H, W=W,
                          macs=0, padded_macs=0, beats=ta * H * W, w_bytes=0))
    return name

def pool_job(name, src, out_base, alias):
    b, t, H, W, C = regions[src]
    alloc_at(alias, out_base, C, H, W, point=False)
    jobs.append(dict(mode=3, act=0, bits=16, k=0, s=0, pad=0, H=H, W=W, Ho=H, Wo=W,
                     cit=0, cot=0, split=0, shM0=0, shM1=0, shY=0, tiles=t,
                     in0=b, in1=0, wb=0, out=out_base, sc=0,
                     multA=0, shA=0, multB=0, shB=0, aux=0))
    JOB_STATS.append(dict(jid=len(jobs) - 1, mode=3, name=name, C=C, H=H, W=W,
                          macs=0, padded_macs=0, beats=t * H * W, w_bytes=0))
    return alias

def ups_job(name, src):
    b, t, H, W, C = regions[src]
    alloc(name, C, 2 * H, 2 * W, point=False)
    jobs.append(dict(mode=2, act=0, bits=16, k=0, s=0, pad=0, H=H, W=W, Ho=2 * H,
                     Wo=2 * W, cit=0, cot=0, split=0, shM0=0, shM1=0, shY=0, tiles=t,
                     in0=b, in1=0, wb=0, out=regions[name][0], sc=0,
                     multA=0, shA=0, multB=0, shB=0, aux=0))
    JOB_STATS.append(dict(jid=len(jobs) - 1, mode=2, name=name, C=C, H=H, W=2 * W,
                          macs=0, padded_macs=0, beats=t * 2 * H * 2 * W, w_bytes=0))
    return name

# ============================================================ 结构函数（REARCH：C3FPGA / SPPF n=1）
def bottleneck(x, p):
    y = conv_job(p + ".cv1", x)
    y = conv_job(p + ".cv2", y)
    return add_job(p + ".add", x, y)

def c3fpga(x, p, g1=None):
    """C3FPGA：cv1 1×1 → m.0 Bottleneck；cv2 1×1 旁路；cat[m,cv2] → cv3 1×1（2 区零拷贝）。"""
    a = conv_job(p + ".cv1", x, g1)
    z = bottleneck(a, p + ".m.0")
    b = conv_job(p + ".cv2", x, g1)
    return conv_job(p + ".cv3", z, b)

def c3fpga_cat(g0, g1, li):
    return c3fpga(g0, "model.%d" % li, g1=g1)

# ============================================================ 组网（96×96，REARCH-v1 序列）
regions["input"] = (INPUT_BASE, 1, 96, 96, 3)
y = conv_job("model.0", "input")
y = conv_job("model.1", y)
x = c3fpga(y, "model.2")
y = conv_job("model.3", x)
x4 = c3fpga(y, "model.4")
y = conv_job("model.5", x4)
x6 = c3fpga(y, "model.6")
y = conv_job("model.7", x6)
x8 = c3fpga(y, "model.8")
# ---- SPPF L9 n=1：cv1/pool 写连续 cat 区 2 个 slab
C9 = CONVS["model.9.cv1"]["O"]
H9, W9 = regions[x8][2], regions[x8][3]
cat9 = ACT_BASE + act_off[0]
tsl = ((C9 + 15) // 16) * H9 * W9
act_off[0] += ((C9 * 2 + 15) // 16) * H9 * W9
y0 = conv_job("model.9.cv1", x8, out_base=cat9)
pool_job("model.9.p1", y0, cat9 + tsl, "model.9.p1r")
regions["cat9"] = (cat9, (C9 * 2 + 15) // 16, H9, W9, C9 * 2)
y9 = conv_job("model.9.cv2", "cat9")
x9 = add_job("model.9.add", x8, y9)
# ---- L10 C3 + 颈部
x10 = c3fpga(x9, "model.10")
u11 = ups_job("ups11", x10)
x13 = c3fpga_cat(u11, x6, 13)
u14 = ups_job("ups14", x13)
x16 = c3fpga_cat(u14, x4, 16)
x17 = conv_job("model.17", x16)
x19 = c3fpga_cat(x17, x13, 19)
x20 = conv_job("model.20", x19)
x22 = c3fpga_cat(x20, x10, 22)
# ---- detect head（one2one，3 尺度 × (box 3 + cls 3)）
for i, f in enumerate([x16, x19, x22]):
    bp = "model.23.one2one_cv2.%d" % i
    t = conv_job(bp + ".0", f)
    t = conv_job(bp + ".1", t)
    t = conv_job(bp + ".2", t)
    cp = "model.23.one2one_cv3.%d" % i
    z = conv_job(cp + ".0", f)
    z = conv_job(cp + ".1", z)
    z = conv_job(cp + ".2", z)

# ============================================================ 校验 vs tb_vectors（C --dump 产物）
bad = 0
for name, _jb, _fl in points:
    b, t, H, W, C = regions[name]
    fn = os.path.join(TBV, name + ".hex")
    if not os.path.exists(fn):
        print("MISS golden:", name); bad += 1; continue
    n = sum(1 for _ in open(fn))
    if n != C * H * W:
        print("SHAPE mismatch %s: golden %d vs plan %dx%dx%d" % (name, n, C, H, W)); bad += 1
have = {nm for nm, _jb, _fl in points}
for fn in os.listdir(TBV):
    if fn.endswith(".hex") and fn != "input.hex" and fn[:-4] not in have:
        print("golden 无对应 job:", fn); bad += 1
print("points: %d, jobs: %d, bad: %d" % (len(points), len(jobs), bad))
print("weights: %d words (%.2f MB), act: %d words (%.2f MB), MEM_WORDS=0x%x"
      % (w_off[0], w_off[0] * 32 / 1e6, act_off[0], act_off[0] * 32 / 1e6,
         ACT_BASE + act_off[0]))
assert bad == 0

# ============================================================ 写出
with open(os.path.join(NET, "mem_weights.hex"), "w") as f:
    f.write("\n".join(w_lines) + "\n")
raw = [int(l.strip(), 16) for l in open(os.path.join(TBV, "input.hex")) if l.strip()]
with open(os.path.join(NET, "mem_input.hex"), "w") as f:
    for yx in range(9216):
        word = 0
        for c in range(3):
            word |= (raw[c * 9216 + yx] & 0xFFFF) << (c * 16)
        f.write("%064x\n" % word)

def pack_job(j):
    g = lambda k: j.get(k, 0)
    w = [0] * 16
    w[0] = (g("mode") << 24) | (g("act") << 16) | (g("bits") << 8) | g("k")
    w[1] = (g("s") << 24) | (g("pad") << 16) | (g("cit") << 8) | g("cot")
    w[2] = (g("split") << 24) | (g("shM0") << 16) | (g("shM1") << 8) | g("shY")
    w[3] = (g("tiles") << 24) | (g("shA") << 16) | (g("shB") << 8)
    w[4] = (g("H") << 16) | g("W")
    w[5] = (g("Ho") << 16) | g("Wo")
    w[6] = g("multY") & 0xFFFFFFFF
    w[7] = g("in0"); w[8] = g("in1"); w[9] = g("wb"); w[10] = g("out")
    w[11] = g("multA") & 0xFFFFFFFF
    w[12] = g("multB") & 0xFFFFFFFF
    w[13] = g("aux")
    w[14] = g("sc")
    return "".join("%08x" % x for x in w)

with open(os.path.join(NET, "prog.hex"), "w") as f:
    for j in jobs:
        f.write(pack_job(j) + "\n")

with open(os.path.join(NET, "points.hex"), "w") as f:
    for name, jb, fl in points:
        b, t, H, W, C = regions[name]
        nm = name.encode("ascii")
        assert len(nm) <= 48
        nm = nm + b"\x00" * (48 - len(nm))
        f.write("%08x%02x%02x%04x%04x%04x%04x%s\n" % (b, fl, t, H, W, C, jb, nm.hex()))

with open(os.path.join(NET, "points_names.txt"), "w") as f:
    for name, jb, fl in points:
        f.write(name + "\n")

with open(os.path.join(NET, "net_params.vh"), "w") as f:
    f.write("`define NJOBS %d\n`define NPTS %d\n`define MEM_WORDS %d\n"
            % (len(jobs), len(points), ACT_BASE + act_off[0]))

# ---- compile_report.json（逐 job 统计 + ISA + tick 预算口径）
tot_mac = sum(j["macs"] for j in JOB_STATS)
tot_padded = sum(j["padded_macs"] for j in JOB_STATS)
isa_bad = [j["name"] + ":" + k for j in JOB_STATS if j["mode"] == 0
           for k, v in j["isa"].items() if not v]
rep = dict(n_jobs=len(jobs), n_points=len(points),
           n_conv=sum(1 for j in JOB_STATS if j["mode"] == 0),
           n_add=sum(1 for j in JOB_STATS if j["mode"] == 1),
           n_ups=sum(1 for j in JOB_STATS if j["mode"] == 2),
           n_pool=sum(1 for j in JOB_STATS if j["mode"] == 3),
           tot_macs=tot_mac, tot_padded_macs=tot_padded, tot_beats=tot_padded // 256,
           weight_words=w_off[0], weight_bytes=w_off[0] * 32,
           act_words=act_off[0], act_bytes=act_off[0] * 32,
           mem_words=ACT_BASE + act_off[0],
           isa_violations=isa_bad,
           wbuf_multi_pass=[j["name"] for j in JOB_STATS if j.get("wbuf_multi_pass")],
           jobs=JOB_STATS)
json.dump(rep, open(os.path.join(EXP, "compile_report.json"), "w"), indent=1)
print("wrote mem_weights(%d) mem_input prog(%d) points(%d) sc files；compile_report.json"
      % (len(w_lines), len(jobs), len(points)))
print("ΣMACs=%.2fM padded=%.2fM beats=%d；ISA 违规 %d；wbuf 多趟 %d 层"
      % (tot_mac / 1e6, tot_padded / 1e6, tot_padded // 256, len(isa_bad),
         len(rep["wbuf_multi_pass"])))
