# -*- coding: utf-8 -*-
"""相机厂商寄存器 ACK-status 探针（FPGA 状态机对 status 盲，PC 能看到）
只读+厂商写两项，不动流通道配置。FPGA 此刻持 CCP=S_RUNNING，心跳每 5s。
"""
import socket, struct, subprocess, re as _re, io, sys
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

PC_IP = next(ip for ip in _re.findall(r"IPv4[^\d]*(\d+\.\d+\.\d+\.\d+)",
             subprocess.run(["ipconfig"], capture_output=True, text=True).stdout)
             if ip.startswith("192.168.8."))
print(f"PC_IP = {PC_IP}")
gvcp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
gvcp.bind((PC_IP, 0)); gvcp.settimeout(1.0)
gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
_req = [3000]
def nxt():
    _req[0] += 1; return _req[0]
def cmd(cmd_id, payload=b"", flags=0x01, dest=None, retries=2):
    rid = nxt()
    pkt = struct.pack(">BBHHH", 0x42, flags, cmd_id, len(payload), rid) + payload
    for _ in range(retries):
        gvcp.sendto(pkt, (dest, 3956))
        t0 = __import__("time").time()
        while __import__("time").time() - t0 < 0.8:
            try: resp, _ = gvcp.recvfrom(4096)
            except socket.timeout: break
            if len(resp) >= 8 and struct.unpack_from(">H", resp, 6)[0] == rid:
                st = struct.unpack_from(">H", resp, 0)[0]
                plen = struct.unpack_from(">H", resp, 4)[0]
                return st, resp[8:8+plen]
    return None, b""
def rreg(ip, a):
    st, pl = cmd(0x0080, struct.pack(">I", a), dest=ip)
    v = struct.unpack(">I", pl[:4])[0] if len(pl) >= 4 else None
    return st, v
def wreg(ip, a, v):
    return cmd(0x0082, struct.pack(">II", a, v), dest=ip)[0]

# Discovery
gvcp.sendto(struct.pack(">BBHHH", 0x42, 0x11, 0x0002, 0, 0xFFFF), ("255.255.255.255", 3956))
import time; cam_ip = None; t0 = time.time()
while time.time() - t0 < 3:
    try: resp, addr = gvcp.recvfrom(4096)
    except socket.timeout: break
    if len(resp) >= 48 and struct.unpack_from(">H", resp, 2)[0] == 0x0003:
        cam_ip = ".".join(str(b) for b in resp[44:48]); break
print(f"相机: {cam_ip}")
if not cam_ip: sys.exit(1)

print("== 只读回读 ==")
for a, name in [(0x0A00,"CCP"), (0x0938,"HB超时ms"), (0x0D00,"SCP"), (0x0D04,"SCPS"),
                (0x0D18,"SCDA"), (0x10000018,"厂商使能"), (0x10000130,"曝光(100ns)"),
                (0x10000138,"增益float"), (0x10000014,"触发")]:
    st, v = rreg(cam_ip, a)
    print(f"  0x{a:08X} {name:<10}: status={'None(超时)' if st is None else f'0x{st:04X}'} value={None if v is None else f'0x{v:08X} ({v})'}")

print("== 厂商写 ACK-status（FPGA 盲区的关键证据）==")
for a, v, name in [(0x10000018, 1, "使能=1"),
                   (0x10000130, 600000, "曝光=600000(60ms,FPGA现写值)"),
                   (0x10000138, 0x41000000, "增益=8.0(FPGA现写值)"),
                   (0x10000130, 100000, "曝光=100000(10ms,PC脚本历史值)")]:
    st = wreg(cam_ip, a, v)
    print(f"  WR 0x{a:08X}={v:#x} {name}: status={'None(超时)' if st is None else f'0x{st:04X}'}")
    st2, v2 = rreg(cam_ip, a)
    print(f"      回读: status={'None' if st2 is None else f'0x{st2:04X}'} value={None if v2 is None else f'0x{v2:08X} ({v2})'}")
print("done")
