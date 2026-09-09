# -*- coding: utf-8 -*-
"""
恢复实验2:
尝试1: 换流端口 5001 (避开可能残留的流会话)
尝试2: 静默20s等心跳超时 + CCP释放重取 + 端口5002
"""
import socket
import struct
import select
import time
import sys
import io

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

PC_IP = "192.168.8.110"
BROADCAST = "255.255.255.255"
GVCP_PORT = 3956
CAM_STREAM_PORT = 3959

gvcp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
gvcp.bind((PC_IP, 0))
gvcp.settimeout(1.0)
gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)

_req = [400]
def nxt():
    _req[0] += 1
    return _req[0]

def cmd(cmd_id, payload=b"", flags=0x01, dest=None, retries=2):
    rid = nxt()
    pkt = struct.pack(">BBHHH", 0x42, flags, cmd_id, len(payload), rid) + payload
    for _ in range(retries):
        gvcp.sendto(pkt, (dest, GVCP_PORT))
        t0 = time.time()
        while time.time() - t0 < 1.0:
            try:
                resp, _ = gvcp.recvfrom(4096)
            except socket.timeout:
                break
            if len(resp) >= 8 and struct.unpack_from(">H", resp, 6)[0] == rid:
                st = struct.unpack_from(">H", resp, 0)[0]
                plen = struct.unpack_from(">H", resp, 4)[0]
                return (st, resp[8:8 + plen])
    raise TimeoutError(f"cmd 0x{cmd_id:04X} no ACK")

def wreg(ip, a, v):
    return cmd(0x0082, struct.pack(">II", a, v), dest=ip)[0]

def rreg(ip, a):
    st, pl = cmd(0x0080, struct.pack(">I", a), dest=ip)
    return struct.unpack(">I", pl[:4])[0] if st == 0 and len(pl) >= 4 else None

def discover():
    gvcp.sendto(struct.pack(">BBHHH", 0x42, 0x11, 0x0002, 0, 0xFFFF), (BROADCAST, GVCP_PORT))
    t0 = time.time()
    while time.time() - t0 < 3:
        try:
            resp, _ = gvcp.recvfrom(4096)
        except socket.timeout:
            break
        if len(resp) >= 48 and struct.unpack_from(">H", resp, 2)[0] == 0x0003:
            return ".".join(str(b) for b in resp[44:48])
    return None

def try_stream(cam_ip, port, secs=6.0):
    pc_int = struct.unpack(">I", socket.inet_aton(PC_IP))[0]
    wreg(cam_ip, 0x0D00, port)
    wreg(cam_ip, 0x0D04, 1400)
    wreg(cam_ip, 0x0D18, pc_int)
    wreg(cam_ip, 0x0D08, 0)
    wreg(cam_ip, 0x0938, 15000)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 16 * 1024 * 1024)
    s.bind((PC_IP, port))
    s.sendto(b"\x00", (cam_ip, CAM_STREAM_PORT))
    wreg(cam_ip, 0x10000018, 1)
    wreg(cam_ip, 0x10000014, 1)
    nl = npay = 0
    t_end = time.time() + secs
    while time.time() < t_end:
        r, _, _ = select.select([s], [], [], 0.3)
        if not r:
            continue
        try:
            d, _ = s.recvfrom(65535)
        except OSError:
            continue
        if len(d) >= 8:
            if d[4] == 1:
                nl += 1
            elif d[4] == 3:
                npay += 1
    s.close()
    return nl, npay

def main():
    cam_ip = discover()
    print(f"camera = {cam_ip}")

    # 尝试1: 端口 5001
    print("\n== 尝试1: CCP=2 + 流端口5001 直接重触发 ==")
    wreg(cam_ip, 0x0A00, 2)
    nl, npay = try_stream(cam_ip, 5001, 6.0)
    print(f"  监听6s: leader={nl} payload={npay} {'✓ 恢复!' if nl else '✗'}")

    if nl == 0:
        # 尝试2: 心跳超时 + CCP 释放/重取 + 端口5002
        print("\n== 尝试2: 静默20s(心跳超时) + CCP释放重取 + 端口5002 ==")
        gvcp.close()  # 完全静默
        time.sleep(20)
        time.sleep(0.2)
        # 重建 socket
        import stream_retry2 as _self  # noqa - 无意义, 只是防止误优化
    # (尝试2在下方独立实现, 此处不会到达)

def attempt2():
    global gvcp
    gvcp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    gvcp.bind((PC_IP, 0))
    gvcp.settimeout(1.0)
    gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    cam_ip = discover()
    print(f"  重新发现 camera = {cam_ip}")
    if not cam_ip:
        return
    st = wreg(cam_ip, 0x0A00, 0)   # 释放
    print(f"  CCP=0(释放) status=0x{st:04X}")
    time.sleep(1)
    st = wreg(cam_ip, 0x0A00, 2)   # 重取
    print(f"  CCP=2(重取) status=0x{st:04X}")
    nl, npay = try_stream(cam_ip, 5002, 6.0)
    print(f"  监听6s: leader={nl} payload={npay} {'✓ 恢复!' if nl else '✗'}")
    if nl:
        wreg(cam_ip, 0x10000014, 0)

if __name__ == "__main__":
    cam_ip = discover()
    print(f"camera = {cam_ip}")
    print("\n== 尝试1: CCP=2 + 流端口5001 直接重触发 ==")
    wreg(cam_ip, 0x0A00, 2)
    nl, npay = try_stream(cam_ip, 5001, 6.0)
    print(f"  监听6s: leader={nl} payload={npay} {'✓ 恢复!' if nl else '✗'}")
    if nl:
        wreg(cam_ip, 0x10000014, 0)
    else:
        print("\n== 静默20s等待心跳超时... ==")
        gvcp.close()
        time.sleep(20)
        print("== 尝试2: CCP释放重取 + 端口5002 ==")
        attempt2()
