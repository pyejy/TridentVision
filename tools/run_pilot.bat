@echo off
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work
set PYTHONIOENCODING=utf-8
python training\train_fpga.py --data coco_fpga.yaml --epochs 5 --batch 64 --device cuda --workers 4 --name pilot --subset 2000 --lambda-feat 1.0 --lambda-logit 0.5 > training\runs\pilot_console.txt 2>&1
echo PILOT_DONE >> training\runs\pilot_console.txt
