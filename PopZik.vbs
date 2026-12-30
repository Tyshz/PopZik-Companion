' Starts PopZik without opening a window. If it fails, use Debug.cmd.
Dim shell, dossier, ps
Set shell = CreateObject("WScript.Shell")
dossier = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
ps = shell.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe"
shell.Run """" & ps & """ -NoProfile -STA -ExecutionPolicy Bypass -File """ & dossier & "\PopZik.ps1""", 0, False
