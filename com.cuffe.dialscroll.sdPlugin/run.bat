@echo off
REM Lanceur du plugin Dial Scroll. Le logiciel Stream Deck appelle ce .bat
REM avec les arguments -port <port> -pluginUUID <uuid> -registerEvent <event> -info <json>.
REM On les transmet tels quels au script PowerShell.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0plugin.ps1" %*
