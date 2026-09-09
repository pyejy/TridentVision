@echo off
rem run_xsct.bat - call xsct inside pure cmd with redirection (MSYS pipe eats output)
rem usage: MSYS2_ARG_CONV_EXCL='*' cmd /c run_xsct.bat <script.tcl> <out.txt>
cd /d %~dp0
D:\Xilinx\Vitis\2024.1\bin\xsct.bat %1 > %2 2>&1
echo BAT_RC=%ERRORLEVEL%
