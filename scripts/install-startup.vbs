' ==============================================================================
' WhoWho Now Playing Sync - 1-Click Silent Windows Startup Installer
' Zero PowerShell / Command Prompt windows ever needed!
' ==============================================================================
Option Explicit

Dim WshShell, fso, startupFolder, targetVbs, scriptDir, sourceVbs

Set WshShell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

startupFolder = WshShell.SpecialFolders("Startup")
targetVbs = startupFolder & "\WhoamiNowPlayingSync.vbs"
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
sourceVbs = scriptDir & "\start-background-sync.vbs"

If Not fso.FileExists(sourceVbs) Then
    sourceVbs = "c:\Users\pearl\Downloads\whowho\scripts\start-background-sync.vbs"
End If

If fso.FileExists(sourceVbs) Then
    fso.CopyFile sourceVbs, targetVbs, True
    ' Launch immediately with wscript (100% invisible, no CMD/PowerShell window)
    WshShell.Run "wscript.exe """ & targetVbs & """", 0, False
    MsgBox "WhoWho Now Playing Sync is now running silently in the background!" & vbCrLf & vbCrLf & _
           "✔ Automatically starts when your PC turns on" & vbCrLf & _
           "✔ Zero PowerShell or Command Prompt windows ever needed" & vbCrLf & _
           "✔ Real-time sync for Spotify, YouTube Music, Apple Music & BitChord" & vbCrLf & vbCrLf & _
           "Startup path: " & targetVbs, _
           64, "WhoWho Background Sync Installed"
Else
    MsgBox "Could not find start-background-sync.vbs at:" & vbCrLf & sourceVbs, 16, "Installation Error"
End If
