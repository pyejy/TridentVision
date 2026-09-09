# -*- coding: utf-8 -*-
"""扫 192.168.8.x 候选，找相机的 GVCP 应答"""
import socket, struct, subprocess, re as _re, io, sys, time
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")
PC_IP = next(ip for ip in _re.findall(r"IPv4[^\d]*(\d+\.\d+\.\d+\.\d+)",
             subprocess.run(["ipconfig"], capture_output=True, text=True).stdout)
             if ip.startswith("192.168.8."))
gvcp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
gvcp.bind((PC_IP, 0)); gvcp.settimeout(0.6)
gvcp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
rid = 5000
def try_disc(dest, flags=0x01):
    global rid; rid += 1
    pkt = struct.pack(">BBHHH", 0x42, flags, 0x0002, 0, rid)
    gvcp.sendto(pkt, (dest, 3956))
    t0 = time.time()
    while time.time() - t0 < 0.6:
        try: resp, addr = gvcp.recvfrom(4096)
        except socket.timeout: break
        except ConnectionResetError: continue
        if len(resp) >= 8 and struct.unpack_from(">H", resp, 6)[0] == rid:
            st = struct.unpack_from(">H", resp, 0)[0]
            cmdack = struct.unpack_from(">H", resp, 2)[0]
            ip = ".".join(str(b) for b in resp[44:48]) if len(resp) >= 48 else "?"
            return f"ACK from {addr[0]}: status=0x{st:04X} cmd=0x{cmdack:04X} ip_in_pl={ip}"
    return None
for dest, fl in [("255.255.255.255", 0x11), ("192.168.8.255", 0x11),
                 ("192.168.8.5", 0x01), ("192.168.8.9", 0x01), ("192.168.8.1", 0x01)]:
    for attempt in range(2):
        r = try_disc(dest, fl)
        if r: print(f"disc->{dest} flags=0x{fl:02X}: {r}"); break
    else:
        print(f"disc->{dest} flags=0x{fl:02X}: 无应答")
print("done")
