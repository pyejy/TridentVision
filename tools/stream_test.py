# -*- coding: utf-8 -*-
"""
海泰 HT-GE34GC-T1-C 最小取流验证脚本
按 wireshark_pca.pcapng 抓包还原的客户端真实序列:
  Discovery -> CCP -> SCP(0x0D00)/SCPS/SCDA/SCPD -> 激活3959 -> 0x10000018=1 -> 0x10000014=1
然后监听 GVSP, 统计包结构, 停止采集。
所有写入地址均来自抓包 ground truth, 不触碰任何未知寄存器。
"""
import socket
import struct
import select
import time
import sys
import io
from collections import Counter

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

PC_IP = "192.168.8.110"
BROADCAST = "255.255.255.255"
GVCP_PORT = 3956
CAM_STREAM_PORT = 3959      # 相机 GVSP 源端口 (抓包确认)
LISTEN_PORT = 5000          # 本地 GVSP 监听端口 (= 写入 0x0D00 的 SCP)
SCPS = 1400                 # 流包大小 (稳妥值; 客户端用 8000 巨型帧)
LISTEN_SECS = 10.0

gvcp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
gvcp.bind((PC_IP, 0))
gvcp.settimeout(1.0)
gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)

_req = [100]
def nxt():
    _req[0] += 1
    return _req[0]

def gvcp_cmd(cmd, payload=b"", flags=0x01, rid=None, expect_ack=True, dest=None, retries=3):
    """海泰 GVCP 请求: (0x42, flags, cmd, len, id) + payload; 响应: status,cmd,len,id 无前缀"""
    rid = nxt() if rid is None else rid
    pkt = struct.pack(">BBHHH", 0x42, flags, cmd, len(payload), rid) + payload
    for attempt in range(retries):
        gvcp.sendto(pkt, (dest, GVCP_PORT))
        if not expect_ack:
            return (0, b"")
        t0 = time.time()
        while time.time() - t0 < 1.0:
            try:
                resp, addr = gvcp.recvfrom(4096)
            except socket.timeout:
                break
            if len(resp) < 8:
                continue
            status, rcmd, plen, rrid = struct.unpack_from(">HHHH", resp, 0)
            if rrid == rid:
                return (status, resp[8:8 + plen])
        if attempt < retries - 1:
            print(f"    (retry {attempt + 1} cmd=0x{cmd:04X})")
    raise TimeoutError(f"GVCP cmd 0x{cmd:04X} no ACK")

def wreg(ip, addr, val):
    st, _ = gvcp_cmd(0x0082, struct.pack(">II", addr, val), dest=ip)
    return st

def rreg(ip, addr):
    st, pl = gvcp_cmd(0x0080, struct.pack(">I", addr), dest=ip)
    if st == 0 and len(pl) >= 4:
        return struct.unpack(">I", pl[:4])[0]
    return None

def main():
    # ---- 1. Discovery (客户端格式: flags 0x42,0x11, id=0xFFFF) ----
    print("== 1. Discovery ==")
    disc = struct.pack(">BBHHH", 0x42, 0x11, 0x0002, 0, 0xFFFF)
    gvcp.sendto(disc, (BROADCAST, GVCP_PORT))
    cam_ip = None
    t0 = time.time()
    while time.time() - t0 < 3:
        try:
            resp, addr = gvcp.recvfrom(4096)
        except socket.timeout:
            break
        if len(resp) >= 48:
            status, rcmd, plen, rrid = struct.unpack_from(">HHHH", resp, 0)
            if rcmd == 0x0003:
                cam_ip = ".".join(str(b) for b in resp[44:48])
                mac = ":".join(f"{b:02X}" for b in resp[8 + 2:8 + 8])
                print(f"  camera_ip={cam_ip}  (from {addr[0]})")
                break
    if not cam_ip:
        print("  !! Discovery 无响应, 退出")
        return

    # ---- 2. CCP ----
    print("== 2. CCP 0x0A00 = 2 ==")
    st = wreg(cam_ip, 0x0A00, 2)
    print(f"  status=0x{st:04X}")
    v = rreg(cam_ip, 0x0A00)
    print(f"  readback CCP = {v}")

    # ---- 3. 流通道配置 ----
    print(f"== 3. 流通道: SCP(0x0D00)={LISTEN_PORT}, SCPS(0x0D04)={SCPS}, SCDA(0x0D18)={PC_IP}, SCPD(0x0D08)=0 ==")
    pc_ip_int = struct.unpack(">I", socket.inet_aton(PC_IP))[0]
    for addr, val, name in [
        (0x0D00, LISTEN_PORT, "SCP"), (0x0D04, SCPS, "SCPS"),
        (0x0D18, pc_ip_int, "SCDA"), (0x0D08, 0, "SCPD"),
        (0x0938, 15000, "Heartbeat"),
    ]:
        st = wreg(cam_ip, addr, val)
        rb = rreg(cam_ip, addr)
        print(f"  {name} @0x{addr:04X} write status=0x{st:04X} readback={rb if rb is None else hex(rb)}")

    # ---- 4. 激活流通道: 从监听端口发 1 字节到 相机:3959 ----
    print(f"== 4. 激活: {PC_IP}:{LISTEN_PORT} -> {cam_ip}:{CAM_STREAM_PORT} 1字节 ==")
    gvsp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    gvsp.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    gvsp.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 8 * 1024 * 1024)
    gvsp.bind((PC_IP, LISTEN_PORT))
    gvsp.sendto(b"\x00", (cam_ip, CAM_STREAM_PORT))
    print("  done")

    # ---- 5. 触发采集 ----
    print("== 5. 使能 0x10000018=1, 触发 0x10000014=1 ==")
    st = wreg(cam_ip, 0x10000018, 1)
    print(f"  write 0x10000018=1 status=0x{st:04X}")
    st = wreg(cam_ip, 0x10000014, 1)
    print(f"  write 0x10000014=1 status=0x{st:04X}")
    v = rreg(cam_ip, 0x100001F0)
    print(f"  0x100001F0 (采集状态) = {v}")
    v = rreg(cam_ip, 0x10000040)
    if v is not None:
        print(f"  0x10000040 (帧率float) = {struct.unpack('>f', struct.pack('>I', v))[0]:.2f}")

    # ---- 6. 监听 GVSP ----
    print(f"== 6. 监听 {LISTEN_SECS}s GVSP (端口 {LISTEN_PORT}) ==")
    packets = []
    sizes = Counter()
    srcs = Counter()
    t_end = time.time() + LISTEN_SECS
    first_log = 0
    while time.time() < t_end:
        r, _, _ = select.select([gvsp], [], [], 0.5)
        if not r:
            continue
        try:
            data, addr = gvsp.recvfrom(65535)
        except OSError:
            continue
        packets.append(data)
        sizes[len(data)] += 1
        srcs[addr] += 1
        if first_log < 5:
            print(f"  pkt#{len(packets)} from {addr} len={len(data)} head={data[:16].hex()}")
            first_log += 1
    print(f"  总包数: {len(packets)}")
    print(f"  来源: {dict(srcs)}")
    print(f"  尺寸分布 top10: {sizes.most_common(10)}")
    if packets:
        with open(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\gvsp_raw.bin", "wb") as f:
            for p in packets:
                f.write(struct.pack(">I", len(p)))
                f.write(p)
        print("  已保存 gvsp_raw.bin")

    # ---- 7. 停止 ----
    print("== 7. 停止采集 0x10000014=0 ==")
    try:
        st = wreg(cam_ip, 0x10000014, 0)
        print(f"  status=0x{st:04X}")
        v = rreg(cam_ip, 0x100001F0)
        print(f"  0x100001F0 = {v}")
    except Exception as e:
        print(f"  stop failed: {e}")

    gvsp.close()
    gvcp.close()
    print("== 完成 ==")

if __name__ == "__main__":
    main()
