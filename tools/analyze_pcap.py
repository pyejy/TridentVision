# -*- coding: utf-8 -*-
"""
pcapng GVCP 分析器 - 海泰 HT-GE34GC-T1-C 逆向
手工解析 pcapng (无第三方依赖)，提取 UDP 3956 (GVCP) 流量，
按海泰非标准格式解码，输出命令时间线。
"""
import struct
import sys
import io

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

PCAPNG = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\wireshark_pca.pcapng"

# ---------------- pcapng 解析 ----------------
SHB, IDB, SPB, EPB = 0x0A0D0D0A, 0x00000001, 0x00000003, 0x00000006

def parse_pcapng(path):
    """返回 (packets, linktypes)；packet = (iface, ts_us, data_bytes)"""
    pkts = []
    linktypes = []
    tsresol = []  # per-interface timestamp resolution (default 1e-6)
    with open(path, "rb") as f:
        data = f.read()
    off = 0
    bo = "<"  # 字节序, SHB 确定
    while off + 12 <= len(data):
        btype, blen = struct.unpack_from("<II", data, off)
        if btype == SHB:
            magic = data[off + 8: off + 12]
            bo = "<" if magic == b"\x4d\x3c\x2b\x1a" else ">"
        else:
            btype, blen = struct.unpack_from(bo + "II", data, off)
        if blen < 12 or off + blen > len(data):
            break
        body = data[off + 8: off + blen - 4]
        if btype == IDB:
            lt = struct.unpack_from(bo + "H", body, 0)[0]
            linktypes.append(lt)
            res = 1e-6
            # 扫描 options 找 if_tsresol (code 9)
            ooff = 8
            while ooff + 4 <= len(body):
                code, ln = struct.unpack_from(bo + "HH", body, ooff)
                if code == 0:
                    break
                if code == 9 and ln >= 1:
                    v = body[ooff + 4]
                    res = 10 ** (-v) if v < 128 else 2 ** (-(v - 128))
                ooff += 4 + ((ln + 3) & ~3)
            tsresol.append(res)
        elif btype == EPB:
            iface, tsh, tsl, caplen, _ = struct.unpack_from(bo + "IIIII", body, 0)
            raw = body[20: 20 + caplen]
            r = tsresol[iface] if iface < len(tsresol) else 1e-6
            ts = ((tsh << 32) | tsl) * r
            pkts.append((iface, ts, raw))
        elif btype == SPB:
            olen = struct.unpack_from(bo + "I", body, 0)[0]
            raw = body[4: 4 + min(olen, len(body) - 4)]
            pkts.append((0, 0.0, raw))
        off += blen
    pkts.sort(key=lambda p: p[1])
    return pkts, linktypes

# ---------------- 以太/IP/UDP 解析 ----------------
def parse_l2l3(raw, linktype):
    """返回 (proto, src_ip, dst_ip, sport, dport, payload) 或 None"""
    if linktype == 1:  # Ethernet
        if len(raw) < 14:
            return None
        etype = struct.unpack_from(">H", raw, 12)[0]
        off = 14
        if etype == 0x8100:  # VLAN
            etype = struct.unpack_from(">H", raw, 16)[0]
            off = 18
        if etype != 0x0800:  # 非 IPv4
            return None
    elif linktype in (101, 228, 229):  # raw IP
        off = 0
    else:
        return None
    ip = raw[off:]
    if len(ip) < 20 or (ip[0] >> 4) != 4:
        return None
    ihl = (ip[0] & 0x0F) * 4
    proto = ip[9]
    src = ".".join(map(str, ip[12:16]))
    dst = ".".join(map(str, ip[16:20]))
    if proto == 17:  # UDP
        if len(ip) < ihl + 8:
            return None
        sport, dport, ulen = struct.unpack_from(">HHH", ip, ihl)
        payload = ip[ihl + 8: ihl + max(8, ulen)]
        return (proto, src, dst, sport, dport, payload)
    if proto == 6:  # TCP
        if len(ip) < ihl + 20:
            return None
        sport, dport = struct.unpack_from(">HH", ip, ihl)
        doff = (ip[ihl + 12] >> 4) * 4
        payload = ip[ihl + doff:]
        return (proto, src, dst, sport, dport, payload)
    return (proto, src, dst, 0, 0, ip[ihl:])

# ---------------- GVCP 解码 ----------------
CMD_NAMES = {
    0x0002: "DISCOVERY", 0x0004: "FORCEIP", 0x0040: "PACKETRESEND",
    0x0080: "READREG", 0x0082: "WRITEREG", 0x0084: "READMEM",
    0x0086: "WRITEMEM", 0x00C0: "EVENT", 0x00C2: "EVENTDATA",
    0x0100: "ACTION",
}
STATUS = {
    0x0000: "OK", 0x8001: "NotImplemented", 0x8002: "InvalidParam",
    0x8003: "InvalidAddress", 0x8004: "WriteProtect", 0x8005: "BadAlignment",
    0x8006: "AccessDenied", 0x8007: "Busy", 0x8008: "LocalProblem",
    0x8009: "MsgMismatch", 0x800A: "InvalidProtocol", 0x800B: "NoMsg",
    0x800C: "PacketUnavailable", 0x800D: "DataOverrun", 0x800E: "InvalidHeader",
    0x800F: "WrongConfig", 0x8010: "PacketNotYetAvail", 0x8011: "PacketResend",
    0x8012: "PacketRefused", 0x8013: "PacketDuplicate", 0x8FFF: "Error",
}

def hx(b, n=64):
    s = b[:n].hex()
    return " ".join(s[i:i+2] for i in range(0, len(s), 2))

def decode_regs(payload):
    """WRITEREG payload: addr(4)+value(4) 重复"""
    out = []
    for i in range(0, len(payload) - 7, 8):
        a, v = struct.unpack_from(">II", payload, i)
        out.append((a, v))
    return out

def decode_gvcp(p, src, dst, t0, ts, idx):
    """海泰请求: flags(2)+cmd(2)+len(2)+reqid(2)+payload
       海泰响应: status(2)+cmd(2)+len(2)+reqid(2)+payload"""
    if len(p) < 8:
        return None
    lines = []
    b0, b1 = p[0], p[1]
    # 判断方向: 请求第1字节通常 0x42; 响应前2字节是 status
    is_req = (b0 == 0x42)
    if is_req:
        flags = (b0, b1)
        cmd, plen, rid = struct.unpack_from(">HHH", p, 2)
        payload = p[8: 8 + plen]
        name = CMD_NAMES.get(cmd, f"CMD_0x{cmd:04X}")
        lines.append(f"[{ts - t0:9.3f}s] #{idx:4d} {src}>{dst} REQ  flags={flags[0]:02X},{flags[1]:02X} {name} (0x{cmd:04X}) len={plen} id={rid}")
        if cmd == 0x0082:  # WRITEREG
            for a, v in decode_regs(payload):
                lines.append(f"             WRITE 0x{a:08X} = 0x{v:08X} ({v})")
        elif cmd == 0x0080:  # READREG
            for i in range(0, len(payload) - 3, 4):
                a = struct.unpack_from(">I", payload, i)[0]
                lines.append(f"             READ  0x{a:08X}")
        elif cmd == 0x0084:  # READMEM
            if len(payload) >= 8:
                a, cnt = struct.unpack_from(">IH", payload, 0)
                lines.append(f"             READMEM 0x{a:08X} count={cnt}")
        elif cmd == 0x0086:  # WRITEMEM
            if len(payload) >= 4:
                a = struct.unpack_from(">I", payload, 0)[0]
                lines.append(f"             WRITEMEM 0x{a:08X} data[{len(payload)-4}]={hx(payload[4:], 32)}")
        elif cmd not in CMD_NAMES and len(payload):
            lines.append(f"             payload={hx(payload)}")
    else:
        status, cmd, plen, rid = struct.unpack_from(">HHHH", p, 0)
        payload = p[8: 8 + plen]
        name = CMD_NAMES.get(cmd, f"CMD_0x{cmd:04X}")
        sname = STATUS.get(status, f"0x{status:04X}")
        lines.append(f"[{ts - t0:9.3f}s] #{idx:4d} {src}>{dst} ACK  {name} (0x{cmd:04X}) status={sname} len={plen} id={rid}")
        if cmd == 0x0081 and len(payload) >= 4:  # READREG_ACK
            v = struct.unpack_from(">I", payload, 0)[0]
            lines.append(f"             value=0x{v:08X} ({v})")
        elif cmd == 0x0085 and len(payload):  # READMEM_ACK
            lines.append(f"             data[{len(payload)}]={hx(payload, 48)}")
        elif cmd == 0x0003 and len(payload) >= 100:  # DISCOVERY_ACK 摘关键字段
            ip_off = payload[36:40]
            model = payload[68:100].split(b"\x00")[0].decode("ascii", "replace")
            lines.append(f"             camera_ip={'.'.join(map(str, ip_off))} model={model!r}")
        elif status != 0 and len(payload):
            lines.append(f"             payload={hx(payload, 48)}")
    return lines

def main():
    pkts, lts = parse_pcapng(PCAPNG)
    print(f"总包数: {len(pkts)}, 接口数: {len(lts)}, linktypes={lts}")
    udp3956, others = [], {}
    for i, (iface, ts, raw) in enumerate(pkts):
        lt = lts[iface] if iface < len(lts) else 1
        r = parse_l2l3(raw, lt)
        if not r:
            continue
        proto, src, dst, sport, dport, payload = r
        if proto == 17 and (sport == 3956 or dport == 3956):
            udp3956.append((ts, src, dst, sport, dport, payload, i))
        else:
            key = (proto, src, dst, sport, dport)
            others[key] = others.get(key, 0) + 1
    print(f"UDP/3956 (GVCP) 包数: {len(udp3956)}")
    print("\n=== 其他流量概要 (proto,src,dst,sport,dport: 包数) ===")
    for k, v in sorted(others.items(), key=lambda x: -x[1])[:25]:
        print(f"  {k}: {v}")
    print("\n=== GVCP 时间线 ===")
    if not udp3956:
        print("(无 GVCP 流量!)")
        return
    t0 = udp3956[0][0]
    for ts, src, dst, sport, dport, payload, idx in udp3956:
        lines = decode_gvcp(payload, src, dst, t0, ts, idx)
        if lines:
            print("\n".join(lines))
        else:
            print(f"[{ts - t0:9.3f}s] #{idx:4d} {src}>{dst} RAW len={len(payload)} {hx(payload, 48)}")

if __name__ == "__main__":
    main()
