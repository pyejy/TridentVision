# -*- coding: utf-8 -*-
# analyze_leverf.py — 杠杆 F 裁决：引擎拍构成分解（直方图 × 逐 job × 层参数）
import re, struct, os

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
NET = os.path.join(ROOT, "training", "export", "sim_net")
HZ = 72.727272e6

# ---- 读直方图 ----
hist = {}
frm = cyc_tot = cyc_mac = 0
for line in open(os.path.join(HERE, "read_hist_out.txt"), encoding="utf-8", errors="replace"):
    m = re.match(r"HIST: frm=(\d+) cyc_tot=(\d+) cyc_mac=(\d+)", line)
    if m:
        frm, cyc_tot, cyc_mac = int(m.group(1)), int(m.group(2)), int(m.group(3))
    m = re.match(r"HIST: st(\d+) (\d+)", line)
    if m:
        hist[int(m.group(1))] = int(m.group(2))
tot_samples = hist.get(64, sum(v for k, v in hist.items() if k < 64))
scale = cyc_tot / tot_samples   # 拍/采样（用 MAC 状态校准过的换算）

NAMES = {0:"IDLE",1:"CW_LDW_REQ",2:"CW_LDW_CAP",3:"CT_REQ",4:"CT_CAP",5:"C_ACCSAVE",6:"C_ACCSAVE2",
 7:"C_ACCWAIT",8:"C_RQ",9:"C_RQ_DRAIN",10:"C_WR_REQ",11:"C_WR_WAIT",12:"E_DONE",
 13:"A_REQ_A",14:"A_CAP_A",15:"A_REQ_B",16:"A_CAP_B",17:"A_WR_REQ",18:"A_WR_WAIT",
 19:"U_RD_REQ",20:"U_RD_CAP",21:"U_WR_REQ",22:"U_WR_WAIT",23:"P_RD_REQ",24:"P_RD_CAP",
 25:"P_HOLD",26:"P_WR_REQ",27:"P_WR_WAIT",45:"P_HOLD2",46:"P_HOLD3",47:"CT_MAC4",
 48:"CT_BST_CAP",49:"CT_FEED",50:"CL_FILL_REQ",51:"CL_FILL_CAP",52:"C_ACC_RMW",
 53:"C_RQ_LD",54:"C_WR_NEXT",55:"C_WR_POP"}
GROUPS = [("MAC 计算（CT_MAC4）", [47]),
          ("LDW 权重/激活加载", [1,2,3,4,48]),
          ("FILL 行填充", [50,51]),
          ("ACC 读改写（RMW）", [52,53]),
          ("WR_POP 写回弹字", [55,54]),
          ("CT_FEED tap 锁存", [49]),
          ("WR 结果写回", [10,11]),
          ("ACC 保存/RQ/等待", [5,6,7,8,9]),
          ("add job（mode1）", list(range(13,19))),
          ("ups job（mode2）", list(range(19,23))),
          ("pool job（mode3）", [23,24,25,26,27,45,46]),
          ("IDLE/其他", [0,12])]
print("="*88)
print("引擎段拍构成（全帧合计；帧 %d，cyc_tot=%d，cyc_mac=%d，采样 %d 次，换算 %.2f 拍/采样）"
      % (frm, cyc_tot, cyc_mac, tot_samples, scale))
print("="*88)
print("%-26s %10s %8s %12s %9s" % ("功能类", "采样数", "占比", "推算拍数", "推算 ms"))
acc = 0
for name, sts in GROUPS:
    s = sum(hist.get(st, 0) for st in sts)
    cyc = s * scale
    acc += cyc
    print("%-26s %10d %7.2f%% %12d %8.3f" % (name, s, 100.0*s/tot_samples, cyc, cyc/HZ*1000))
print("%-26s %10d %7.2f%% %12d %8.3f" % ("合计", tot_samples, 100.0, acc, acc/HZ*1000))
print("（校验：cyc_mac 硬件值 %d vs CT_MAC4 推算 %d，偏差 %.1f%%）" %
      (cyc_mac, hist.get(47,0)*scale, 100.0*(hist.get(47,0)*scale-cyc_mac)/cyc_mac))

# ---- 逐 job 分解 ----
jobs_stat = []
for line in open(os.path.join(HERE, "jobstat_e_out.txt"), encoding="utf-8", errors="replace"):
    m = re.match(r"JOBSTAT: (\d+) (\d+) (\d+)", line)
    if m:
        jobs_stat.append((int(m.group(1)), int(m.group(2)), int(m.group(3))))
jobs = []
with open(os.path.join(NET, "prog.hex")) as f:
    for line in f:
        line = line.strip()
        if line:
            jobs.append(struct.unpack(">16I", bytes.fromhex(line)))
names = []
try:
    with open(os.path.join(NET, "prog_names.txt")) as f:
        names = [l.strip() for l in f if l.strip()]
except OSError:
    names = []

print()
print("="*88)
print("逐 job 等待拍 Top 12（等待 = cyc_tot - cyc_mac；@72.73MHz）")
print("="*88)
rows = []
for jid, t, m in jobs_stat:
    w = jobs[jid]
    mode = w[0] >> 24
    cit = (w[1] >> 8) & 0x7F; cot = w[1] & 0x7F
    split = (w[2] >> 24) & 0x7F
    H = w[4] >> 16; W = w[4] & 0xFFFF
    Ho = w[5] >> 16; Wo = w[5] & 0xFFFF
    k = w[0] & 3; s_ = (w[1] >> 24) & 3
    nm = names[jid] if jid < len(names) else ""
    rows.append((jid, t, m, t - m, mode, cit, cot, split, H, W, Ho, Wo, k, s_, nm))
rows.sort(key=lambda r: -r[3])
print("%-4s %-28s %10s %10s %10s %7s  %s" % ("jid", "层", "cyc_tot", "cyc_mac", "等待拍", "等待ms", "参数"))
for r in rows[:12]:
    jid, t, m, wait, mode, cit, cot, split, H, W, Ho, Wo, k, s_, nm = r
    print("%-4d %-28s %10d %10d %10d %7.3f  m%d %s->%s c%d->%d sp%d k%d s%d" %
          (jid, nm or "-", t, m, wait, wait/HZ*1000, mode,
           "%dx%d"%(H,W), "%dx%d"%(Ho,Wo), cit, cot, split, k, s_))
sum_wait = sum(r[3] for r in rows)
print("全帧等待拍合计 = %d（%.3f ms，占 cyc_tot %.1f%%）" %
      (sum_wait, sum_wait/HZ*1000, 100.0*sum_wait/sum(r[1] for r in rows)))
