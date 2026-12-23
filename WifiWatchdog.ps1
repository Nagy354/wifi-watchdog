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

# One full health check. Runs in its own runspace (see Invoke-WithTimeout), so it
# has to be self-contained: it gets the device prefix and ping targets as arguments.
# Returns $null if everything is fine, otherwise the reason it looks broken.
# 'isp' means the dongle reaches the router but the internet is down: restarting won't help.
$CheckScript = {
    param($DevicePrefix, $PingTargets)
    function Test-Ping($target) {
        try {
            $p = New-Object System.Net.NetworkInformation.Ping
            $r = $p.Send($target, 1500)
            $p.Dispose()
            return $r.Status -eq 'Success'
        } catch { return $false }
    }
    $dev = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId -like "$DevicePrefix*" } | Select-Object -First 1
    if (-not $dev) { return 'adapter missing' }
    if ($dev.Status -ne 'OK') { return "adapter status $($dev.Status)" }

    $na = Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue |
        Where-Object { $_.PnPDeviceID -like "$DevicePrefix*" } | Select-Object -First 1
    if (-not $na) { return 'no network adapter' }
    if ($na.Status -ne 'Up') { return "Wi-Fi $($na.Status)" }

    foreach ($t in $PingTargets) { if (Test-Ping $t) { return $null } }

    $gw = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex $na.ifIndex -ErrorAction SilentlyContinue |
        Select-Object -First 1).NextHop
    if ($gw -and (Test-Ping $gw)) { return 'isp' }
    return 'no connection'
}

# Runs a script block in its own runspace with a time limit, so one hung Windows
# call can never freeze the watchdog. Returns $TimedOut when the limit is hit.
$TimedOut = '__timed_out__'
function Invoke-WithTimeout([scriptblock]$Block, [object[]]$Arguments = @(), [int]$Seconds = 30) {
    $ps = [PowerShell]::Create()
    $null = $ps.AddScript($Block.ToString())
    foreach ($a in $Arguments) { $null = $ps.AddArgument($a) }
    $h = $ps.BeginInvoke()
    if ($h.AsyncWaitHandle.WaitOne($Seconds * 1000)) {
        try { $out = $ps.EndInvoke($h) | Select-Object -Last 1 } catch { $out = 'check failed' }
        $ps.Dispose()
        return $out
    }
    # Stop() can itself block on a hung native call, so don't wait for it
    $null = $ps.BeginStop($null, $null)
    return $TimedOut
}

function Get-Problem {
    $r = Invoke-WithTimeout $CheckScript @($DevicePrefix, $PingTargets)
    if ($r -eq $TimedOut) { return 'check timed out' }
    return $r
}

function Get-DongleId {
    $r = Invoke-WithTimeout {
        param($DevicePrefix)
        (Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
            Where-Object { $_.InstanceId -like "$DevicePrefix*" } | Select-Object -First 1).InstanceId
    } @($DevicePrefix)
    if ($r -eq $TimedOut) { return $null }
    return $r
}

# Runs pnputil but gives up after $Seconds so a stuck driver can't freeze the watchdog
function Invoke-Pnputil([string]$Arguments, [int]$Seconds = 30) {
    $p = Start-Process -FilePath 'pnputil.exe' -ArgumentList $Arguments -WindowStyle Hidden -PassThru
    if (-not $p.WaitForExit($Seconds * 1000)) {
        try { $p.Kill() } catch {}
        Write-Log "pnputil $Arguments did not finish in $Seconds s"
    }
}

function Restart-Dongle($reason) {
    $id = Get-DongleId
    if (-not $id) {
        Write-Log "Restart ($reason): adapter not found, rescanning devices"
        Invoke-Pnputil '/scan-devices'
        return
    }
    Write-Log "Restart ($reason): disabling $id"
    Invoke-Pnputil "/disable-device `"$id`""
    Start-Sleep -Seconds 3
    Invoke-Pnputil "/enable-device `"$id`""
    Write-Log 'Restart: enabled again'
}

# The tests load the functions above without starting the loop
if ($env:WIFIWATCHDOG_TEST) { return }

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
                Write-Log "After restart: $after"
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
