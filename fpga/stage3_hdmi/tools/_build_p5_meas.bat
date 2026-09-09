@echo off
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi
python build_run_stage3_hdmi.py > build_p5_meas_out.txt 2>&1
echo BUILD_P5_MEAS_DONE > build_p5_meas_done.txt
