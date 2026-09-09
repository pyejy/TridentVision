# -*- coding: utf-8 -*-
"""
解析 gvsp_raw.bin (stream_test.py 抓取的 GVSP 包流)
- 解析包头: [0:2]保留 [2:4]block_id [4]类型(1=Leader,2=Trailer,3=Payload) [5:8]packet_id(u24)
- 校验每帧包完整性, 统计丢包/丢帧
- 拼帧 -> captured_frame.raw + captured_frame.png
"""
import struct
import sys
import io
from collections import defaultdict

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

RAW = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\gvsp_raw.bin"
OUT_RAW = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\captured_frame.raw"
OUT_PNG = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\captured_frame.png"

pkts = []
with open(RAW, "rb") as f:
    while True:
        hdr = f.read(4)
        if len(hdr) < 4:
            break
        (n,) = struct.unpack(">I", hdr)
        p = f.read(n)
        if len(p) < n:
            break
        pkts.append(p)

print(f"总包数: {len(pkts)}")

frames = defaultdict(dict)   # block_id -> {packet_id: payload}
leaders = {}
trailers = {}
type_names = {1: "Leader", 2: "Trailer", 3: "Payload"}
tcount = defaultdict(int)

for p in pkts:
    if len(p) < 8:
        continue
    block_id = struct.unpack_from(">H", p, 2)[0]
    ptype = p[4]
    pid = int.from_bytes(p[5:8], "big")
    tcount[ptype] += 1
    if ptype == 1:
        leaders[block_id] = p
    elif ptype == 2:
        trailers[block_id] = p
    elif ptype == 3:
        frames[block_id][pid] = p[8:]

print(f"类型统计: {dict(tcount)} (1=Leader 2=Trailer 3=Payload)")

# ---- Leader 字段解析 (取第一个) ----
if leaders:
    bid0 = sorted(leaders)[0]
    L = leaders[bid0]
    print(f"\n=== Leader (block_id={bid0}, len={len(L)}) ===")
    print(f"  raw: {L.hex()}")
    payload_type = struct.unpack_from(">H", L, 10)[0]
    ts = struct.unpack_from(">Q", L, 12)[0]
    pixfmt = struct.unpack_from(">I", L, 20)[0]
    sx, sy = struct.unpack_from(">II", L, 24)
    ox, oy = struct.unpack_from(">II", L, 32)
    xpad, ypad = struct.unpack_from(">HH", L, 40)
    print(f"  payload_type=0x{payload_type:04X} timestamp={ts}")
    print(f"  pixel_format=0x{pixfmt:08X}  (Mono8=0x01080001)")
    print(f"  size_x={sx} size_y={sy} offset=({ox},{oy}) pad=({xpad},{ypad})")
else:
    bid0 = None
    sx = sy = 640

# ---- Trailer 字段 ----
if trailers:
    T = trailers[sorted(trailers)[0]]
    print(f"\n=== Trailer (len={len(T)}) ===")
    print(f"  raw: {T.hex()}")
    # 标准 trailer: [8:10]reserved [10:12]payload_type [12:14]size_y? (老版本)
    if len(T) >= 16:
        print(f"  [8:16]={T[8:16].hex()}  payload_type=0x{struct.unpack_from('>H', T, 10)[0]:04X}")

# ---- 帧完整性统计 ----
print("\n=== 帧完整性 ===")
bids = sorted(set(leaders) | set(frames))
print(f"出现 block_id: {bids[0]}..{bids[-1]} 共 {len(bids)} 个")
expected = sx * sy
complete = 0
bad = []
for bid in bids:
    pids = frames.get(bid, {})
    total = sum(len(v) for v in pids.values())
    npid = len(pids)
    seq_ok = sorted(pids) == list(range(1, npid + 1))
    if total == expected and seq_ok and bid in leaders and bid in trailers:
        complete += 1
    else:
        bad.append((bid, npid, total, seq_ok, bid in leaders, bid in trailers))
print(f"完整帧: {complete}/{len(bids)}  (期望字节={expected})")
for b in bad[:10]:
    print(f"  异常帧 bid={b[0]}: 包数={b[1]} 字节={b[2]} 序号连续={b[3]} leader={b[4]} trailer={b[5]}")

# block_id 连续性 (丢帧检测)
gaps = [b for a, b in zip(bids, bids[1:]) if b - a != 1]
print(f"block_id 跳号次数: {len(gaps)}")

# ---- 拼一个完整帧 ----
good = None
for bid in bids:
    pids = frames.get(bid, {})
    if sum(len(v) for v in pids.values()) == expected and sorted(pids) == list(range(1, len(pids) + 1)):
        good = bid
        break
if good is not None:
    img = b"".join(frames[good][i] for i in range(1, len(frames[good]) + 1))
    with open(OUT_RAW, "wb") as f:
        f.write(img)
    print(f"\n已拼帧 bid={good}: {len(img)} 字节 -> captured_frame.raw")
    try:
        from PIL import Image
        im = Image.frombytes("L", (sx, sy), img)
        im.save(OUT_PNG)
        px = list(im.getdata())
        mn, mx = min(px), max(px)
        mean = sum(px) / len(px)
        print(f"PNG 已保存. 像素统计: min={mn} max={mx} mean={mean:.1f}")
    except Exception as e:
        print(f"PNG 保存失败: {e}")
else:
    print("\n未找到完整帧!")

# ---- 接收帧率 ----
if len(bids) > 1:
    print(f"\n接收帧数={len(bids)} (10s窗口) -> ~{len(bids)/10:.1f} fps")
