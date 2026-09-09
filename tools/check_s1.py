import os, datetime, pathlib, sys, subprocess

# 检查日志文件修改时间
p = pathlib.Path(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\training\runs\s1\train_log.txt")
if p.exists():
    mtime = datetime.datetime.fromtimestamp(p.stat().st_mtime)
    print(f"LogLastWrite: {mtime.strftime('%Y-%m-%d %H:%M:%S')}")
else:
    print("Log file not found")

# 检查进程 90404
try:
    import psutil
    proc = psutil.Process(90404)
    print(f"PID90404 alive: {proc.name()} status={proc.status()}")
except Exception as e:
    print(f"PID90404 check failed: {e}")

# 额外：检查日志最后几行是否有异常
if p.exists():
    lines = p.read_text(encoding='utf-8').splitlines()
    print(f"Log total lines: {len(lines)}")
    for line in lines[-5:]:
        print("LAST: " + line)
    # 检查 NaN
    nan_found = any('nan' in line.lower() for line in lines)
    print(f"NaN found: {nan_found}")
    # 检查最新 epoch
    epoch_lines = [l for l in lines if l.startswith('[epoch')]
    if epoch_lines:
        print(f"Latest epoch line: {epoch_lines[-1]}")
    # 最新 iter 行
    iter_lines = [l for l in lines if l.strip().startswith('ep')]
    if iter_lines:
        print(f"Latest iter line: {iter_lines[-1]}")
