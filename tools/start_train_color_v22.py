#!/usr/bin/env python3
"""start_train_color_v22.py — 分离进程启动 v2.2 微调（真实帧注入）。"""
import subprocess
from pathlib import Path

PROJ = Path(__file__).resolve().parent
BAT = PROJ / "run_color_qat_v22.bat"

CREATE_NEW_PROCESS_GROUP = 0x00000200
DETACHED_PROCESS = 0x00000008
p = subprocess.Popen(
    ["cmd.exe", "/c", str(BAT)],
    cwd=str(PROJ),
    creationflags=CREATE_NEW_PROCESS_GROUP | DETACHED_PROCESS,
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
)
print(f"TRAIN_V22_PID={p.pid}")
