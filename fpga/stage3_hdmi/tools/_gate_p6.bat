@echo off
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools
call regress_live.bat 2 > gate_p6_fid2.txt 2>&1
call regress_live.bat 3 > gate_p6_fid3.txt 2>&1
call regress_live.bat 4 > gate_p6_fid4.txt 2>&1
call regress_live.bat 5 > gate_p6_fid5.txt 2>&1
echo GATE_P6_ALL_DONE > gate_p6_done.txt
