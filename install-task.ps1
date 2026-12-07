# Called by Install.bat (already running as admin)
$dest = Join-Path $env:ProgramData 'WifiWatchdog'
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Copy-Item -Path (Join-Path $PSScriptRoot 'WifiWatchdog.ps1') -Destination $dest -Force

$script = Join-Path $dest 'WifiWatchdog.ps1'
$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""
$t = New-ScheduledTaskTrigger -AtStartup
$p = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)

Stop-ScheduledTask -TaskName 'WiFi Watchdog' -ErrorAction SilentlyContinue
Register-ScheduledTask -TaskName 'WiFi Watchdog' -Action $a -Trigger $t -Principal $p -Settings $s -Force | Out-Null
Start-ScheduledTask -TaskName 'WiFi Watchdog'
Write-Host ''
Write-Host 'WiFi Watchdog installed and running. It starts with Windows from now on.'
Write-Host "Log: $dest\watchdog.log"
