#!/usr/bin/env python
# start_build_r12.py — 分离启动 stage3_hdmi 全量重建（§33 75M 合并版），立即返回
# 通道=run_build_m5c.bat 同款：PROCESSOR_ARCHITECTURE=AMD64 + cmd //c，
# 日志 stage3_hdmi/build_m5c.log（ACCEL_ 标记轮询），完成标志 BUILD_EXIT=<code>
import subprocess, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
STAGE3H = os.path.abspath(os.path.join(HERE, ".."))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")
proc = subprocess.Popen(
    ["cmd", "/c", os.path.join(STAGE3H, "run_build_m5c.bat")],
    cwd=STAGE3H, env=env,
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    creationflags=getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0))
print(f"BUILD_R12_PID={proc.pid}")
print("FLOW: started. 轮询 stage3_hdmi/build_m5c.log 的 ACCEL_ 标记；完成时尾部出现 BUILD_EXIT=<code>")
