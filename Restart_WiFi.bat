@echo off
Title TP-Link Fix
echo ----------------------------------------------------
echo Restarting TP-Link Adapter
echo ----------------------------------------------------

:: The Device Instance Path: USB\VID_2357&PID_011E\00E04C000001
echo Disabling...
pnputil /disable-device "USB\VID_2357&PID_011E\00E04C000001"

timeout /t 3 /nobreak >nul

echo Enabling...
pnputil /enable-device "USB\VID_2357&PID_011E\00E04C000001"

echo ----------------------------------------------------
echo Restart complete.
echo ----------------------------------------------------
exit