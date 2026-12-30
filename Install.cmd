@echo off
title PopZik
set "DEST=%LOCALAPPDATA%\PopZik"
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%~dp0PopZik.ps1" (
    echo Please extract the whole zip first, then run Install.cmd again.
    echo Extrais d'abord tout le zip, puis relance Install.cmd.
    pause
    exit /b 1
)
if not exist "%DEST%" mkdir "%DEST%"
for %%F in (PopZik.ps1 PopZik.vbs Debug.cmd Uninstall.cmd LICENSE.txt) do copy /y "%~dp0%%F" "%DEST%\" >nul || goto failed
echo PopZik is installed in %DEST%
echo.
echo Start PopZik with Windows, so you never have to open it again?
echo Lancer PopZik avec Windows, pour ne plus jamais avoir a l'ouvrir ?
choice /c YON /m "Y / O = yes / oui, N = no / non"
if errorlevel 3 goto start
"%PS%" -NoProfile -Command "$l = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Startup')) 'PopZik.lnk')); $l.TargetPath = Join-Path $env:SystemRoot 'System32\wscript.exe'; $q = [string][char]34; $l.Arguments = $q + (Join-Path $env:DEST 'PopZik.vbs') + $q; $l.WorkingDirectory = $env:DEST; $l.Save()"
if errorlevel 1 echo Could not set it. Right-click the green triangle to do it later.
:start
echo.
echo PopZik starts now: look for the green triangle near the clock.
echo PopZik demarre : regarde le triangle vert pres de l'horloge.
echo If WoW is open, close it and start it again.
echo Si WoW est ouvert, ferme-le et relance-le.
"%SystemRoot%\System32\wscript.exe" "%DEST%\PopZik.vbs"
pause
exit /b 0
:failed
echo Copy failed. Nothing was started.
pause
exit /b 1
