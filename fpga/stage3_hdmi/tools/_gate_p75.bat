@echo off
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools
call regress_live.bat 2 > gate_p75_fid2.txt 2>&1
call regress_live.bat 3 > gate_p75_fid3.txt 2>&1
call regress_live.bat 4 > gate_p75_fid4.txt 2>&1
call regress_live.bat 5 > gate_p75_fid5.txt 2>&1
echo GATE_P75_ALL_DONE > gate_p75_done.txt
