#!/usr/bin/env python
# start_rebuild_leverg.py — detached launch: lever G (FILL/MAC overlap prefetch) full rebuild @72.727MHz.
import subprocess, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
STAGE3 = os.path.abspath(os.path.join(HERE, ".."))
env = dict(os.environ)
env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")
p = os.path.join(HERE, "rebuild_leverg_out.txt")
if os.path.exists(p):
    os.remove(p)
out = open(p, "wb")
proc = subprocess.Popen([sys.executable, os.path.join(STAGE3, "build_run_stage3.py")],
                        cwd=STAGE3, env=env, stdout=out, stderr=subprocess.STDOUT)
print(f"REBUILD_PID={proc.pid}")
