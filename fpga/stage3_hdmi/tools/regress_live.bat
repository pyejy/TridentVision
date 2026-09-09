@echo off
rem ============================================================================
rem regress_live.bat — 板端"实况对拍"多帧检查点（M5c 根因 #2/#3 修复后固化，验收③扩充）
rem   帧集（真实照片帧，渐变图对 silu 域顶/peadd 饱和均盲区）：
rem     fid=2 基线人脸近景 person0.7898  fid=3 多目标TV0.8546+双person  fid=4 person0.8193+双cls63
rem     fid=5 person0.8809+TV0.6498
rem   每帧三道：inject_score.tcl（INJ_FID 注入+同会话取注入帧 g_dets）→ check_live.py
rem   （CHECK_FID，inj_act vs C-fixed golden live_pts[fid]，134 点逐位）→ decode_gdets.py
rem   用法：regress_live.bat        全帧顺序跑（烧板后必过）
rem         regress_live.bat <fid>  单帧
rem   判定：每帧 check_live PASS=134 FAIL=0；person_best 与 C-fixed 同分同框。
rem ============================================================================
set PROCESSOR_ARCHITECTURE=AMD64
set TOOLS=C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\tools
set PYTOOLS=C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3\tools
cd /d %TOOLS%
if "%1"=="" goto :all
call :frame %1
exit /b %errorlevel%

:all
for %%f in (2 3 4 5) do (
  call :frame %%f
  if errorlevel 1 (echo REGRESS-LIVE FAILED fid=%%f & exit /b 1)
)
echo ======== REGRESS-LIVE ALL FRAMES PASS ========
exit /b 0

:frame
set FID=%1
set INJ_FID=%FID%
set CHECK_FID=%FID%
echo ==== fid=%FID% [1/3] inject + catch（单会话，注入帧 g_dets）====
call D:\Xilinx\Vitis\2024.1\bin\xsct.bat inject_score.tcl
if errorlevel 1 (echo REGRESS-LIVE: inject 失败 fid=%FID% & exit /b 1)
if "%FID%"=="2" (set GN=live_pts) else (set GN=live_pts%FID%)
echo ==== fid=%FID% [2/3] 实况 134 点对拍（golden=%GN% C-fixed）====
python %PYTOOLS%\check_live.py
if errorlevel 1 (echo REGRESS-LIVE: 134 点对拍失败 fid=%FID% & exit /b 1)
echo ==== fid=%FID% [3/3] 注入帧检测结果 ====
python %PYTOOLS%\decode_gdets.py %TOOLS%\..\dumps\inj_gdets%FID%.bin
echo ---- fid=%FID% PASS ----
goto :eof
