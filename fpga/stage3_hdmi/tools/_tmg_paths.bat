@echo off
set PROCESSOR_ARCHITECTURE=AMD64
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools
D:\Xilinx\Vivado\2024.1\bin\vivado.bat -mode tcl -source _tmg_paths.tcl -log tmg_paths_vivado.log -journal tmg_paths_vivado.jou
