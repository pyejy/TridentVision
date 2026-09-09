#!/usr/bin/env python
# run_v5boot.py — 编排：boot_hw_device 触 flash 自启 → BOOT_ISSUED 后起 xsct _v5boot.tcl（不 dow，flash v5 原生跑）
import subprocess, os, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, ".."))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

boot_log = os.path.join(HERE, "_boot_trig_out.txt")
test_log = os.path.join(HERE, "_v5boot_out.txt")
for p in (boot_log, test_log):
    if os.path.exists(p):
        os.remove(p)

with open(boot_log, "wb") as out:
    boot = subprocess.Popen(
        ["cmd", "/c", r"D:\Xilinx\Vivado\2024.1\bin\vivado.bat", "-mode", "batch",
         "-source", os.path.join("tools", "qspi_boot.tcl")],
        cwd=ROOT, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"BOOT_PID={boot.pid}")

issued = False
t0 = time.time()
while time.time() - t0 < 120:
    if os.path.exists(boot_log):
        try:
            if "BOOT_ISSUED" in open(boot_log, "rb").read().decode("utf-8", "ignore"):
                issued = True
                break
        except Exception:
            pass
    if boot.poll() is not None:
        break
    time.sleep(1)
print(f"BOOT issued={issued} elapsed={time.time()-t0:.0f}s")
time.sleep(2)

with open(test_log, "wb") as out:
    test = subprocess.Popen(
        ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", "_v5boot.tcl"],
        cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
    rc = test.wait(timeout=220)
print(f"V5BOOT_RC={rc}")
boot.wait(timeout=60)
print(f"BOOT_RC={boot.returncode}")
