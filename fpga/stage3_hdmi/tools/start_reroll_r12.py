#!/usr/bin/env python
import subprocess, os
HERE = os.path.dirname(os.path.abspath(__file__))
STAGE3H = os.path.abspath(os.path.join(HERE, ".."))
env = dict(os.environ); env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")
proc = subprocess.Popen(["cmd", "/c", os.path.join(HERE, "_reroll_r12.bat")],
    cwd=STAGE3H, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    creationflags=getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0))
print(f"REROLL_PID={proc.pid}")
