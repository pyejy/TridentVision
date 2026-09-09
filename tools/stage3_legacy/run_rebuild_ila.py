# run_rebuild_ila.py — stage3 带 System ILA 全量重建（BD→synth→impl→bit→xsa）
# Automation code 执行入口；stdout 最后一行打印 {"artifact": {...}}
import subprocess, re, json, os, sys, time

STAGE3 = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3"
VIVADO = r"D:\Xilinx\Vivado\2024.1\bin\vivado.bat"
t0 = time.time()
art = {"status": "failed", "wns_ns": None, "bit": None, "xsa": None,
       "bd_status": None, "stage3_status": None, "log": os.path.join(STAGE3, "tools", "rebuild_ila_build.log")}

try:
    p = subprocess.run([VIVADO, "-mode", "batch", "-source", "build_stage3.tcl"],
                       cwd=STAGE3, capture_output=True, text=True, timeout=3300, errors="replace")
    log = (p.stdout or "") + (p.stderr or "")
    open(art["log"], "w", encoding="utf-8", errors="replace").write(log)
    art["returncode"] = p.returncode
    m = re.findall(r"ACCEL_BD_STATUS: (.+)", log);            art["bd_status"] = m[-1] if m else None
    m = re.findall(r"ACCEL_STAGE3_STATUS: (.+)", log);        art["stage3_status"] = m[-1] if m else None
    m = re.findall(r"ACCEL_STAGE3_WNS: ([-\d.]+)", log);      art["wns_ns"] = float(m[-1]) if m else None
    m = re.findall(r"ACCEL_STAGE3_BIT: (.+)", log);           art["bit"] = m[-1].strip() if m else None
    m = re.findall(r"ACCEL_STAGE3_XSA: (.+)", log);           art["xsa"] = m[-1].strip() if m else None
    if "ACCEL_BUILD_DONE" in log and art["bit"]:
        art["status"] = "ok"
except Exception as e:
    art["error"] = repr(e)

art["elapsed_s"] = round(time.time() - t0, 1)
print(json.dumps({"artifact": art}))
