@echo off
set PROCESSOR_ARCHITECTURE=AMD64
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools
D:\Xilinx\Vitis\2024.1\bin\xsct.bat _probe_jobs.tcl > probe_jobs_out.txt 2>&1
