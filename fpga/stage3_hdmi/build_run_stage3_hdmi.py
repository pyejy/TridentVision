#!/usr/bin/env python3
# ============================================================================
# build_run_stage3.py — stage3_hdmi 全量构建 Automation 驱动（M4D 线 2）
# 模式对齐 accel/vivado/build_run_accel.py：vivado.bat -mode batch -source，
# 轮询日志解析 ACCEL_ 行首锚定标记。
# 入口：run(ctx) -> {"artifact": {...}}；亦可直接 python 运行（__main__ 打印 JSON）。
# ctx 可选键：
#   timeout_s   构建超时（默认 5400；MIG+MB 全量构建预期 20~40min）
#   tcl         TCL 路径（默认本目录 build_stage3_hdmi.tcl）
# ============================================================================
import json, os, re, subprocess, sys, time

VIVADO_BAT = r"D:\Xilinx\Vivado\2024.1\bin\vivado.bat"
# 本脚本会被拷入 Automation 私有 workspaceRoot 运行，工程目录必须硬编码
# （不能用 __file__ 定位）；本地直接 python 运行同样生效。
WORK_DIR = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi"
LOG_PATH = os.path.join(WORK_DIR, "build_run_stage3_hdmi.log")


def _parse_wns(rpt_name):
    """从 reports/<rpt_name> 解析 WNS：Setup : N Failing Endpoints, Worst Slack X ns"""
    rpt = os.path.join(WORK_DIR, "reports", rpt_name)
    if not os.path.exists(rpt):
        return None
    txt = open(rpt, encoding="utf-8", errors="replace").read()
    # 优先：第一个 WNS(ns) 表（Design Timing Summary 全局表，位于各 clock group 表之前）
    m = re.search(r"WNS\(ns\)[^\n]*\n[^\n]*\n\s*(-?[\d.]+)\s+(-?[\d.]+)\s+(\d+)\s+(\d+)", txt)
    if m:
        return {"wns_ns": float(m.group(1)), "failing_endpoints": int(m.group(3))}
    m = re.search(r"Setup\s*:\s+(\d+)\s+Failing Endpoints,\s+Worst Slack\s+(-?[\d.]+|inf)ns",
                  txt)
    if not m:
        return None
    failing, slack = int(m.group(1)), m.group(2)
    if slack == "inf":
        return {"wns_ns": None, "failing_endpoints": failing, "note": "no constrained paths"}
    return {"wns_ns": float(slack), "failing_endpoints": failing}


def _parse_util():
    util = {}
    rpt = os.path.join(WORK_DIR, "reports", "hdmi_utilization_impl.rpt")
    if os.path.exists(rpt):
        txt = open(rpt, encoding="utf-8", errors="replace").read()
        for key, pat in [
            ("slice_luts", r"Slice LUTs\*\s*\|\s*([\d,]+)"),
            ("slice_regs", r"Slice Registers\s*\|\s*([\d,]+)"),
            ("block_ram36", r"RAMB36/FIFO\*\s*\|\s*([\d,]+)"),
            ("block_ram18", r"RAMB18\s*\|\s*([\d,]+)"),
            ("dsp48", r"DSP48E1\s*\|\s*([\d,]+)"),
        ]:
            m = re.search(pat, txt)
            if m:
                util[key] = int(m.group(1).replace(",", ""))
    return util


def run(ctx):
    ctx = ctx or {}
    timeout_s = int(ctx.get("timeout_s", 5400))
    tcl = ctx.get("tcl", os.path.join(WORK_DIR, "build_stage3_hdmi.tcl"))

    if not os.path.exists(VIVADO_BAT):
        return {"artifact": {"status": "error",
                             "error": "vivado.bat not found: %s" % VIVADO_BAT}}

    env = dict(os.environ)
    # 精简 Automation 环境下该变量可能缺失，导致 vivado loader.bat 静默 exit 1
    env.setdefault("PROCESSOR_ARCHITECTURE", "AMD64")

    log = open(LOG_PATH, "w", encoding="utf-8", errors="replace")
    proc = subprocess.Popen(
        ["cmd", "/c", VIVADO_BAT, "-mode", "batch", "-source", tcl],
        cwd=WORK_DIR, stdout=log, stderr=subprocess.STDOUT, env=env,
        text=True, encoding="utf-8", errors="replace")

    t0 = time.time()
    markers = {}
    done = None
    pats = [("BD_STATUS",       r"^ACCEL_BD_STATUS: (.+)$"),
            ("BD_WRAPPER",      r"^ACCEL_BD_WRAPPER: (.+)$"),
            ("STAGE3_STATUS",   r"^ACCEL_STAGE3_STATUS: (.+)$"),
            ("STAGE3_WNS",      r"^ACCEL_STAGE3_WNS: (\S+)$"),
            ("STAGE3_BIT",      r"^ACCEL_STAGE3_BIT: (.+)$"),
            ("STAGE3_XSA",      r"^ACCEL_STAGE3_XSA: (.+)$")]
    while True:
        rc = proc.poll()
        try:
            with open(LOG_PATH, encoding="utf-8", errors="replace") as f:
                txt = f.read()
            for key, pat in pats:
                m = re.findall(pat, txt, re.MULTILINE)
                if m:
                    markers[key] = m[-1].strip()
            if re.search(r"^ACCEL_BUILD_DONE$", txt, re.MULTILINE):
                done = "ok"
            elif re.search(r"^ACCEL_BUILD_ABORT$", txt, re.MULTILINE):
                done = "abort"
        except OSError:
            pass
        if done or rc is not None:
            break
        if time.time() - t0 > timeout_s:
            proc.kill()
            done = "timeout"
            break
        time.sleep(15)

    try:
        log.close()
    except Exception:
        pass
    if proc.poll() is None:
        proc.wait()

    wns = _parse_wns("hdmi_timing_impl.rpt")
    art = {
        "status": done or ("ok" if proc.returncode == 0 else "error"),
        "returncode": proc.returncode,
        "elapsed_s": round(time.time() - t0, 1),
        "bd_status": markers.get("BD_STATUS"),
        "stage3_status": markers.get("STAGE3_STATUS"),
        "impl_wns_ns": wns["wns_ns"] if wns else None,
        "impl_failing_endpoints": wns["failing_endpoints"] if wns else None,
        "stage3_wns_log_marker": markers.get("STAGE3_WNS"),
        "bitstream": markers.get("STAGE3_BIT"),
        "xsa": markers.get("STAGE3_XSA"),
        "utilization": _parse_util(),
        "log": LOG_PATH,
        "reports_dir": os.path.join(WORK_DIR, "reports"),
    }
    return {"artifact": art}


if __name__ == "__main__":
    print(json.dumps(run({}), ensure_ascii=False, indent=2))
