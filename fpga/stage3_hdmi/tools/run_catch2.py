#!/usr/bin/env python
# run_catch2.py — 编排：vivado boot_hw_device 触发 → BOOT_ISSUED 后立即起 xsct 抓 pristine LMB
import subprocess, os, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, ".."))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

boot_log = os.path.join(HERE, "_boot_trig_out.txt")
catch_log = os.path.join(HERE, "_catch2_out.txt")
for p in (boot_log, catch_log):
    if os.path.exists(p):
        os.remove(p)

# 1) vivado 触发 boot_hw_device（后台，~30s）
with open(boot_log, "wb") as out:
    boot = subprocess.Popen(
        ["cmd", "/c", r"D:\Xilinx\Vivado\2024.1\bin\vivado.bat", "-mode", "batch",
         "-source", os.path.join("tools", "qspi_boot.tcl")],
        cwd=ROOT, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"BOOT_PID={boot.pid}")

# 2) 等 BOOT_ISSUED 或进程退出
issued = False
t0 = time.time()
while time.time() - t0 < 120:
    if os.path.exists(boot_log):
        try:
            txt = open(boot_log, "rb").read().decode("utf-8", "ignore")
            if "BOOT_ISSUED" in txt:
                issued = True
                break
        except Exception:
            pass
    if boot.poll() is not None:
        break
    time.sleep(1)
print(f"BOOT issued={issued} rc={boot.poll()} elapsed={time.time()-t0:.0f}s")
time.sleep(2)  # 等配置抹除/MDM 消失

# 3) xsct 抓 pristine（前台等完，≤200s）
with open(catch_log, "wb") as out:
    catch = subprocess.Popen(
        ["cmd", "/c", r"D:\Xilinx\Vitis\2024.1\bin\xsct.bat", "_catch2.tcl"],
        cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT)
    rc = catch.wait(timeout=220)
print(f"CATCH_RC={rc}")
boot.wait(timeout=60)
print(f"BOOT_RC={boot.returncode}")
