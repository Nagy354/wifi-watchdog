@echo off
title WiFi Watchdog - Install
:: Ask for admin rights (needed to restart the adapter)
net session >nul 2>&1 || (powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs" & exit /b)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-task.ps1"
if errorlevel 1 echo Something went wrong - see the red text above.
echo.
pause
