# -*- coding: utf-8 -*-
"""
单帧抓取: 打开相机 -> 抓一帧完整图像 -> 保存 RAW/灰度PNG/彩色PNG -> 停流
全程按实测协议 (见 GigE_Vision_Debug_Summary.md 第十三节)
"""
import socket
import struct
import select
import time
import sys
import io

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

PC_IP = None  # 自动检测 192.168.8.x 网卡（DHCP 会变，勿硬编码）
BROADCAST = "255.255.255.255"
GVCP_PORT = 3956
CAM_STREAM_PORT = 3959
LISTEN_PORT = 5021          # 新端口, 避开楔死的老端口
EXPOSURE = 100000           # 100ns 单位 -> 10ms（室内正常光照，帧率优先）
TIMEOUT = 5.0

OUT_DIR = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work"

# 自动检测本机 192.168.8.x 地址
if PC_IP is None:
    import subprocess as _sp
    _out = _sp.run(["ipconfig"], capture_output=True, text=True).stdout
    import re as _re
    _m = _re.findall(r"IPv4[^\d]*(\d+\.\d+\.\d+\.\d+)", _out)
    PC_IP = next(ip for ip in _m if ip.startswith("192.168.8."))
    print(f"PC_IP auto = {PC_IP}")

gvcp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
gvcp.bind((PC_IP, 0))
gvcp.settimeout(1.0)
gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)

_req = [900]
def nxt():
    _req[0] += 1
    return _req[0]

def cmd(cmd_id, payload=b"", flags=0x01, dest=None, retries=3):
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

def discover():
    gvcp.sendto(struct.pack(">BBHHH", 0x42, 0x11, 0x0002, 0, 0xFFFF), (BROADCAST, GVCP_PORT))
    t0 = time.time()
    while time.time() - t0 < 3:
        try:
            resp, addr = gvcp.recvfrom(4096)
        except socket.timeout:
            break
        if len(resp) >= 48 and struct.unpack_from(">H", resp, 2)[0] == 0x0003:
            return ".".join(str(b) for b in resp[44:48])
    return None

def main():
    t_start = time.time()
    print("[1/6] Discovery ...")
    cam_ip = discover()
    if not cam_ip:
        print("  相机无响应!")
        return
    print(f"  相机: {cam_ip}")

    print("[2/6] CCP + 流通道配置 ...")
    assert wreg(cam_ip, 0x0A00, 2) == 0
    pc_int = struct.unpack(">I", socket.inet_aton(PC_IP))[0]
    for a, v in [(0x0D00, LISTEN_PORT), (0x0D04, 1400), (0x0D18, pc_int), (0x0D08, 0), (0x0938, 15000)]:
        assert wreg(cam_ip, a, v) == 0, f"write 0x{a:X} failed"

    gvsp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    gvsp.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    gvsp.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 8 * 1024 * 1024)
    gvsp.bind((PC_IP, LISTEN_PORT))

    print("[3/6] 激活流通道 + 触发 ...")
    gvsp.sendto(b"\x00", (cam_ip, CAM_STREAM_PORT))
    assert wreg(cam_ip, 0x10000018, 1) == 0
    assert wreg(cam_ip, 0x10000130, EXPOSURE) == 0   # 曝光 10ms
    assert wreg(cam_ip, 0x10000014, 1) == 0          # 触发!

    print("[4/6] 等待第一个完整帧 ...")
    frames = {}       # block_id -> {pid: payload}
    leader_info = {}
    t_end = time.time() + TIMEOUT
    got = None
    while time.time() < t_end and got is None:
        r, _, _ = select.select([gvsp], [], [], 0.5)
        if not r:
            continue
        d, addr = gvsp.recvfrom(65535)
        if len(d) < 8:
            continue
        bid = struct.unpack_from(">H", d, 2)[0]
        ptype = d[4]
        if ptype == 1:
            frames.setdefault(bid, {})
            leader_info[bid] = (struct.unpack_from(">Q", d, 12)[0],
                                struct.unpack_from(">I", d, 20)[0])
        elif ptype == 3:
            pid = int.from_bytes(d[5:8], "big")
            frames.setdefault(bid, {})[pid] = d[8:]
            pids = frames[bid]
            total = sum(len(x) for x in pids.values())
            if total >= 307200 and sorted(pids) == list(range(1, len(pids) + 1)):
                got = bid
    if got is None:
        print("  超时未收到完整帧!")
        wreg(cam_ip, 0x10000014, 0)
        return
    ts, pixfmt = leader_info.get(got, (0, 0))
    img = b"".join(frames[got][i] for i in range(1, len(frames[got]) + 1))
    print(f"  帧 block_id={got}: {len(img)} 字节, {len(frames[got])} 个数据包, "
          f"timestamp={ts}us, pixel_format=0x{pixfmt:08X}")

    print("[5/6] 保存文件 ...")
    raw_path = OUT_DIR + r"\frame_single.raw"
    with open(raw_path, "wb") as f:
        f.write(img[:307200])
    import numpy as np
    from PIL import Image
    a = np.frombuffer(img[:307200], dtype=np.uint8).reshape(480, 640)
    Image.fromarray(a, "L").save(OUT_DIR + r"\frame_single_gray.png")
    # BayerRG8 盒式去马赛克 -> 彩色
    R = a[0::2, 0::2]
    G = (a[0::2, 1::2].astype(np.uint16) + a[1::2, 0::2]) // 2
    B = a[1::2, 1::2]
    rgb = np.stack([R, G.astype(np.uint8), B], -1)
    Image.fromarray(rgb).resize((640, 480), Image.NEAREST).save(OUT_DIR + r"\frame_single_color.png")
    mean = float(a.mean())
    print(f"  灰度均值={mean:.1f} min={a.min()} max={a.max()}")
    print(f"  frame_single.raw / frame_single_gray.png / frame_single_color.png")

    print("[6/6] 停止采集 ...")
    wreg(cam_ip, 0x10000014, 0)
    time.sleep(0.2)
    # 排空在途包
    gvsp.setblocking(False)
    try:
        while True:
            gvsp.recvfrom(65535)
    except (BlockingIOError, OSError):
        pass
    gvsp.close()
    gvcp.close()
    print(f"完成, 总耗时 {time.time() - t_start:.1f}s")

if __name__ == "__main__":
    main()
