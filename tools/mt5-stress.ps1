<#
.SYNOPSIS
    Compile, deploy and RUN the MT5 runtime stress harness - one command.

.DESCRIPTION
    The mirror of MT4's `compile-th3.ps1 -Stress`. It:
      1. compiles tests\TH3_Stress_Test.mq5 (the REAL include chain),
      2. copies the .ex5 into the running instance's MQL5\Scripts\,
      3. writes an MT5 "Configuration at Startup" file whose [StartUp]
         section launches the script on a fresh chart,
      4. gracefully closes the terminal, launches it on that config,
      5. waits for the harness's FLUSHED TH5Stress.done marker (the Experts
         journal is RAM-buffered and can be empty minutes after a green run),
      6. grades the flushed biotak_diag_STRESS_*.txt verdict lines,
      7. brings the user's own terminal back with its own charts.

    A run that never reaches its marker inside the timeout FAILS the gate:
    a harness that stops answering IS the defect it was written to find.

    Usage:
      powershell -NoProfile -ExecutionPolicy Bypass -File tools\mt5-stress.ps1
      powershell -NoProfile -ExecutionPolicy Bypass -File tools\mt5-stress.ps1 -PrepareOnly
#>
[CmdletBinding()]
param(
    [string]$TerminalHash = "D0694EE1816B0E3A2D24B3606A663CE8",
    [string]$Symbol = "EURUSDb",
    [string]$Period = "M1",
    [ValidateRange(30, 900)][int]$TimeoutSec = 240,
    [switch]$PrepareOnly,
    [switch]$SkipCompile
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$harnessSrc = Join-Path $root 'tests\TH3_Stress_Test.mq5'
$harnessEx5 = Join-Path $root 'tests\TH3_Stress_Test.ex5'
$logDir = Join-Path $root 'build-logs'
$reportDir = Join-Path $logDir 'stress'
if (-not (Test-Path $reportDir)) { New-Item -ItemType Directory -Path $reportDir -Force | Out-Null }

$termRoot = Join-Path $env:APPDATA "MetaQuotes\Terminal\$TerminalHash"
$originFile = Join-Path $termRoot 'origin.txt'
if (-not (Test-Path $originFile)) { throw "terminal data folder not found: $termRoot" }
$exe = Join-Path ((Get-Content $originFile).Trim()) 'terminal64.exe'
if (-not (Test-Path $exe)) { throw "terminal exe not found: $exe" }

# The duplicate-proxy trap (tools/mt5-build.ps1 carries the same fix): a
# case-insensitive Start-Process environment cannot hold both HTTPS_PROXY
# spellings, and the child dies before it writes anything.
foreach ($n in @('http_proxy', 'https_proxy', 'no_proxy', 'all_proxy')) {
    if (Test-Path "Env:$n") { Remove-Item "Env:$n" -Force }
}

# ---- 1. compile the harness (the real include chain) -----------------------
if (-not $SkipCompile) {
    Write-Host "=== STRESS: compile harness ==="
    & (Join-Path $PSScriptRoot 'mt5-build.ps1') -Source $harnessSrc -NoRestart -Tag 'stress'
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) { throw "harness compile failed (exit $LASTEXITCODE)" }
}
if (-not (Test-Path $harnessEx5)) { throw "no harness .ex5 at $harnessEx5" }

# ---- 2. deploy into the instance that will RUN it --------------------------
$scripts = Join-Path $termRoot 'MQL5\Scripts'
if (-not (Test-Path $scripts)) { New-Item -ItemType Directory -Path $scripts -Force | Out-Null }
Copy-Item -LiteralPath $harnessEx5 -Destination (Join-Path $scripts 'TH3_Stress_Test.ex5') -Force
Write-Host "  harness deployed: $scripts\TH3_Stress_Test.ex5"

# ---- 3. an EMPTY chart profile + the startup config ------------------------
# The user's real profile holds live charts with TH3 running. If the stress
# terminal opens those, their OnCalculate/OnTimer/CoopPump compete with the
# harness on the SAME terminal thread and the measured "bottleneck" is just
# the other chart's work (measured 2026-11-22: S6 2368ms, S7 1801ms with
# objs=0 while two live charts logged [W][PERF]). So the stress instance gets
# its OWN empty profile: no user charts, no indicators, one clean chart that
# the [StartUp] section opens for the script. The user's `default` profile
# is never touched and is restored when their terminal relaunches.
$profiles = Join-Path $termRoot 'MQL5\profiles\charts'
$emptyProfile = 'TH3StressEmpty'
$emptyDir = Join-Path $profiles $emptyProfile
if (-not (Test-Path $emptyDir)) { New-Item -ItemType Directory -Path $emptyDir -Force | Out-Null }
# Assert it is empty; never accept a profile that could carry user charts.
$leftovers = @(Get-ChildItem -LiteralPath $emptyDir -Force -ErrorAction SilentlyContinue)
if ($leftovers.Count -gt 0) {
    throw "stress profile $emptyDir is not empty ($($leftovers.Count) files); refusing to run on a shared profile"
}

# The terminal's DEFAULT chart template carries a live TH3 indicator. The
# [StartUp] chart applies that template before the script runs, so without an
# override TWO TH3 copies share the test chart: the second one sees 400+ test
# objects and spends 15 s per event locking the whole chart thread (measured
# 2026-11-22, journal `[W][PERF] chart event UNKNOWN(id=7) ... indicator=15328`).
# A blank template (no indicators, no objects) is built next to the profile and
# passed as [StartUp] Template, so the harness measures ITSELF, not a sibling.
$templates = Join-Path $termRoot 'MQL5\Profiles\Templates'
$blankTplPath = Join-Path $templates 'TH3StressBlank.tpl'
$srcTpl = Join-Path $templates 'default.tpl'
if (-not (Test-Path -LiteralPath $srcTpl)) { throw "cannot build a blank template: $srcTpl is missing" }
$tplText = Get-Content -LiteralPath $srcTpl -Raw
$tplText = [regex]::Replace($tplText, '(?s)<indicator>.*?</indicator>\s*', '')
$tplText = [regex]::Replace($tplText, '(?s)<object>.*?</object>\s*', '')
Set-Content -LiteralPath $blankTplPath -Value $tplText -Encoding UTF8
Write-Host "  blank chart template: $blankTplPath"

$config = Join-Path $reportDir 'th3-stress.ini'
$ini = @(
    '[StartUp]',
    'Script=TH3_Stress_Test',
    "Symbol=$Symbol",
    "Period=$Period",
    'Template=TH3StressBlank'
)
Set-Content -LiteralPath $config -Value $ini -Encoding ASCII
Write-Host "  config: $config (Symbol=$Symbol Period=$Period, isolated profile=$emptyProfile)"

$marker = Join-Path $termRoot "MQL5\Files\TH5Stress.done"
$diagDir = Join-Path $termRoot 'MQL5\Files'

if ($PrepareOnly) {
    Write-Host "`nPREPARE ONLY. To run:"
    Write-Host "  & '$exe' /config:`"$config`""
    exit 0
}

# ---- 4. capture how the terminal was running, close it gracefully ---------
$starts = @()
Get-CimInstance Win32_Process -Filter "Name='terminal64.exe'" -ErrorAction SilentlyContinue | ForEach-Object {
    $p = $_
    $pExe = $p.ExecutablePath
    if (-not $pExe) { try { $pExe = (Get-Process -Id $p.ProcessId -ErrorAction Stop).Path } catch {} }
    if (-not $pExe) { return }
    $cmd = [string]$p.CommandLine
    $args = ""
    $q = '"' + $pExe + '"'
    if ($cmd.StartsWith($q)) { $args = $cmd.Substring($q.Length).Trim() }
    elseif ($cmd.StartsWith($pExe)) { $args = $cmd.Substring($pExe.Length).Trim() }
    $starts += @{ Exe = $pExe; Args = $args }
}
Write-Host "  captured $($starts.Count) terminal start(s)"

# Stale channels from a previous run must never answer for this one.
foreach ($f in @($marker) + @(Get-ChildItem -LiteralPath $diagDir -Filter 'biotak_diag_STRESS_*.txt' -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })) {
    if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}

$procs = @(Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
foreach ($p in $procs) {
    Write-Host "  closing pid $($p.Id) ..."
    if (-not $p.CloseMainWindow()) { throw "pid $($p.Id) has no main window; refusing to force-kill" }
}
$deadline = (Get-Date).AddSeconds(90)
do {
    Start-Sleep -Milliseconds 500
    $alive = @(Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
} while ($alive.Count -gt 0 -and (Get-Date) -lt $deadline)
if ($alive.Count -gt 0) { throw "terminal did not close in 90 s (a modal dialog may be open); left untouched" }
Write-Host "  closed cleanly"

# ---- 5. launch on the stress config ---------------------------------------
$launchedAt = Get-Date
# /profile:<name> (MetaTrader 5 command-line key) keeps the user's saved
# charts out of this instance. Without it the default profile's two live TH3
# charts opened alongside the harness and corrupted its timing.
$stressArgs = "/profile:$emptyProfile /config:`"$config`""
Start-Process -FilePath $exe -ArgumentList $stressArgs -WorkingDirectory (Split-Path $exe)
Start-Sleep -Seconds 3
$booted = @(Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
if ($booted.Count -eq 0) {
    Write-Host "  direct launch produced no process - brokering through Task Scheduler"
    $taskName = "BiotakStressLaunch"
    $act = New-ScheduledTaskAction -Execute $exe -Argument $stressArgs -WorkingDirectory (Split-Path $exe)
    $pr = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive
    Register-ScheduledTask -TaskName $taskName -Action $act -Principal $pr -Force | Out-Null
    Start-ScheduledTask -TaskName $taskName
    Start-Sleep -Seconds 3
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
}

# ---- 6. wait on the flushed marker ----------------------------------------
Write-Host "  launched; waiting up to ${TimeoutSec}s for TH5Stress.done ..."
$deadline = (Get-Date).AddSeconds($TimeoutSec)
$done = $false
do {
    Start-Sleep -Milliseconds 700
    if (Test-Path -LiteralPath $marker) {
        $txt = ""
        try { $txt = (Get-Content -LiteralPath $marker -Raw -ErrorAction SilentlyContinue) } catch {}
        if ($txt -and $txt.Trim()) { $done = $true; break }
    }
} while (-not $done -and (Get-Date) -lt $deadline)

# ---- 7. collect the flushed verdict ---------------------------------------
$lines = @()
# The harness's flushed file holds the BARE verdict lines (StVerdictEmit
# writes `line`; only Print() adds the "[STRESS] " prefix). Every line in a
# biotak_diag_STRESS_* file written by THIS launch is this run's verdict.
foreach ($df in @(Get-ChildItem -LiteralPath $diagDir -Filter 'biotak_diag_STRESS_*.txt' -File -ErrorAction SilentlyContinue |
                  Where-Object { $_.LastWriteTime -ge $launchedAt.AddSeconds(-5) } | Sort-Object LastWriteTime)) {
    foreach ($raw in @(Get-Content -LiteralPath $df.FullName -ErrorAction SilentlyContinue)) {
        $t = $raw.Trim()
        if (-not $t) { continue }
        $at = $t.IndexOf('[STRESS] ')
        $lines += $(if ($at -ge 0) { $t.Substring($at) } else { '[STRESS] ' + $t })
    }
}
# Fallback: if the flushed file was refused, the journal still carries the
# Print() lines with their prefix (RAM-buffered, but present by marker time).
if ($lines.Count -eq 0) {
    $mqlLogDir = Join-Path $termRoot 'MQL5\logs'
    $today = (Get-Date).ToString('yyyyMMdd') + '.log'
    $jf = Join-Path $mqlLogDir $today
    if (Test-Path -LiteralPath $jf) {
        foreach ($raw in @(Get-Content -LiteralPath $jf -ErrorAction SilentlyContinue)) {
            $at = $raw.IndexOf('[STRESS] ')
            if ($at -ge 0) { $lines += $raw.Substring($at).Trim() }
        }
        # Only THIS launch's run: keep from the last "begin bars=" onward.
        $begins = @(0..($lines.Count - 1) | Where-Object { $lines[$_] -match 'begin bars=' })
        if ($begins.Count -gt 0) { $lines = @($lines[$begins[-1]..($lines.Count - 1)]) }
    }
}
$report = Join-Path $reportDir 'TH5Stress-report.txt'
$lines | Set-Content -LiteralPath $report -Encoding UTF8
$markerText = ""
if (Test-Path -LiteralPath $marker) { $markerText = (Get-Content -LiteralPath $marker -Raw).Trim() }

# ---- 8. bring the user's terminal back ------------------------------------
# The stress terminal was launched with /config; a graceful close of ITS
# window ends that one-off instance. We then restart the user's own terminal
# the way it was running before the run (the captured exe + args), or bare if
# it was not running. This must never leave the user with no terminal.
$stressProcs = @(Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
foreach ($p in $stressProcs) { try { $null = $p.CloseMainWindow() } catch {} }
if ($stressProcs.Count -gt 0) {
    $deadline = (Get-Date).AddSeconds(30)
    do {
        Start-Sleep -Milliseconds 500
        $alive = @(Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
    } while ($alive.Count -gt 0 -and (Get-Date) -lt $deadline)
    if ($alive.Count -gt 0) {
        Write-Host "  stress terminal did not close in 30 s; leaving it running" -ForegroundColor Yellow
    }
}

$now = @(Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
if ($now.Count -eq 0) {
    if ($starts.Count -gt 0) {
        foreach ($s in $starts) {
            if ($s.Args) { Start-Process -FilePath $s.Exe -ArgumentList $s.Args -WorkingDirectory (Split-Path $s.Exe) }
            else { Start-Process -FilePath $s.Exe -WorkingDirectory (Split-Path $s.Exe) }
        }
        Write-Host "  user's terminal relaunched ($($starts.Count) instance(s))"
    } else {
        # The user's terminal was not running before the test. Launch it bare
        # anyway: a stress run closes whatever it opened, and leaving a dark
        # desktop behind reads as a crash. Its own profile restores as usual.
        Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe)
        Write-Host "  terminal relaunched bare (it was closed before the test)"
    }
} else {
    Write-Host "  terminal still running ($($now.Count)); left as-is"
}

# ---- 9. grade --------------------------------------------------------------
Write-Host ""
Write-Host "=== STRESS VERDICT ==="
if (-not $done) {
    Write-Host "  [FAIL] no TH5Stress.done marker within ${TimeoutSec}s - the harness stopped answering" -ForegroundColor Red
    Write-Host "  report: $report"
    exit 1
}
Write-Host "  marker: $markerText"
foreach ($l in $lines) { Write-Host "  $l" }
$bad = @($lines | Where-Object { $_ -match 'verdict=HANG|verdict=SLOW|verdict=FAIL|SKIP' })
$result = @($lines | Where-Object { $_ -match 'RESULT fail=' })
if ($bad.Count -gt 0 -or $result.Count -eq 0) {
    Write-Host "  [FAIL] stress run has hangs/skips or no RESULT line" -ForegroundColor Red
    exit 1
}
Write-Host "  [PASS] $($result[0])" -ForegroundColor Green
Write-Host "  report: $report"
