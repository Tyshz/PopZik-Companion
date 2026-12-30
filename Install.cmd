@echo off
title PopZik
set "DEST=%LOCALAPPDATA%\PopZik"
if not exist "%~dp0PopZik.ps1" (
    echo Please extract the whole zip first, then run Install.cmd again.
    pause
    exit /b 1
)
if not exist "%DEST%" mkdir "%DEST%"
for %%F in (PopZik.ps1 PopZik.vbs Debug.cmd Uninstall.cmd LICENSE.txt) do copy /y "%~dp0%%F" "%DEST%\" >nul || goto failed
echo PopZik is installed in %DEST%
echo It starts now: look for the green triangle near the clock.
echo Right-click it to start PopZik with Windows.
"%SystemRoot%\System32\wscript.exe" "%DEST%\PopZik.vbs"
pause
exit /b 0
:failed
echo Copy failed. Nothing was started.
pause
exit /b 1
