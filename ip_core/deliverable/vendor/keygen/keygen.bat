@echo off
rem keygen.bat -- TridentVision license key 生成（厂商内部专用，严禁外传）
rem 用法: keygen.bat <96bit指纹hex>        （正式路径：客户板上读出 FP0:FP1:FP2 拼接）
rem       keygen.bat --dna <57bitDNAhex>   （离线预知 DNA 时用）
setlocal
set HERE=%~dp0
if "%~1"=="" goto usage
if /i "%~1"=="--dna" (
    python "%HERE%prf_ref.py" --dna %~2
) else (
    python "%HERE%prf_ref.py" --fp %~1
)
goto end
:usage
echo 用法: keygen.bat ^<96bit指纹hex^>   或   keygen.bat --dna ^<57bitDNAhex^>
:end
endlocal
