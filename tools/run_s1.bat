@echo off
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work
set PYTHONIOENCODING=utf-8
python training\train_fpga.py --data coco_fpga.yaml --epochs 100 --batch 64 --device cuda --workers 6 --name s1 --lambda-feat 1.0 --lambda-logit 0.25 > training\runs\s1_console.log 2>&1
echo S1_DONE >> training\runs\s1_console.log
