# parse_prof.py — 解析 _prof_dump.tcl 多轮输出，还原帧相位与探针值
import re, sys

txt = open("prof_dump_out.txt", encoding="ascii", errors="replace").read().splitlines()
rounds = {}   # r -> dict
cur_key = None
for ln in txt:
    m = re.match(r"PROF_R(\d+)_(\w+)\s*(.*)", ln)
    if m:
        r = int(m.group(1)); key = m.group(2); rest = m.group(3)
        rounds.setdefault(r, {})
        cur_key = (r, key)
        rounds[r][key] = []
        # 行内第一个 addr: val
        m2 = re.match(r"([0-9A-Fa-f]{8}):\s+([0-9A-Fa-f]{8})", rest)
        if m2:
            rounds[r][key].append(int(m2.group(2), 16))
        # PL 行特殊： PF=..: val SN=..: val TK=..: val
        if key == "PL":
            for mm in re.finditer(r"(PF|SN|TK)=[0-9A-Fa-f]{8}:\s+([0-9A-Fa-f]{8})", rest + " " + ln):
                pass
        continue
    m2 = re.match(r"\s*([0-9A-Fa-f]{8}):\s+([0-9A-Fa-f]{8})\s*$", ln)
    if m2 and cur_key:
        rounds[cur_key[0]][cur_key[1]].append(int(m2.group(2), 16))
    m3 = re.match(r"\s*(SN|TK)=([0-9A-Fa-f]{8}):\s+([0-9A-Fa-f]{8})", ln)
    if m3 and cur_key and cur_key[1] == "PL":
        rounds[cur_key[0]].setdefault("PLX", []).append((m3.group(1), int(m3.group(3), 16)))

for r in sorted(rounds):
    d = rounds[r]
    scr = d.get("SCR", [])
    mac = d.get("MAC0_127", [])
    ovl = d.get("OVL", [])
    tot = d.get("TOT11_138", [])
    print(f"--- R{r}: SCR n={len(scr)} MAC n={len(mac)} OVL n={len(ovl)} TOT n={len(tot)}")
    if len(scr) >= 32:
        names = {0:"infer_cnt",1:"ndet?",2:"ndet",3:"shown",4:"stage",7:"bisect",9:"jobs_t0",
                 10:"snap_t0",11:"box_t1/裁oy",12:"snpl_t2/stamp_t1",13:"snap_t3",14:"frame_end",
                 15:"fin_t0",16:"pp_steps_win",17:"pp_steps_all",18:"fin_t1",21:"snap_rows",
                 22:"jobs_rows",23:"fin_span",24:"frame_rows",25:"stamp_t0",26:"prev_jobs_t0",
                 27:"cnt_rep",28:"cnt_sift",29:"cnt_amupd",30:"attn_retry",31:"pf_cyc"}
        for i in [0,2,3,4,9,10,12,13,14,15,18,21,22,23,24,25,26,31]:
            print(f"   SCR[{i:2d}] {names.get(i,''):16s} = {scr[i]:>12d}  (0x{scr[i]:08X})")
    if mac:
        print(f"   ΣMAC[0..127] = {sum(mac):>12d}")
    if ovl:
        print(f"   OVL[0..10] (=MAC[128..138]或TOT[0..10]) sum = {sum(ovl):>10d}  vals = {[hex(v) for v in ovl][:6]}...")
    if tot:
        print(f"   ΣTOT[11..138] = {sum(tot):>12d}")
