@echo off
title PopZik
echo Quit PopZik first: right-click the green icon near the clock, then Quit.
echo This removes the companion and its Windows startup shortcut.
pause
del "%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\PopZik.lnk" 2>nul
cd /d "%LOCALAPPDATA%\PopZik" 2>nul || goto done
del PopZik.ps1 PopZik.vbs Debug.cmd LICENSE.txt etat.txt erreurs.txt wow-folder.txt 2>nul
:done
echo Done. You can also delete the PopZik and PopZik_Images folders in
echo World of Warcraft\_forever_\Interface\AddOns
pause
