# -*- coding: utf-8 -*-
"""
海泰 GigE 相机模拟器 (PC 端) — 用于 FPGA 直插 PC 的全链路硬件验证
=================================================================
拓扑: FPGA(192.168.8.10) --直连-- PC(192.168.8.99)

关键设计: **全广播应答** — FPGA 不应答 ARP, PC 无法单播到 192.168.8.10;
           故所有 ACK/推流均以广播发送 (FPGA 的 udp_rxd 不过滤目的 IP/MAC,
           只按目的端口分流, 已实测可收广播包)。
           注: 真相机在 ARP 失败时很可能也退化为广播 ACK — 本模拟器同时
           验证 FPGA 对广播 Discovery ACK 的解析。

流程:
  1. 监听 3956 端口, 收 FPGA 的 DISCOVERY 广播 → 广播回 DISCOVERY ACK (256B)
  2. 收 WRITEREG → 广播回 ACK 0x0083 (12B)
  3. 监听 3959 端口, 收 1 字节激活包 → 开始向 255.255.255.255:5000 推 GVSP 流
  4. 收 READREG 心跳 → 广播回 ACK 0x0081
  5. 持续推流: 640x480 Mono8 灰度渐变测试图, 每帧 leader + N data 包

验证目标: FPGA 状态机走到 RUNNING (gvcp_ready=1), g2d_wr_start 触发, HDMI 出图
"""
import socket
import struct
import threading
import time
import sys
import io

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

PC_IP = "192.168.8.99"
PC_MAC = bytes.fromhex("a0ad9fbf62e3")   # PC 以太网3 真实 MAC (tshark 实测)
FPGA_IP = "192.168.8.10"
FPGA_MAC = bytes.fromhex("1234567890ab")
GVCP_PORT = 3956
ACT_PORT = 3959
FPGA_GVSP_PORT = 5000

# 图像参数 (与 FPGA 工程/真实相机一致)
W, H = 640, 480
PAYLOAD_SIZE = 1400          # 与 FPGA WRITEREG 的 SCPS=1400 对齐
GVSP_HDR = 8
CHUNK = PAYLOAD_SIZE - GVSP_HDR   # 每个 data 包图像字节数

# ---------------- GVCP socket (收广播 Discovery + 收 WRITEREG/READREG) ----------------
gvcp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
gvcp.bind(("0.0.0.0", GVCP_PORT))
gvcp.settimeout(0.5)

# ---------------- 激活包 socket ----------------
act = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
act.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
act.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
act.bind(("0.0.0.0", ACT_PORT))
act.settimeout(0.5)

# ---------------- GVSP 推流 socket ----------------
gvsp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
gvsp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)

streaming = threading.Event()
stats = {"disc": 0, "wr": 0, "rd": 0, "act": 0, "frames": 0}


def make_discovery_ack(req_id: int) -> bytes:
    """按真实相机格式构造 256 字节 DISCOVERY ACK (0x0003)"""
    ack = bytearray(256)
    struct.pack_into(">HHHH", ack, 0, 0x0000, 0x0003, 0x00F8, req_id)
    struct.pack_into(">HH", ack, 8, 1, 2)                    # version 1.2
    struct.pack_into(">I", ack, 12, 0x80000001)              # device mode
    ack[16:18] = bytes([0,0])   # MAC 字段=2字节保留+6字节MAC (真相机实测布局)
    ack[18:24] = PC_MAC   # PC 真实 MAC: FPGA 不学 ARP, 从 ACK 提取 cam_mac
                          # 作为后续 WRITEREG 的目的 MAC
    struct.pack_into(">I", ack, 44, struct.unpack(">I", socket.inet_aton(PC_IP))[0])  # current IP
    ack[52:60] = b"\xff\xff\xff\x00\x00\x00\x00\x00"          # subnet 粗略
    struct.pack_into(">I", ack, 64, struct.unpack(">I", socket.inet_aton("192.168.8.1"))[0])  # gateway
    ack[68:79] = b"ChinaVision"                              # manufacturer
    ack[100:106] = b"GE34GC"                                 # model
    return bytes(ack)


def make_ack(ack_cmd: int, req_id: int, value: int = 1) -> bytes:
    """WRITEREG/READREG ACK (12 字节)"""
    return struct.pack(">HHHHI", 0x0000, ack_cmd, 4, req_id, value)


def make_frame(frame_id: int):
    """生成一帧 640x480 灰度渐变测试图 (带行号条纹便于肉眼校验)"""
    img = bytearray(W * H)
    for y in range(H):
        base = (y * 256) // H
        for x in range(W):
            v = (base + x // 4) & 0xFF
            if y % 64 < 2 or x % 64 < 2:      # 网格线
                v = 0xFF
            img[y * W + x] = v
    return bytes(img)


def stream_worker():
    """激活后持续推 GVSP 流"""
    block_id = 0
    pixfmt = 0x01080009  # Mono8
    while True:
        streaming.wait()
        block_id = (block_id + 1) & 0xFFFF or 1
        img = make_frame(block_id)
        # ---- Leader (ptype=1) ----
        leader = bytearray(GVSP_HDR + 24)
        struct.pack_into(">H", leader, 2, block_id)
        leader[4] = 1                       # ptype = leader
        struct.pack_into(">I", leader, 8, 0)            # reserved
        struct.pack_into(">Q", leader, 12, int(time.time() * 1e6))  # timestamp us
        struct.pack_into(">I", leader, 20, pixfmt)
        struct.pack_into(">I", leader, 24, W)
        struct.pack_into(">I", leader, 28, H)
        gvsp.sendto(bytes(leader), ("255.255.255.255", FPGA_GVSP_PORT))
        # ---- Data (ptype=3, packet_id 1..N) ----
        n = (len(img) + CHUNK - 1) // CHUNK
        for pid in range(1, n + 1):
            pkt = bytearray(GVSP_HDR)
            struct.pack_into(">H", pkt, 2, block_id)
            pkt[4] = 3
            pkt[5:8] = pid.to_bytes(3, "big")
            pkt += img[(pid - 1) * CHUNK: pid * CHUNK]
            gvsp.sendto(bytes(pkt), ("255.255.255.255", FPGA_GVSP_PORT))
        # ---- Trailer (ptype=2) — 帧尾包, 触发 FPGA 侧 frame_done/bank 切换 ----
        # 缺了它采集侧永远到不了 S_DONE, rd_disable/frame_ready 锁死, 显示全黑
        trailer = bytearray(GVSP_HDR + 8)
        struct.pack_into(">H", trailer, 2, block_id)
        trailer[4] = 2
        trailer[5:8] = (n + 1).to_bytes(3, "big")
        gvsp.sendto(bytes(trailer), ("255.255.255.255", FPGA_GVSP_PORT))
        stats["frames"] += 1
        if stats["frames"] % 10 == 0:
            print(f"  [GVSP] 已推 {stats['frames']} 帧 (block_id={block_id}, {n} data 包/帧)")
        time.sleep(0.033)   # ~30fps


def main():
    print("=" * 60)
    print("海泰相机模拟器 — 等待 FPGA 直连 ...")
    print(f"PC={PC_IP} (MAC {PC_MAC.hex(':')})  GVCP={GVCP_PORT}  ACT={ACT_PORT}  推流目标={FPGA_IP}:{FPGA_GVSP_PORT}")
    print("!! 模式: 全广播应答 (无需静态 ARP / 管理员权限)")
    print("=" * 60)

    th = threading.Thread(target=stream_worker, daemon=True)
    th.start()

    import select as _select
    while True:
        # select 同时监听两个 socket — 串行轮询的 0.5s 超时曾导致 ACK 迟到 1s,
        # 超过 FPGA 的 200ms CMD_TIMEOUT (教训: 应答必须 ms 级)
        r, _, _ = _select.select([gvcp, act], [], [], 0.5)
        for s in r:
            try:
                data, addr = s.recvfrom(4096)
            except OSError:
                continue
            if s is gvcp and len(data) >= 8:
                key, flags, cmd_id, length, req_id = struct.unpack_from(">BBHHH", data, 0)
                if cmd_id == 0x0002:
                    stats["disc"] += 1
                    print(f"[DISCOVERY] 来自 {addr} req_id={req_id} flags=0x{flags:02x} → 回 ACK (本机 {PC_IP})", flush=True)
                    gvcp.sendto(make_discovery_ack(req_id), ("255.255.255.255", 1234))
                elif cmd_id == 0x0082 and length >= 8:
                    reg, val = struct.unpack_from(">II", data, 8)
                    stats["wr"] += 1
                    print(f"[WRITEREG #{stats['wr']}] 0x{reg:08X} = 0x{val:08X} req_id={req_id} → ACK", flush=True)
                    gvcp.sendto(make_ack(0x0083, req_id), ("255.255.255.255", 1234))
                elif cmd_id == 0x0080 and length >= 4:
                    (reg,) = struct.unpack_from(">I", data, 8)
                    stats["rd"] += 1
                    print(f"[READREG 心跳] 0x{reg:08X} req_id={req_id} → ACK", flush=True)
                    gvcp.sendto(make_ack(0x0081, req_id, 2), ("255.255.255.255", 1234))
                else:
                    print(f"[未知GVCP] cmd=0x{cmd_id:04X} len={length} 来自 {addr}", flush=True)
            elif s is act:
                stats["act"] += 1
                print(f"[激活包] 来自 {addr} {len(data)} 字节 → {'开始' if not streaming.is_set() else '已在'}推流!", flush=True)
                streaming.set()


if __name__ == "__main__":
    import signal
    # 运行时限: 默认 235 秒自动退出 (配合一次性上板测试窗口)
    dur = int(sys.argv[1]) if len(sys.argv) > 1 else 235
    def _alarm(*_):
        print(f"\n[时限到] 统计: {stats}")
        sys.stdout.flush()
        os._exit(0)
    import os
    threading.Timer(dur, _alarm).start()
    try:
        main()
    except KeyboardInterrupt:
        print(f"\n统计: {stats}")
