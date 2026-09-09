@echo off
set PROCESSOR_ARCHITECTURE=AMD64
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools
D:\Xilinx\Vitis\2024.1\bin\xsct.bat deploy_fw_m5b.tcl > deploy_p1d_out.txt 2>&1
