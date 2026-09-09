# -*- coding: utf-8 -*-
"""
恢复实验: 相机流引擎楔死后的恢复路径探索
阶段A: 0x10000014=0 + 0x10000018=0 完全复位 -> 全量重配 -> 重新触发
阶段B: A + 复刻客户端私有命令 F004(0x02)/F006(0x02,0xF0039) 和 F004(0x55)/F006(0x55,0x71)
每阶段后监听 4s 验证 GVSP 是否恢复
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
LISTEN_PORT = 5000

gvcp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
gvcp.bind((PC_IP, 0))
gvcp.settimeout(1.0)
gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)

_req = [300]
def nxt():
    _req[0] += 1
    return _req[0]

def gvcp_raw(pkt, dest, rid, timeout=1.0):
    gvcp.sendto(pkt, (dest, GVCP_PORT))
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            resp, _ = gvcp.recvfrom(4096)
        except socket.timeout:
            return None
        if len(resp) >= 8 and struct.unpack_from(">H", resp, 6)[0] == rid:
            st = struct.unpack_from(">H", resp, 0)[0]
            plen = struct.unpack_from(">H", resp, 4)[0]
            return (st, resp[8:8 + plen])
    return None

def cmd(cmd_id, payload=b"", flags=0x01, dest=None, retries=2):
    rid = nxt()
    pkt = struct.pack(">BBHHH", 0x42, flags, cmd_id, len(payload), rid) + payload
    for _ in range(retries):
        r = gvcp_raw(pkt, dest, rid)
        if r is not None:
            return r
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

def listen(s, secs):
    n_leader = n_payload = 0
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
                n_leader += 1
            elif d[4] == 3:
                n_payload += 1
    return n_leader, n_payload

def config_and_trigger(cam_ip, gvsp, with_fcmds=False):
    pc_int = struct.unpack(">I", socket.inet_aton(PC_IP))[0]
    if with_fcmds:
        st, _ = cmd(0xF004, struct.pack(">I", 2), dest=cam_ip)
        print(f"    F004(0x02) status=0x{st:04X}")
        st, _ = cmd(0xF006, struct.pack(">II", 2, 0x000F0039), dest=cam_ip)
        print(f"    F006(0x02,0xF0039) status=0x{st:04X}")
    wreg(cam_ip, 0x0D00, LISTEN_PORT)
    wreg(cam_ip, 0x0D04, 1400)
    wreg(cam_ip, 0x0D18, pc_int)
    wreg(cam_ip, 0x0D08, 0)
    wreg(cam_ip, 0x0938, 15000)
    if with_fcmds:
        st, _ = cmd(0xF004, struct.pack(">I", 0x55), dest=cam_ip)
        print(f"    F004(0x55) status=0x{st:04X}")
        st, _ = cmd(0xF006, struct.pack(">II", 0x55, 0x71), dest=cam_ip)
        print(f"    F006(0x55,0x71) status=0x{st:04X}")
    gvsp.sendto(b"\x00", (cam_ip, CAM_STREAM_PORT))
    wreg(cam_ip, 0x10000018, 1)
    wreg(cam_ip, 0x10000014, 1)
    print("    已触发")

def main():
    cam_ip = discover()
    print(f"camera = {cam_ip}")
    st = wreg(cam_ip, 0x0A00, 2)
    print(f"CCP=2 status=0x{st:04X}")
    v1f0 = rreg(cam_ip, 0x100001F0)
    print(f"0x100001F0 = {v1f0}")

    gvsp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    gvsp.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    gvsp.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 16 * 1024 * 1024)
    gvsp.bind((PC_IP, LISTEN_PORT))

    # ---- 阶段A: 完全复位使能/触发 ----
    print("\n== 阶段A: 0x10000014=0, 0x10000018=0 复位, 等1s, 重配重触发 ==")
    s1 = wreg(cam_ip, 0x10000014, 0)
    s2 = wreg(cam_ip, 0x10000018, 0)
    print(f"  14=0 status=0x{s1:04X}  18=0 status=0x{s2:04X}  0x100001F0={rreg(cam_ip, 0x100001F0)}")
    time.sleep(1.0)
    config_and_trigger(cam_ip, gvsp, with_fcmds=False)
    nl, npay = listen(gvsp, 4.0)
    print(f"  监听4s: leader={nl} payload={npay}  {'✓ 恢复!' if nl > 0 else '✗ 仍无流'}")

    if nl == 0:
        # ---- 阶段B: 复位 + 私有命令 ----
        print("\n== 阶段B: 复位 + 复刻客户端 F004/F006 私有命令 ==")
        s1 = wreg(cam_ip, 0x10000014, 0)
        s2 = wreg(cam_ip, 0x10000018, 0)
        print(f"  14=0 status=0x{s1:04X}  18=0 status=0x{s2:04X}")
        time.sleep(1.0)
        config_and_trigger(cam_ip, gvsp, with_fcmds=True)
        nl, npay = listen(gvsp, 4.0)
        print(f"  监听4s: leader={nl} payload={npay}  {'✓ 恢复!' if nl > 0 else '✗ 仍无流'}")

    if nl == 0:
        print("\n== 两阶段均失败。建议: 等待20s(心跳超时)后重试, 或断电重启相机 ==")
    else:
        # 成功则清理停止
        wreg(cam_ip, 0x10000014, 0)
        wreg(cam_ip, 0x10000018, 0)
        print("\n已停止 (14=0, 18=0)")

    gvsp.close()
    gvcp.close()

if __name__ == "__main__":
    main()
