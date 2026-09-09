@echo off
call regress_live.bat 3 > gate_fid3_out.txt 2>&1
if errorlevel 1 exit /b 1
call regress_live.bat 4 > gate_fid4_out.txt 2>&1
if errorlevel 1 exit /b 1
call regress_live.bat 5 > gate_fid5_out.txt 2>&1
