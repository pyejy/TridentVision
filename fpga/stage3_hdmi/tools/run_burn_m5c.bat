@echo off
set PROCESSOR_ARCHITECTURE=AMD64
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools
D:\Xilinx\Vitis\2024.1\bin\xsct.bat burn_b14.tcl > burn_m5c_out.txt 2>&1
echo BURN_EXIT=%ERRORLEVEL% >> burn_m5c_out.txt
