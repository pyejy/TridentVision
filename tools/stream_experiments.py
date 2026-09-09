# -*- coding: utf-8 -*-
"""
实验2: 定量测定相机工作逻辑 (为 FPGA 设计提供参数)
- 曝光寄存器 0x10000130 单位标定: 扫多个值, 实测流帧率
- Leader 时间戳单位标定: 相邻帧 timestamp 差值 vs 实测帧周期
- 停止行为: 0x10000014=0 后流是否停止, 0x100001F0 含义
- BayerRG8 去马赛克验证彩色图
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

_req = [200]
def nxt():
    _req[0] += 1
    return _req[0]

def gvcp_cmd(cmd, payload=b"", flags=0x01, dest=None, retries=3):
    rid = nxt()
    pkt = struct.pack(">BBHHH", 0x42, flags, cmd, len(payload), rid) + payload
    for _ in range(retries):
        gvcp.sendto(pkt, (dest, GVCP_PORT))
        t0 = time.time()
        while time.time() - t0 < 1.0:
            try:
                resp, _ = gvcp.recvfrom(4096)
            except socket.timeout:
                break
            if len(resp) >= 8:
                status, rcmd, plen, rrid = struct.unpack_from(">HHHH", resp, 0)
                if rrid == rid:
                    return (status, resp[8:8 + plen])
    raise TimeoutError(f"cmd 0x{cmd:04X} no ACK")

def wreg(ip, a, v):
    return gvcp_cmd(0x0082, struct.pack(">II", a, v), dest=ip)[0]

def rreg(ip, a):
    st, pl = gvcp_cmd(0x0080, struct.pack(">I", a), dest=ip)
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

def open_stream_sock():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 16 * 1024 * 1024)
    s.bind((PC_IP, LISTEN_PORT))
    return s

def drain(s):
    s.setblocking(False)
    try:
        while True:
            s.recvfrom(65535)
    except (BlockingIOError, OSError):
        pass
    s.setblocking(True)

def measure(s, secs):
    """统计 secs 秒内: leader数(帧), payload包数, 首末leader timestamp, 末帧图像"""
    leaders = 0
    payloads = 0
    ts_first = ts_last = None
    t_end = time.time() + secs
    last_frame_pids = {}
    cur_bid = None
    while time.time() < t_end:
        r, _, _ = select.select([s], [], [], 0.3)
        if not r:
            continue
        try:
            data, _ = s.recvfrom(65535)
        except OSError:
            continue
        if len(data) < 8:
            continue
        bid = struct.unpack_from(">H", data, 2)[0]
        ptype = data[4]
        if ptype == 1:
            leaders += 1
            ts = struct.unpack_from(">Q", data, 12)[0]
            if ts_first is None:
                ts_first = ts
            ts_last = ts
            if cur_bid is not None and cur_bid != bid:
                last_frame_pids = {}
            cur_bid = bid
        elif ptype == 3:
            payloads += 1
            pid = int.from_bytes(data[5:8], "big")
            last_frame_pids[pid] = data[8:]
    return leaders, payloads, ts_first, ts_last, last_frame_pids

def main():
    cam_ip = discover()
    print(f"camera = {cam_ip}")
    wreg(cam_ip, 0x0A00, 2)

    # 当前参数读回
    exp0 = rreg(cam_ip, 0x10000130)
    exp_min = rreg(cam_ip, 0x1000012C)
    gain = rreg(cam_ip, 0x10000138)
    g = struct.unpack(">f", struct.pack(">I", gain))[0] if gain is not None else None
    print(f"当前: 曝光(0x10000130)={exp0} 曝光下限(0x1000012C)={exp_min} 增益={g}")

    # 配流
    pc_int = struct.unpack(">I", socket.inet_aton(PC_IP))[0]
    wreg(cam_ip, 0x0D00, LISTEN_PORT)
    wreg(cam_ip, 0x0D04, 1400)
    wreg(cam_ip, 0x0D18, pc_int)
    wreg(cam_ip, 0x0938, 15000)
    gvsp = open_stream_sock()
    gvsp.sendto(b"\x00", (cam_ip, CAM_STREAM_PORT))
    wreg(cam_ip, 0x10000018, 1)
    wreg(cam_ip, 0x10000014, 1)
    time.sleep(0.3)

    print("\n曝光扫描 (写值 -> 实测):")
    print(f"{'0x10000130':>12} {'读回':>10} {'帧数/4s':>8} {'fps':>8} {'payload包':>9} {'帧周期ms':>9} {'ts差/帧':>12}")
    results = []
    for exp in [exp0, 100000, 50000, 20000, 10000, 5000]:
        wreg(cam_ip, 0x10000130, exp)
        rb = rreg(cam_ip, 0x10000130)
        time.sleep(0.3)
        drain(gvsp)
        n, np_, t0, t1, last = measure(gvsp, 4.0)
        fps = n / 4.0
        period = 1000.0 / fps if fps > 0 else 0
        tsd = (t1 - t0) / (n - 1) if n > 1 and t0 is not None else 0
        print(f"{exp:>12} {rb:>10} {n:>8} {fps:>8.2f} {np_:>9} {period:>9.1f} {tsd:>12.0f}")
        results.append((exp, rb, n, fps, period, tsd, last))

    # 用最后一档的图像做彩色去马赛克
    last = results[-1][6]
    if len(last) >= 226:
        img = b"".join(last[i] for i in range(1, 227))
        print(f"\n末帧字节数={len(img)}")
        try:
            import numpy as np
            from PIL import Image
            a = np.frombuffer(img[:640 * 480], dtype=np.uint8).reshape(480, 640).astype(np.float32)
            # BayerRG8: (0,0)=R (0,1)=G (1,0)=G (1,1)=B —— 双线性插值
            R = np.zeros_like(a); G = np.zeros_like(a); B = np.zeros_like(a)
            R[0::2, 0::2] = a[0::2, 0::2]
            G[0::2, 1::2] = a[0::2, 1::2]; G[1::2, 0::2] = a[1::2, 0::2]
            B[1::2, 1::2] = a[1::2, 1::2]
            k = np.array([[1, 2, 1], [2, 4, 2], [1, 2, 1]], np.float32) / 4.0
            from scipy import ndimage  # 可能没有 scipy
            for ch in (R, G, B):
                ndimage.convolve(ch, k, output=ch, mode="nearest")
            rgb = np.stack([R, G, B], -1).clip(0, 255).astype(np.uint8)
            Image.fromarray(rgb).save(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\captured_color.png")
            print("彩色图 captured_color.png 已保存")
        except ImportError:
            # 无 scipy: 简易 2x2 盒式去马赛克
            import numpy as np
            from PIL import Image
            a = np.frombuffer(img[:640 * 480], dtype=np.uint8).reshape(480, 640)
            R = a[0::2, 0::2]; G = (a[0::2, 1::2].astype(np.uint16) + a[1::2, 0::2]) // 2; B = a[1::2, 1::2]
            rgb = np.stack([R, G.astype(np.uint8), B], -1)
            Image.fromarray(rgb).resize((640, 480), Image.NEAREST).save(
                r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\captured_color.png")
            print("彩色图 captured_color.png 已保存 (盒式)")

    # ---- 停止行为 ----
    print("\n停止测试: 0x10000014 = 0")
    st = wreg(cam_ip, 0x10000014, 0)
    v14 = rreg(cam_ip, 0x10000014)
    v18 = rreg(cam_ip, 0x10000018)
    v1f0 = rreg(cam_ip, 0x100001F0)
    print(f"  write status=0x{st:04X}  读回0x10000014={v14} 0x10000018={v18} 0x100001F0={v1f0}")
    drain(gvsp)
    n, np_, _, _, _ = measure(gvsp, 3.0)
    print(f"  停止后 3s 内: leader={n} payload={np_}  ({'流已停止 ✓' if n == 0 and np_ == 0 else '仍在流!'})")

    gvsp.close()
    gvcp.close()
    print("\n完成")

if __name__ == "__main__":
    main()
