@echo off
title WiFi Watchdog - Uninstall
net session >nul 2>&1 || (powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs" & exit /b)
powershell -NoProfile -Command "Stop-ScheduledTask -TaskName 'WiFi Watchdog' -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName 'WiFi Watchdog' -Confirm:$false -ErrorAction SilentlyContinue; Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { $_.CommandLine -like '*WifiWatchdog.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"
rmdir /S /Q "%ProgramData%\WifiWatchdog" 2>nul
echo WiFi Watchdog removed.
pause
