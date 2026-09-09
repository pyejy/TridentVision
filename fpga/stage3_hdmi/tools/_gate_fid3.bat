@echo off
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools
call regress_live.bat 3 > gate_1cA_fid3.txt 2>&1
call regress_live.bat 2 > gate_1cA_fid2.txt 2>&1
