#!/usr/bin/env python
# start_rebuild.py — 分离启动 stage3 线1全量重建（engine.v pool 写修复版），立即返回
# 轮询：stage3/build_run_stage3.log（ACCEL_ 标记）与 tools/rebuild_out.txt（最终 JSON）
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
STAGE3 = os.path.abspath(os.path.join(HERE, ".."))
PY = sys.executable
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

for fn in ("rebuild_out.txt",):
    p = os.path.join(HERE, fn)
    if os.path.exists(p):
        os.remove(p)

out = open(os.path.join(HERE, "rebuild_out.txt"), "wb")
proc = subprocess.Popen(
    [PY, os.path.join(STAGE3, "build_run_stage3.py")],
    cwd=STAGE3, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"REBUILD_PID={proc.pid}")
print("FLOW: started. 轮询 stage3/build_run_stage3.log 的 ACCEL_ 标记；完成时 tools/rebuild_out.txt 出现 JSON")
