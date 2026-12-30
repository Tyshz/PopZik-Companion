# PopZik Companion

The small Windows helper for the PopZik addon (World of Warcraft: Forever).
WoW addons cannot talk to other programs, so this script reads the current song
from Windows and draws it into image files that the addon displays.

## Install
1. Install the PopZik addon.
2. Close WoW.
3. Extract this whole zip, then double-click `Install.cmd`.
4. Answer **Y** to start PopZik with Windows: you will never have to open it again.
5. Wait for the green triangle near the clock, then start WoW.

To change your mind, right-click the triangle and use **Start with Windows**.

## Music note button
It opens the music app you use: the one playing, or the last one used (Spotify, Deezer or your
browser, for YouTube).
When the music changes, PopZik minimizes that app and brings you back to WoW.
Deezer is not tested yet.

## Shuffle button
It switches between shuffle (green) and in order (white). If the icon is very pale, your
player does not let Windows change it.

## Volume
The volume bar and the mute button change your music app in the Windows volume mixer.
The game sound does not change.

## What it does, exactly
- Reads the current song from Windows media controls. It makes no internet connection.
- Writes images to `Interface/AddOns/PopZik_Images`.
- To detect clicks on the popup buttons, it looks at a 40 x 8 pixel area in the
  top-left corner of the WoW window, only while WoW is in the foreground.
- Opens your music app or browser when you click the music note, then minimizes that app once
  the music changes.
- Changes the volume of your music app in Windows when you use the volume bar.
- Restarts itself when `PopZik.ps1` is updated.
- Never sends keys or clicks to the game, and never reads its memory.

Everything is plain text: open `PopZik.ps1` to read the code.

## Shortcuts
Ctrl+Shift+F9 / F10 / F11: previous / pause / next.

## Problems?
Quit PopZik, then run `Debug.cmd` in `%LOCALAPPDATA%\PopZik` and read the messages.
To remove PopZik, run `Uninstall.cmd` in the same folder.
