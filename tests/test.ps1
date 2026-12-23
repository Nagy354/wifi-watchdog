# Runs on GitHub's Windows machines (no USB dongle there), so nothing here touches a real adapter.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$script:failed = 0
function Check($name, $ok) {
    if ($ok) { Write-Host "PASS  $name" } else { Write-Host "FAIL  $name"; $script:failed++ }
}

# 1. Every script parses
Get-ChildItem $root -Filter *.ps1 | ForEach-Object {
    $errs = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$errs)
    $errs | ForEach-Object { Write-Host $_ }
    Check "$($_.Name) has no syntax errors" ($errs.Count -eq 0)
}

# 2. Load the functions without starting the loop
$env:WIFIWATCHDOG_TEST = '1'
. (Join-Path $root 'WifiWatchdog.ps1')
$ErrorActionPreference = 'Continue'   # same as the real run

# 3. The time limit works: a stuck call must not freeze the watchdog
$sw = [Diagnostics.Stopwatch]::StartNew()
$r = Invoke-WithTimeout { Start-Sleep -Seconds 60 } @() 3
Check 'a stuck call is given up on' ($r -eq $TimedOut)
Check 'and it is given up on quickly' ($sw.Elapsed.TotalSeconds -lt 15)

# 4. Results and arguments get through
Check 'a normal result comes back' ((Invoke-WithTimeout { param($a, $b) $a + $b } @(2, 3)) -eq 5)
Check 'a healthy check returns nothing' (-not (Invoke-WithTimeout { return $null }))
Check 'a list argument stays a list' ((Invoke-WithTimeout { param($p, $t) "$p/$($t.Count)" } @('x', $PingTargets)) -eq "x/$($PingTargets.Count)")

# 5. Without the dongle it reports the right problem
Check 'missing adapter is detected' ((Get-Problem) -eq 'adapter missing')
Check 'no device id when it is missing' (-not (Get-DongleId))

# 6. pnputil runs through the wrapper (read-only command)
Invoke-Pnputil '/enum-devices /class Net' 30
Check 'pnputil wrapper returns' $true

# 7. Log file is written
Write-Log 'test line'
Check 'log line is written' ((Get-Content $Log -Tail 1) -like '*test line')

if ($script:failed) { Write-Host "$script:failed check(s) failed"; exit 1 }
Write-Host 'All checks passed'
