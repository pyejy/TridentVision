# -*- coding: utf-8 -*-
"""verify_rle_rearch.py — 杠杆 E 离线验证：rom_rle.bin 经 engine_rom_dma 解码后的
ROM 终态，必须与 fw 逐字装载（main.c run_job 段1/段2）逐位一致。

模型（对齐 engine_rom_dma.v FSM 语义）：
  DMA_BASE=0；chunk=[hdr=(L<<16)|Z][lit×L]；rom_addr+=Z 后连写 L 字（同地址后写覆盖先写）；
  终止 produced(ΣZ+ΣL)>=RN（RN=2048+cot*16）；流消费正好 NW 字。
fw 语义（main.c）：
  段1：rom[0, n1) <- sc[0, n1)，n1=(split<cit?1024:0)+cot*16（R_ROM_ADDR=rom_base=0 起连写）
  段2：rom[2048, 2048+n2) <- sc[2048, 2048+n2)，n2=cot*16
退出码 0=全过。
"""
import os, struct, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
NET = os.path.join(ROOT, "training", "export", "sim_net")
ASSETS = os.path.join(ROOT, "stage3", "assets")
NJOBS, N_CONV = 85, 72

jobs = []
with open(os.path.join(NET, "prog.hex")) as f:
    for line in f:
        line = line.strip()
        if line:
            jobs.append(struct.unpack(">16I", bytes.fromhex(line)))
assert len(jobs) == NJOBS

blob = open(os.path.join(ASSETS, "rom_blob.bin"), "rb").read()
rle = open(os.path.join(ASSETS, "rom_rle.bin"), "rb").read()
offt = struct.unpack_from("<%dI" % NJOBS, rle, 0)
total_w = len(rle) // 4


def fw_writes(sc, n1, n2):
    rom = {}
    for i in range(n1):                      # 段1（越界部分将被段2覆盖）
        rom[i] = sc[i]
    for i in range(n2):                      # 段2
        rom[2048 + i] = sc[2048 + i]
    return rom


def dma_writes(stream, rn):
    rom = {}
    p = addr = produced = 0
    while p < len(stream) and produced < rn:
        hdr = stream[p]; p += 1
        Z, L = hdr & 0xFFFF, hdr >> 16
        addr += Z; produced += Z
        for _ in range(L):
            rom[addr] = stream[p]; p += 1; addr += 1; produced += 1
    assert produced == rn, (produced, rn)    # 边界应恰好相等（engine_rom_dma S_DONE 判据）
    return rom, p                            # p = 实际消费字数（应 == NW）


nfail = 0
checked = 0
for jid in range(NJOBS):
    w = jobs[jid]
    mode = w[0] >> 24
    if mode != 0:
        assert offt[jid] == 0xFFFFFFFF, (jid, offt[jid])
        continue
    cit = (w[1] >> 8) & 0x7F
    cot = w[1] & 0x7F
    split = (w[2] >> 24) & 0x7F
    n1 = (1024 if split < cit else 0) + cot * 16
    n2 = cot * 16
    rn = 2048 + n2
    # 流切片（偏移表差分 = NW；末 conv job 用文件总长）
    nxt = next((offt[k] for k in range(jid + 1, NJOBS) if offt[k] != 0xFFFFFFFF), total_w)
    stream = struct.unpack_from("<%dI" % (nxt - offt[jid]), rle, offt[jid] * 4)
    sc = struct.unpack_from("<3072I", blob, (jid if jid < N_CONV else None or 0) * 3072 * 4 // 4)
    # rom_blob 按 conv 序紧凑排列：第 c 个 conv job 的段在 c*3072 字
    cidx = sum(1 for k in range(jid) if jobs[k][0] >> 24 == 0)
    sc = struct.unpack_from("<3072I", blob, cidx * 3072 * 4)
    ref = fw_writes(sc, n1, n2)
    got, consumed = dma_writes(stream, rn)
    assert consumed == len(stream), (jid, consumed, len(stream))
    if got != ref:
        diff = [a for a in set(ref) | set(got) if ref.get(a) != got.get(a)]
        print("[FAIL] jid=%d 差 %d 字（首异 addr=%s）" % (jid, len(diff), diff[:5]))
        nfail += 1
    else:
        checked += 1
    # 附带校验：引擎实际消费区（multm[0,min(n1,2048)) + bias[2048,2048+n2)）必在写集内
    for a in list(range(min(n1, 2048))) + [2048 + i for i in range(n2)]:
        assert a in got, (jid, a)

print("verify_rle: %d/%d conv job 逐位一致；流 %d 字（%.1f KB）" %
      (checked, N_CONV, len(rle) // 4 - NJOBS, (len(rle) - NJOBS * 4) / 1024))
if nfail:
    print("FAIL=%d" % nfail); sys.exit(1)
print("ALL PASS —— RLE 流 DMA 解码终态 == fw 逐字装载终态（72/72 conv job）")
