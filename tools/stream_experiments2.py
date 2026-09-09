# -*- coding: utf-8 -*-
"""
实验3: 相机工作逻辑完整定量标定 (FPGA 设计参数)
1. 曝光 0x10000130 单位标定 + 实测帧率 + 0x10000040 读数对照
2. Leader 时间戳单位
3. 停止行为 (socket 保持打开): 14=0 后流是否停
4. 同端口重启规则: 停后立即 14=1 是否恢复 (socket 不关)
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
PORT = 5010

gvcp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
gvcp.bind((PC_IP, 0))
gvcp.settimeout(1.0)
gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)

_req = [500]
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

def rfloat(ip, a):
    v = rreg(ip, a)
    return struct.unpack(">f", struct.pack(">I", v))[0] if v is not None else None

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

def drain(s):
    s.setblocking(False)
    try:
        while True:
            s.recvfrom(65535)
    except (BlockingIOError, OSError):
        pass
    s.setblocking(True)

def measure(s, secs):
    nl = npay = 0
    t0s = t1s = None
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
                ts = struct.unpack_from(">Q", d, 12)[0]
                if t0s is None:
                    t0s = ts
                t1s = ts
            elif d[4] == 3:
                npay += 1
    tsd = (t1s - t0s) / (nl - 1) if nl > 1 else 0
    return nl, npay, tsd

def main():
    cam_ip = discover()
    print(f"camera = {cam_ip}")
    wreg(cam_ip, 0x0A00, 2)
    pc_int = struct.unpack(">I", socket.inet_aton(PC_IP))[0]
    wreg(cam_ip, 0x0D00, PORT)
    wreg(cam_ip, 0x0D04, 1400)
    wreg(cam_ip, 0x0D18, pc_int)
    wreg(cam_ip, 0x0D08, 0)
    wreg(cam_ip, 0x0938, 15000)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 32 * 1024 * 1024)
    s.bind((PC_IP, PORT))
    s.sendto(b"\x00", (cam_ip, CAM_STREAM_PORT))
    wreg(cam_ip, 0x10000018, 1)
    wreg(cam_ip, 0x10000014, 1)
    time.sleep(0.5)
    drain(s)

    print("\n=== 曝光/帧率标定 (3s/档) ===")
    print(f"{'曝光写值':>10} {'按100ns换算':>12} {'实测fps':>9} {'0x10000040':>11} {'ts差/帧':>10} {'包/帧':>7}")
    for exp in [100000, 50000, 20000, 10000, 5000, 2500]:
        wreg(cam_ip, 0x10000130, exp)
        time.sleep(0.3)
        drain(s)
        nl, npay, tsd = measure(s, 3.0)
        fps = nl / 3.0
        f40 = rfloat(cam_ip, 0x10000040)
        ppf = npay / nl if nl else 0
        print(f"{exp:>10} {exp*0.1:>10.1f}us {fps:>9.1f} {f40:>11.2f} {tsd:>10.0f} {ppf:>7.1f}")

    print("\n=== 停止测试 (socket保持打开) ===")
    wreg(cam_ip, 0x10000130, 20000)  # 恢复到 2ms 曝光
    time.sleep(0.3)
    drain(s)
    nl0, _, _ = measure(s, 1.5)
    print(f"  停止前 1.5s: leader={nl0}")
    st = wreg(cam_ip, 0x10000014, 0)
    print(f"  写 0x10000014=0 status=0x{st:04X}  0x100001F0={rreg(cam_ip, 0x100001F0)}  0x10000040={rfloat(cam_ip, 0x10000040)}")
    nl1, npay1, _ = measure(s, 3.0)
    print(f"  停止后 3s: leader={nl1} payload={npay1}  {'流已停 ✓' if nl1 == 0 and npay1 == 0 else '仍在流!'}")

    print("\n=== 同端口立即重启 (socket保持打开) ===")
    wreg(cam_ip, 0x10000018, 1)
    st = wreg(cam_ip, 0x10000014, 1)
    print(f"  写 0x10000014=1 status=0x{st:04X}")
    nl2, npay2, _ = measure(s, 3.0)
    print(f"  重启后 3s: leader={nl2} payload={npay2}  {'同端口重启成功 ✓' if nl2 > 0 else '同端口重启失败 ✗ (需换端口)'}")

    if nl2 > 0:
        wreg(cam_ip, 0x10000014, 0)
        print("  已停止")
    s.close()
    gvcp.close()
    print("\n完成")

if __name__ == "__main__":
    main()
