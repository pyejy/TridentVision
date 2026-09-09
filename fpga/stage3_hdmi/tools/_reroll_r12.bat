@echo off
set PROCESSOR_ARCHITECTURE=AMD64
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi
D:\Xilinx\Vivado\2024.1\bin\vivado.bat -mode batch -source tools\reroll_r12.tcl > reroll_r12.log 2>&1
echo REROLL_EXIT=%ERRORLEVEL% >> reroll_r12.log
