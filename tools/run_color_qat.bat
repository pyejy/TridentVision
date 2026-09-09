@echo off
set PROCESSOR_ARCHITECTURE=AMD64
cd /d "%~dp0"
python training\train_color.py --rect --data colorblocks2_fpga.yaml --epochs 40 --batch 64 --device cuda --workers 6 --name color7b_qat --lr 0.002 --qat --init training/runs/color7_qat/last.pt > training\runs\color7b_qat_console.log 2>&1
