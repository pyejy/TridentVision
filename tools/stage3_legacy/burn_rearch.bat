@echo off
rem ============================================================================
rem burn_rearch.bat - REARCH-v1 one-command board burn flow (K325T / stage3)
rem
rem Chain: assets -> firmware -> (check ReLU bitstream) -> detached burn+listen
rem   1. gen_stage3_assets_rearch.py   training/export/sim_net -> assets/*.bin + prog_table.h
rem   2. build_fw_gcc.sh               mb-gcc -> fw/build/stage3_fw.elf
rem   3. check bitstream exists (ReLU LUT rebuild: gen_relu_lut.py + start_rebuild_relu.py)
rem   4. start_rearch_flow.py          UART fps listener + xsct run_board_rearch.tcl
rem
rem Prereq: board on JTAG, powered; hw_server auto-launched by xsct.
rem Usage:  cd stage3\tools && burn_rearch.bat
rem Poll:   tools\preload_rearch_out.txt (xsct) / tools\uart_rearch_log.txt ([FRAME] lines)
rem Stop:   echo. > tools\uart_stop.flag
rem ============================================================================
setlocal
cd /d %~dp0

echo [1/4] gen assets (training/export/sim_net -^> stage3/assets)
python gen_stage3_assets_rearch.py || goto :fail

echo [2/4] build firmware (mb-gcc)
bash build_fw_gcc.sh || goto :fail

echo [3/4] check bitstream
if not exist "..\vivado\TridentVision_stage3.runs\impl_1\stage3_top.bit" (
    echo BITSTREAM MISSING - run start_rebuild_relu.py first
    goto :fail
)
for %%F in ("..\vivado\TridentVision_stage3.runs\impl_1\stage3_top.bit") do echo     bit mtime: %%~tF

echo [4/4] start burn flow (detached: UART listener + xsct)
python start_rearch_flow.py || goto :fail

echo.
echo BURN_FLOW_STARTED - poll tools\preload_rearch_out.txt and tools\uart_rearch_log.txt
exit /b 0

:fail
echo BURN_FLOW_FAILED
exit /b 1
