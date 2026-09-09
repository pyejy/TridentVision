#!/usr/bin/env python
# stab_protocol.py — §17.2 N=5 烧板稳定性协议
# 每轮：起监听 → 烧板 → 等 150s → 读 SCRATCH[30] → 闸门 fid2 → 解析 UART 记录一行
import subprocess, time, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
LOG = os.path.join(HERE, "stab_log.txt")

def run(cmd, timeout):
    try:
        r = subprocess.run(cmd, cwd=HERE, capture_output=True, text=True, timeout=timeout)
        return r.stdout + r.stderr
    except subprocess.TimeoutExpired:
        return "TIMEOUT"

for it in range(1, 6):
    t0 = time.time()
    uart = os.path.join(HERE, f"uart_stab{it}.txt")
    if os.path.exists(uart):
        os.remove(uart)
    uf = open(uart, "w", encoding="utf-8")
    lp = subprocess.Popen([sys.executable, "-u", "uart_listen.py", "COM10", "400"],
                          cwd=HERE, stdout=uf, stderr=subprocess.STDOUT)
    time.sleep(2)
    burn = run(["cmd", "/c", "_burn_p1a.bat"], 480)
    time.sleep(150)                       # boot + 帧流窗口
    lp.terminate()
    time.sleep(2)
    uf.close()
    s30 = run(["cmd", "/c", "_rds30.bat"], 150)
    gate = run(["cmd", "/c", "regress_live.bat", "2"], 300)
    txt = ""
    if os.path.exists(uart):
        txt = open(uart, encoding="utf-8", errors="ignore").read()
    retries = len(re.findall(r"ATTN rom verify bad", txt))
    hard = len(re.findall(r"ATTN rom verify FAILED", txt))
    failed58 = txt.count("FAILED @job 58")
    infers = re.findall(r"infer #(\d+)", txt)
    gate_pass = "PASS=134" in gate
    m = re.search(r"SCRATCH30\(retry\)=([0-9A-Fa-f]+)", s30)
    s30v = m.group(1) if m else "?"
    burn_ok = "BURNB14: 完成" in burn or "BURNB14" in burn
    line = (f"iter{it}: frames={len(infers)} first_infer=#{infers[0] if infers else '-'} "
            f"retries={retries} hard={hard} failed58={failed58} gate_fid2={'PASS' if gate_pass else 'FAIL'} "
            f"s30={s30v} burn_ok={burn_ok} elapsed={time.time()-t0:.0f}s")
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(line + "\n")
    print(line, flush=True)
print("STAB_DONE", flush=True)
