' ==============================================================================
' Uninstalls WhoWho Now Playing Sync from Windows Startup and stops the process
' ==============================================================================
Option Explicit

Dim WshShell, fso, startupFolder, targetVbs
Set WshShell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

startupFolder = WshShell.SpecialFolders("Startup")
targetVbs = startupFolder & "\WhoamiNowPlayingSync.vbs"

If fso.FileExists(targetVbs) Then
    fso.DeleteFile targetVbs, True
End If

' Terminate running process silently
WshShell.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command ""Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*now-playing-sync.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }""", 0, True

MsgBox "WhoWho Now Playing Sync has been uninstalled from Windows Startup.", 64, "WhoWho Sync Uninstalled"
