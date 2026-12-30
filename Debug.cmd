@echo off
title PopZik debug
cd /d "%~dp0"
echo Quit PopZik first (green icon near the clock). PRET means "ready".
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File ".\PopZik.ps1"
if exist erreurs.txt type erreurs.txt
pause
