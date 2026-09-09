@echo off
rem YOLO26 pure-C build script (MSVC; manual env because vcvars is broken on this machine)
set "MSVC=C:\Program Files\Microsoft Visual Studio\18\Community\VC\Tools\MSVC\14.51.36231"
set "SDK=C:\Program Files (x86)\Windows Kits\10"
set "SDKVER=10.0.26100.0"
set "PATH=%MSVC%\bin\Hostx64\x64;%PATH%"
set "INCLUDE=%MSVC%\include;%SDK%\Include\%SDKVER%\ucrt;%SDK%\Include\%SDKVER%\um;%SDK%\Include\%SDKVER%\shared"
set "LIB=%MSVC%\lib\x64;%SDK%\Lib\%SDKVER%\ucrt\x64;%SDK%\Lib\%SDKVER%\um\x64"
cl /nologo /utf-8 /O2 /fp:fast /arch:AVX2 /wd 4267 /wd 4244 /wd 4305 /wd 4018 yolo26.c /Fe:yolo26.exe
if %ERRORLEVEL%==0 echo BUILD OK: yolo26.exe
