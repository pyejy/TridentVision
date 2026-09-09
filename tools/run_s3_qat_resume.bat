@echo off
cd /d C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work
set PYTHONIOENCODING=utf-8
echo S3QAT_RESUME from ep82 last.pt %DATE% %TIME% >> training\runs\s3_qat_console.log
python training\train_fpga.py --data coco_fpga.yaml --epochs 100 --batch 64 --device cuda --workers 6 --name s3_qat --lambda-feat 1.0 --lambda-logit 0.25 --qat --resume training\runs\s3_qat\last.pt >> training\runs\s3_qat_console.log 2>&1
echo S3QAT_DONE >> training\runs\s3_qat_console.log
