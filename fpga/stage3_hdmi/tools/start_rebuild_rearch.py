#!/usr/bin/env python
# start_rebuild_rearch.py — 分离启动 stage3_hdmi REARCH-v1 移植全量重建，立即返回
# 轮询：stage3_hdmi/build_run_stage3_hdmi.log（ACCEL_ 标记）与 tools/rebuild_rearch_out.txt（最终 JSON）
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
STAGE3H = os.path.abspath(os.path.join(HERE, ".."))
PY = sys.executable
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

p = os.path.join(HERE, "rebuild_rearch_out.txt")
if os.path.exists(p):
    os.remove(p)

out = open(p, "wb")
proc = subprocess.Popen(
    [PY, os.path.join(STAGE3H, "build_run_stage3_hdmi.py")],
    cwd=STAGE3H, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"REBUILD_REARCH_PID={proc.pid}")
print("FLOW: started. 轮询 stage3_hdmi/build_run_stage3_hdmi.log 的 ACCEL_ 标记；完成时 tools/rebuild_rearch_out.txt 出现 JSON")
