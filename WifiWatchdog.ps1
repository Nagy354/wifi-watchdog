# WiFi Watchdog - restarts the TP-Link USB Wi-Fi adapter when it dies.
# Runs in the background (installed as a scheduled task by Install.bat).
# Log: C:\ProgramData\WifiWatchdog\watchdog.log

# ---- settings ----
$DevicePrefix   = 'USB\VID_2357&PID_011E'   # your TP-Link adapter (any USB port)
$CheckEvery     = 10     # seconds between checks
$FailsToRestart = 3      # failed checks in a row before restarting (3 x 10 s = 30 s)
$GraceAfter     = 45     # seconds to let it reconnect after a restart
$Backoff        = @(60, 180, 600)   # extra wait if restarts keep failing (1, 3, 10 min)
$PingTargets    = @('1.1.1.1', '8.8.8.8')
# -------------------

$Dir = Join-Path $env:ProgramData 'WifiWatchdog'
$Log = Join-Path $Dir 'watchdog.log'
New-Item -ItemType Directory -Force -Path $Dir | Out-Null

function Write-Log($msg) {
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    Add-Content -Path $Log -Value $line
    if ((Get-Item $Log).Length -gt 1MB) {
        Get-Content $Log -Tail 2000 | Set-Content "$Log.tmp"
        Move-Item "$Log.tmp" $Log -Force
    }
}

function Get-Dongle {
    Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId -like "$DevicePrefix*" } | Select-Object -First 1
}

function Get-DongleAdapter {
    Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue |
        Where-Object { $_.PnPDeviceID -like "$DevicePrefix*" } | Select-Object -First 1
}

function Test-Ping($target) {
    try { return [bool](Test-Connection -ComputerName $target -Count 1 -Quiet -ErrorAction Stop) }
    catch { return $false }
}

# Returns $null if everything is fine, otherwise the reason it looks broken.
# 'isp' means the dongle reaches the router but the internet is down: restarting won't help.
function Get-Problem {
    $dev = Get-Dongle
    if (-not $dev) { return 'adapter missing' }
    if ($dev.Status -ne 'OK') { return "adapter status $($dev.Status)" }

    $na = Get-DongleAdapter
    if (-not $na) { return 'no network adapter' }
    if ($na.Status -ne 'Up') { return "Wi-Fi $($na.Status)" }

    foreach ($t in $PingTargets) { if (Test-Ping $t) { return $null } }

    $gw = (Get-NetIPConfiguration -InterfaceIndex $na.ifIndex -ErrorAction SilentlyContinue).IPv4DefaultGateway.NextHop
    if ($gw -and (Test-Ping $gw)) { return 'isp' }
    return 'no connection'
}

function Restart-Dongle($reason) {
    $dev = Get-Dongle
    if (-not $dev) {
        Write-Log "Restart ($reason): adapter not found, rescanning devices"
        pnputil /scan-devices | Out-Null
        return
    }
    Write-Log "Restart ($reason): disabling $($dev.InstanceId)"
    pnputil /disable-device "$($dev.InstanceId)" | Out-Null
    Start-Sleep -Seconds 3
    pnputil /enable-device "$($dev.InstanceId)" | Out-Null
    Write-Log 'Restart: enabled again'
}

Write-Log 'Watchdog started'
Start-Sleep -Seconds 60   # give Windows time to connect after boot
$fails = 0
$failedRestarts = 0
$ispLogged = $false

while ($true) {
    $problem = Get-Problem

    if (-not $problem) {
        if ($failedRestarts -gt 0) { Write-Log 'Connection back' }
        $fails = 0; $failedRestarts = 0; $ispLogged = $false
    }
    elseif ($problem -eq 'isp') {
        # Router reachable, internet not: not the dongle's fault.
        if (-not $ispLogged) { Write-Log 'Internet down but router reachable - not restarting'; $ispLogged = $true }
        $fails = 0
    }
    else {
        $fails++
        if ($fails -ge $FailsToRestart) {
            Restart-Dongle $problem
            $fails = 0
            Start-Sleep -Seconds $GraceAfter
            $after = Get-Problem
            if ($after -and $after -ne 'isp') {
                $wait = $Backoff[[Math]::Min($failedRestarts, $Backoff.Count - 1)]
                $failedRestarts++
                Write-Log "Still not working after restart #$failedRestarts - waiting $wait s before trying again"
                Start-Sleep -Seconds $wait
            } else {
                Write-Log 'Connection back after restart'
                $failedRestarts = 0
            }
            continue
        }
    }
    Start-Sleep -Seconds $CheckEvery
}
