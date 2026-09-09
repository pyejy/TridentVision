#!/usr/bin/env python
# start_rebuild_blen.py — detached launch of stage3 full rebuild after eng_blen top-level fix.
# Root cause fixed: stage3_top.v left engine.mem_blen / engine_axi_master.eng_blen
# unconnected -> bursts collapsed to single-beat -> engine hung mid-job0 on board.
# Usage: python stage3/tools/start_rebuild_blen.py  ->  returns REBUILD_PID immediately
# Poll:  stage3/build_run_stage3.log (ACCEL_ markers) and stage3/tools/rebuild_blen_out.txt
import subprocess, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
STAGE3 = os.path.abspath(os.path.join(HERE, ".."))
PY = sys.executable
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

for fn in ("rebuild_blen_out.txt",):
    p = os.path.join(HERE, fn)
    if os.path.exists(p):
        os.remove(p)

out = open(os.path.join(HERE, "rebuild_blen_out.txt"), "wb")
proc = subprocess.Popen(
    [PY, os.path.join(STAGE3, "build_run_stage3.py")],
    cwd=STAGE3, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"REBUILD_PID={proc.pid}")
print("FLOW: started. poll stage3/build_run_stage3.log ACCEL_ markers; final JSON lands in tools/rebuild_blen_out.txt")
