#!/usr/bin/env python3
"""start_train_color.py — 分离进程启动色块 QAT 训练（同 start_build_orig.py 模式）。"""
import subprocess
import sys
from pathlib import Path

PROJ = Path(__file__).resolve().parent
BAT = PROJ / "run_color_qat.bat"
LOG = PROJ / "training" / "runs" / "color_qat_console.log"
LOG.parent.mkdir(parents=True, exist_ok=True)

CREATE_NEW_PROCESS_GROUP = 0x00000200
DETACHED_PROCESS = 0x00000008
p = subprocess.Popen(
    ["cmd.exe", "/c", str(BAT)],
    cwd=str(PROJ),
    creationflags=CREATE_NEW_PROCESS_GROUP | DETACHED_PROCESS,
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
)
print(f"TRAIN_COLOR_PID={p.pid} log={LOG}")
