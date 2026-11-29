' ==============================================================================
' Stops any running WhoWho Now Playing Sync background process
' ==============================================================================
Option Explicit

Dim WshShell
Set WshShell = CreateObject("WScript.Shell")

' Terminate powershell instances running now-playing-sync silently
WshShell.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command ""Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*now-playing-sync.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }""", 0, True

MsgBox "WhoWho Now Playing Sync background process has been stopped.", 64, "WhoWho Sync Stopped"
