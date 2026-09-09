@echo off
rem TridentVision M1 定点 C 模型 build script (MSVC; 与 build.bat 同款手动环境)
set "MSVC=C:\Program Files\Microsoft Visual Studio\18\Community\VC\Tools\MSVC\14.51.36231"
set "SDK=C:\Program Files (x86)\Windows Kits\10"
set "SDKVER=10.0.26100.0"
set "PATH=%MSVC%\bin\Hostx64\x64;%PATH%"
set "INCLUDE=%MSVC%\include;%SDK%\Include\%SDKVER%\ucrt;%SDK%\Include\%SDKVER%\um;%SDK%\Include\%SDKVER%\shared"
set "LIB=%MSVC%\lib\x64;%SDK%\Lib\%SDKVER%\ucrt\x64;%SDK%\Lib\%SDKVER%\um\x64"
cl /nologo /utf-8 /std:c17 /O2 /wd 4267 /wd 4244 /wd 4305 /wd 4018 yolo26_fixed.c /Fe:yolo26_fixed.exe
if %ERRORLEVEL%==0 echo BUILD OK: yolo26_fixed.exe
