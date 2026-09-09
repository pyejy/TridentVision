@echo off
echo MARK1_START
D:\Xilinx\Vitis\2024.1\bin\xsct.bat -eval "puts {HELLO_XSCT}; exit" > diag1.txt 2>&1
echo MARK2_rc=%ERRORLEVEL%
D:\Xilinx\Vitis\2024.1\bin\xsct.bat -h > diag2.txt 2>&1
echo MARK3_rc=%ERRORLEVEL%
