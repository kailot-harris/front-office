<#
.SYNOPSIS
    Tests for the slot A alert (run_slot_a.ps1) and the live freshness wrapper
    (run_freshness_check.ps1).

.DESCRIPTION
    1. Get-SlotAFailures against real excerpts of NBA's pipeline_execution.log
       (the 2026-12-09 assertion G block and the 2026-12-10 checkout-guard
       exit 3), plus healthy and off-season runs.
    2. Get-FreshnessFailures against check_live_freshness.mjs --json output.
    3. Forced failure, end to end, with -DryRun so nothing is posted:
       - Windows only: run_slot_a.ps1 runs a stand-in schedule_daily.bat that
         appends a [FAIL] G line and a GATE BLOCKED line to its log and exits
         0, as NBA's does; the wrapper must print the alert naming the sport,
         the assertion and the log.
       - run_freshness_check.ps1 against the fixture site at a time when NBA
         is stale; it must print the alert and exit 1. Needs node.

    4. The slot marker (NBA_analytics#600), Windows only: the script slot A
       starts reads FRONT_OFFICE_SLOT=A; the same script started by slots B and
       C reads B or C, also from one parent shell and when that shell already
       holds an A; nothing is left behind in the shell, user or machine
       environment.

    5. The missed-forecast alert (NBA_analytics#600): Get-MissedForecasts on
       the lines NBA prints, and end to end on Windows, both as a dry run and
       through the real posting path with the posting command replaced.

    6. The owed model refresh (NFL_analytics#547), Windows only: a good
       morning run clears the marker slots B and C leave, and only then.

    No alert can leave this test. From section 3 on, the webhook variables are
    cleared, HOME points at an empty folder (so ~/.Renviron is not read) and
    Invoke-RestMethod is replaced by a counter. A forced slot failure shows it.

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_run_slot_a.ps1
    Runs with Windows PowerShell 5.1 or PowerShell 7 (CI: pwsh on ubuntu).
#>
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$script:failures = 0
function Assert-That {
    param([string] $Label, [bool] $Condition, [string] $Detail = '')
    if ($Condition) { Write-Host "[PASS] $Label" }
    else { Write-Host "[FAIL] $Label$(if ($Detail) { "`n       $Detail" })"; $script:failures++ }
}

$onWindows = [System.IO.Path]::DirectorySeparatorChar -eq '\'
$psExe = (Get-Process -Id $PID).Path
$slotA = Join-Path $PSScriptRoot 'run_slot_a.ps1'
$freshness = Join-Path $PSScriptRoot 'run_freshness_check.ps1'

# Dot-source both (their main blocks do not run when dot-sourced). run_slot_a's
# mandatory -Sport is satisfied here.
. $slotA -Sport nba
. $freshness

# --- 1. Slot A log parsing -------------------------------------------------

$gateBlocked = @'
-- Assertions --
  [PASS] D. stage [WARN]/[FAIL] scan of the pipeline log - 1 stage warning(s) surfaced (reported, non-fatal)
               clutch_leverage_metrics.json
  [FAIL] G. web dataset contracts & components (vitest node + jsdom) - payload FAILS the contract or component suite; publishing it would ship the defect - 442/442 passed
    FAIL  Dataset contracts, invariants & drift (vitest/node) 8.3s
>>> publish_web: NBA_DISCORD_WEBHOOK / DISCORD_WEBHOOK_URL not set; skipping Discord notification (status=BLOCKED (Assertion Failed), slate=8, total_games=1231, warnings=1).
------------------------------------------------------------------
[ERROR] Publish gate FAILED with exit code 1 in mode LIVE PUBLISH.
[ERROR] Read the "-- Assertions --" block above: every failing assertion
NBA WEB PUBLISH GATE BLOCKED: Wed 12/09/2026  9:24:34.50
'@
$f = @(Get-SlotAFailures -Sport nba -LogText $gateBlocked -ExitCode 0)
Assert-That 'a blocked gate with exit 0 still fails (NBA exits with the pipeline code)' ($f.Count -eq 1) ($f -join ' | ')
Assert-That 'the failure names the sport and the assertion' ($f[0] -eq 'nba publish gate assertion G failed (web dataset contracts & components (vitest node + jsdom))') $f[0]
Assert-That 'a stage FAIL line without an assertion id is not counted' (-not ($f -join ' ' -match 'invariants'))
Assert-That 'the D [PASS] line mentioning [FAIL] is not counted' (-not ($f -join ' ' -match 'assertion D'))

$guard = @'
[GUARD] Pre-guard branch: main
[ERROR] schedule_daily.bat: "git stash -u" FAILED on branch "main". Newest stash is now 37c5e7e8 (before this run: 7168bf9c).
[ERROR] Refusing to touch this checkout further. Pipeline NOT run.
'@
$f = @(Get-SlotAFailures -Sport nba -LogText $guard -ExitCode 3)
Assert-That 'a non-zero exit fails with the first [ERROR] line as the reason' ($f.Count -eq 1 -and $f[0] -like 'nba slot A run exited 3: schedule_daily.bat: "git stash -u" FAILED on branch "main".*') ($f -join ' | ')

$pushFailed = "[ERROR] Publish gate FAILED with exit code 1 in mode LIVE PUBLISH.`nNFL WEB PUBLISH GATE BLOCKED: Thu"
$f = @(Get-SlotAFailures -Sport nfl -LogText $pushFailed -ExitCode 1)
Assert-That 'a blocked gate with no [FAIL] line (push failed) is reported' ($f.Count -eq 2 -and $f[0] -like 'nfl publish gate blocked*') ($f -join ' | ')

$mlb = "[ERROR] [schedule_weekly_offseason.bat] tools/publish_web.R failed with exit code 1.`n  [FAIL] A. artifact mtime - 3 file(s) older than run start"
$f = @(Get-SlotAFailures -Sport mlb -LogText $mlb -ExitCode 1)
Assert-That "MLB's publish_web.R failure wording is recognised" ($f[0] -eq 'mlb publish gate assertion A failed (artifact mtime)') ($f -join ' | ')

$healthy = "  [PASS] A. artifact mtime - ok`n[OK] Publish gate passed in mode LIVE PUBLISH.`nNBA WEB PUBLISH GATE COMPLETED: Thu"
Assert-That 'a healthy run raises nothing' (@(Get-SlotAFailures -Sport nba -LogText $healthy -ExitCode 0).Count -eq 0)

$offseason = "[SKIPPED] Current month 08 is outside the NBA season window (October-June)."
Assert-That 'an off-season skip raises nothing' (@(Get-SlotAFailures -Sport nba -LogText $offseason -ExitCode 0).Count -eq 0)
Assert-That 'an empty log with exit 0 raises nothing' (@(Get-SlotAFailures -Sport nba -LogText '' -ExitCode 0).Count -eq 0)

# --- 1b. Missed-forecast lines (section 5 has the end-to-end cases) ---------

$missedLine = '>>> [WARN] prediction_accuracy_logger.R: 2 game(s) today without a logged forecast: the run started at 15:00 ET, outside the morning window 08:00-12:59 ET'
$m = @(Get-MissedForecasts -LogText "banner`r`n$missedLine`r`n  [PASS] D. scan - 1 stage warning(s)`r`n    $missedLine`r`n")
Assert-That 'missed forecasts: one entry with count and reason, the gate repeat dropped' ($m.Count -eq 1 -and $m[0] -eq 'nba 2 game(s) today without a logged forecast: the run started at 15:00 ET, outside the morning window 08:00-12:59 ET') ($m -join ' | ')
$m = @(Get-MissedForecasts -LogText ">>> [WARN] prediction_accuracy_logger.R: today's games (schedule unreadable, not counted) may be without a logged forecast: ratings built before the run")
Assert-That 'missed forecasts: an unreadable schedule is reported' ($m.Count -eq 1 -and $m[0] -like "nba today's games (schedule unreadable*") ($m -join ' | ')
$m = @(Get-MissedForecasts -LogText '  >>> [FAILED] prediction_accuracy_logger.R: cannot open the connection')
Assert-That 'missed forecasts: a crashed logging step is reported' ($m.Count -eq 1 -and $m[0] -eq 'nba the step that logs forecasts failed: cannot open the connection') ($m -join ' | ')
$other = @(
    '>>> [WARN] prediction_accuracy_logger.R: declared output prediction_accuracy_log.rds was NOT rewritten'
    '>>> [WARN] build_x.R: 3 game(s) today without a logged forecast: not the logger'
    '>>> [FAILED] build_x.R: cannot open the connection'
    '[PREDICTION LOG] Game-day logging: nothing logged. FRONT_OFFICE_SLOT is not set.'
) -join "`n"
$m = @(Get-MissedForecasts -LogText $other)
Assert-That 'missed forecasts: other warnings, other steps and plain log lines raise nothing' ($m.Count -eq 0) ($m -join ' | ')
Assert-That 'missed forecasts: an empty log raises nothing' (@(Get-MissedForecasts -LogText '').Count -eq 0)
$m = @(Get-MissedForecasts -LogText ($missedLine + ('x' * 400)))
Assert-That 'missed forecasts: a very long reason is cut to 240 characters' ($m[0].Length -eq 240) "$($m[0].Length)"
Assert-That 'missed forecasts: not a run failure by itself' (@(Get-SlotAFailures -Sport nba -LogText $missedLine -ExitCode 0).Count -eq 0)

# --- 2. Freshness output parsing -------------------------------------------

$json = '{"ok":false,"failing":["nba"],"results":[{"sport":"nba","status":"stale","reason":"nba model output generated_at 2026-12-08T14:09:31Z is 50.8h old (limit 26h)"},{"sport":"nfl","status":"ok","reason":"18.9h old"},{"sport":"wnba","status":"offseason","reason":"off-season"}]}'
$f = @(Get-FreshnessFailures -JsonText $json)
Assert-That 'freshness: only the stale in-season sport is reported' ($f.Count -eq 1 -and $f[0] -like 'nba model output generated_at 2026-12-08T14:09:31Z*') ($f -join ' | ')
$f = @(Get-FreshnessFailures -JsonText 'not json')
Assert-That 'freshness: unreadable output is itself a failure' ($f.Count -eq 1 -and $f[0] -like 'live freshness check gave no readable result*') ($f -join ' | ')

# --- 3. Forced failure, end to end (dry run: printed, not posted) ----------

$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ('fo-slota-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$savedRoot = $env:FRONT_OFFICE_ROOT
$webhookNames = @('FRONT_OFFICE_DISCORD_WEBHOOK', 'DISCORD_WEBHOOK', 'DISCORD_WEBHOOK_URL')
$savedAlertEnv = @{}
foreach ($n in $webhookNames + 'HOME') { $savedAlertEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
$script:posts = 0
function Invoke-RestMethod { $script:posts++ }
try {
    New-Item -ItemType Directory -Path $scratch -Force | Out-Null
    foreach ($n in $webhookNames) { [Environment]::SetEnvironmentVariable($n, $null) }
    $env:HOME = $scratch
    Assert-That 'alerts: no webhook can be found from this test' ((Resolve-DiscordWebhook) -eq '')
    # Control: the lookup does read both places, so the empty answer means something.
    $fake = 'http://127.0.0.1:9/fake'
    $env:DISCORD_WEBHOOK = $fake
    Assert-That 'alerts: control, a webhook variable would be found' ((Resolve-DiscordWebhook) -eq $fake)
    [Environment]::SetEnvironmentVariable('DISCORD_WEBHOOK', $null)
    $renviron = Join-Path $scratch '.Renviron'
    Set-Content -LiteralPath $renviron -Value "DISCORD_WEBHOOK_URL=$fake" -Encoding ascii
    Assert-That 'alerts: control, a webhook in ~/.Renviron would be found' ((Resolve-DiscordWebhook) -eq $fake)
    Remove-Item -LiteralPath $renviron -Force

    if ($onWindows) {
        $sportDir = Join-Path $scratch 'NBA Analytics'
        New-Item -ItemType Directory -Path $sportDir -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $sportDir 'pipeline_execution.log') -Value 'an earlier run: [FAIL] Z. old - must not be read' -Encoding ascii
        $bat = @(
            '@echo off',
            'set LOG_FILE=%~dp0pipeline_execution.log',
            'echo   [FAIL] G. web dataset contracts ^& components (vitest node + jsdom) - payload FAILS the contract or component suite - 442/442 passed>> "%LOG_FILE%"',
            'echo NBA WEB PUBLISH GATE BLOCKED: forced failure>> "%LOG_FILE%"',
            'exit /b 0'
        )
        Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value $bat -Encoding ascii
        $env:FRONT_OFFICE_ROOT = $scratch
        $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $slotA -Sport nba -DryRun 2>&1 | Out-String)
        $rc = $LASTEXITCODE
        Assert-That 'forced failure: wrapper passes the script exit code through (0)' ($rc -eq 0) "rc=$rc"
        Assert-That 'forced failure: alert names the sport and failing assertion' ($out -match 'would post Discord failure alert: Front Office Slot A Daily Run Failed: nba: nba publish gate assertion G failed \(web dataset contracts & components') $out
        Assert-That 'forced failure: alert points to the log' ($out -match [regex]::Escape((Join-Path $sportDir 'pipeline_execution.log'))) $out
        Assert-That 'forced failure: lines from before the run are ignored' ($out -notmatch 'assertion Z') $out

        Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value @('@echo off', 'echo [ERROR] checkout-safety guard FAILED.>> "%~dp0pipeline_execution.log"', 'exit /b 3') -Encoding ascii
        $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $slotA -Sport nba -DryRun 2>&1 | Out-String)
        $rc = $LASTEXITCODE
        Assert-That 'forced exit 3: wrapper exits 3' ($rc -eq 3) "rc=$rc"
        Assert-That 'forced exit 3: alert names the exit code and reason' ($out -match 'nba slot A run exited 3: checkout-safety guard FAILED\.') $out

        Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value @('@echo off', 'echo [OK] Publish gate passed.>> "%~dp0pipeline_execution.log"', 'exit /b 0') -Encoding ascii
        $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $slotA -Sport nba -DryRun 2>&1 | Out-String)
        Assert-That 'healthy run: no alert' ($out -notmatch 'would post' -and $out -match 'healthy') $out

        # --- 5. Missed-forecast alert, end to end.
        $emit = "echo ^>^>^> [WARN] prediction_accuracy_logger.R: 2 game(s) today without a logged forecast: ratings built before this run>> `"%~dp0pipeline_execution.log`""
        Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value @('@echo off', $emit, 'exit /b 0') -Encoding ascii
        $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $slotA -Sport nba -DryRun 2>&1 | Out-String)
        $rc = $LASTEXITCODE
        Assert-That 'missed day: the alert names the sport, count and reason' ($out -match 'would post Discord failure alert: Front Office Slot A Forecasts Not Logged: nba: nba 2 game\(s\) today without a logged forecast: ratings built before this run') $out
        Assert-That 'missed day: the alert points to the log' ($out -match ('would post.*' + [regex]::Escape((Join-Path $sportDir 'pipeline_execution.log')))) $out
        Assert-That 'missed day: the run still counts as healthy, exit 0' ($rc -eq 0 -and $out -match 'healthy' -and $out -notmatch 'Daily Run Failed') "rc=$rc $out"
        # The log still holds that line; the next run logs everything.
        Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value @('@echo off', 'echo [OK] logged>> "%~dp0pipeline_execution.log"', 'exit /b 0') -Encoding ascii
        $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $slotA -Sport nba -DryRun 2>&1 | Out-String)
        Assert-That 'missed day: the next good run does not repeat the alert' ($out -notmatch 'would post' -and $out -match 'healthy') $out
        Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value @('@echo off', $emit, 'echo [ERROR] later step broke>> "%~dp0pipeline_execution.log"', 'exit /b 4') -Encoding ascii
        $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $slotA -Sport nba -DryRun 2>&1 | Out-String)
        Assert-That 'missed day and a failed run: one alert naming both' (([regex]::Matches($out, 'would post')).Count -eq 1 -and $out -match 'Daily Run Failed: nba: .*exited 4: later step broke, nba 2 game\(s\) today') $out

        # The real posting path, in this process, with a fake webhook and the
        # posting command replaced by one that keeps the body.
        $WORKSPACE_ROOT = $scratch
        $script:A.Sport = 'nba'; $script:A.DryRun = $false; $script:A.GuardHours = 0
        $script:bodies = @()
        $countPosts = ${function:Invoke-RestMethod}
        ${function:Invoke-RestMethod} = { param($Uri, $Method, $ContentType, $Body, $TimeoutSec) $script:bodies += $Body }
        $env:DISCORD_WEBHOOK = $fake
        try {
            Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value @('@echo off', $emit, 'exit /b 0') -Encoding ascii
            [void] (Invoke-SlotA 6>&1)
            Assert-That 'missed day: exactly one message goes to the posting command' ($script:bodies.Count -eq 1 -and $script:bodies[0] -match 'Forecasts Not Logged: nba' -and $script:bodies[0] -match '2 game\(s\) today') ($script:bodies -join ' | ')
            Assert-That 'missed day: the message says "Not logged", not "Failed"' (($script:bodies -join '') -match '\*\*Not logged\*\*: ' -and ($script:bodies -join '') -notmatch 'Failed') ($script:bodies -join ' | ')
            # The missed day counts as a good run: a second start is skipped.
            Assert-That 'missed day: the slot guard stamp is written' (Test-Path -LiteralPath (Get-SlotGuardPath -Root $scratch -Key 'A-nba-schedule_daily.bat')) ''
            $script:A.GuardHours = 3; $script:bodies = @()
            $out = (Invoke-SlotA 6>&1 | Out-String)
            Assert-That 'missed day: a second start within the guard window is skipped and sends nothing' ($script:bodies.Count -eq 0 -and $out -notmatch 'exit code') $out
            $script:A.GuardHours = 0

            $crash = "echo ^>^>^> [FAILED] prediction_accuracy_logger.R: cannot open the connection>> `"%~dp0pipeline_execution.log`""
            Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value @('@echo off', $crash, 'exit /b 0') -Encoding ascii
            $script:bodies = @()
            [void] (Invoke-SlotA 6>&1)
            Assert-That 'crashed logging step: titled as a failed step, not as forecasts not logged' ($script:bodies.Count -eq 1 -and $script:bodies[0] -match 'Slot A Forecast Logging Step Failed: nba' -and $script:bodies[0] -match '\*\*Failed\*\*: ' -and $script:bodies[0] -notmatch 'Not Logged') ($script:bodies -join ' | ')
            Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value @('@echo off', $emit, $crash, 'exit /b 0') -Encoding ascii
            $script:bodies = @()
            [void] (Invoke-SlotA 6>&1)
            Assert-That 'crashed step after a missed-games line: one message, titled as the failure, naming both' ($script:bodies.Count -eq 1 -and $script:bodies[0] -match 'Logging Step Failed: nba' -and $script:bodies[0] -match '2 game\(s\) today' -and $script:bodies[0] -match 'cannot open the connection') ($script:bodies -join ' | ')

            # Existing failure alerts keep their exact text, for every sport.
            foreach ($s in 'mlb', 'nba', 'nfl', 'wnba') {
                $script:bodies = @()
                Send-SlotFailureAlert -Slot 'A' -Title "Front Office Slot A Daily Run Failed: $s" -FailedSteps @("$s one", "$s two") -LogFileName 'x.log' 6>$null
                $text = ($script:bodies[0] | ConvertFrom-Json).content -replace '\d{4}-\d\d-\d\d \d\d:\d\d:\d\d UTC', 'NOW'
                Assert-That "failure alert text unchanged: $s" ($text -ceq "**Front Office Slot A Daily Run Failed: $s**`n- **Failed**: ``$s one, $s two```n- **Time**: NOW`n- **Log**: ``x.log``") $text
            }
            $wnbaDir = Join-Path $scratch 'WNBA Analytics'
            New-Item -ItemType Directory -Path $wnbaDir -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $wnbaDir 'schedule_daily.bat') -Value @('@echo off', $emit, 'exit /b 0') -Encoding ascii
            $script:A.Sport = 'wnba'; $script:bodies = @()
            [void] (Invoke-SlotA 6>&1)
            Assert-That 'missed day: only NBA raises this alert' ($script:bodies.Count -eq 0) ($script:bodies -join ' | ')
        }
        finally {
            [Environment]::SetEnvironmentVariable('DISCORD_WEBHOOK', $null)
            ${function:Invoke-RestMethod} = $countPosts
            $script:A.Sport = 'nba'; $script:A.DryRun = $true; $script:A.GuardHours = -1
        }

        # --- 6. A good morning run settles an owed model refresh (NFL_analytics#547).
        # Real Invoke-SlotA with stand-in .bat files; the marker's age is set by hand.
        $nflDir = Join-Path $scratch 'NFL Analytics'
        New-Item -ItemType Directory -Path (Join-Path $nflDir 'logs') -Force | Out-Null
        $WORKSPACE_ROOT = $scratch
        function Invoke-OwedCase {
            # Runs one morning script and says whether the marker is still there.
            param([string] $Sport, [string] $Script, [string[]] $ScriptArgs = @(), [string[]] $Lines, [double] $MarkerHoursOld = 7, [switch] $DryRun, [switch] $KeepMarker)
            $log = if ($Sport -eq 'nfl') { 'logs\pipeline_execution.log' } else { 'pipeline_execution.log' }
            $bat = @('@echo off', "set LOG_FILE=%~dp0$log") + $Lines
            Set-Content -LiteralPath (Join-Path $scratch (Join-Path $SLOT_A[$Sport].Dir $Script)) -Value $bat -Encoding ascii
            $path = Get-OwedMarkerPath -Sport $Sport
            if (-not $KeepMarker) {
                Set-OwedModelRefresh -Sport $Sport -SlotName C -Reason test
                [System.IO.File]::SetLastWriteTimeUtc($path, [DateTime]::UtcNow.AddHours(-$MarkerHoursOld))
            }
            $script:A.Sport = $Sport; $script:A.Script = $Script; $script:A.ScriptArgs = $ScriptArgs
            $script:A.DryRun = [bool] $DryRun; $script:A.GuardHours = 0
            $script:owedOut = (Invoke-SlotA 6>&1 | Out-String)
            return (Test-Path -LiteralPath $path)
        }
        $nbaDone = 'echo NBA WEB PUBLISH GATE COMPLETED: now>> "%LOG_FILE%"'
        $nflDone = 'echo NFL WEB PUBLISH GATE COMPLETED: now>> "%LOG_FILE%"'
        $remark = 'echo again> "%~dp0..\.model-refresh-owed-{0}"'
        try {
            $left = Invoke-OwedCase nba schedule_daily.bat -Lines $nbaDone, 'exit /b 0'
            Assert-That 'owed: a good NBA morning run clears the marker and says so' (-not $left -and $script:owedOut -match 'nba: this run covers the model refresh that was still owed') $script:owedOut
            [void] (Invoke-OwedCase nba schedule_daily.bat -Lines $nbaDone, 'exit /b 0' -KeepMarker)
            Assert-That 'owed: with no marker nothing is said' ($script:owedOut -match 'healthy' -and $script:owedOut -notmatch 'still owed') $script:owedOut
            $left = Invoke-OwedCase nba schedule_daily.bat -Lines $nbaDone, 'exit /b 0' -DryRun
            Assert-That 'owed: a dry run keeps the marker' $left $script:owedOut
            $left = Invoke-OwedCase nba schedule_daily.bat -Lines $nbaDone, 'exit /b 4'
            Assert-That 'owed: a failed run keeps the marker' $left $script:owedOut
            $left = Invoke-OwedCase nba schedule_daily.bat -Lines 'echo NBA WEB PUBLISH GATE BLOCKED: now>> "%LOG_FILE%"', 'exit /b 0'
            Assert-That 'owed: a blocked publish with exit 0 keeps the marker' $left $script:owedOut
            $left = Invoke-OwedCase nba schedule_daily.bat -Lines 'echo [SKIPPED] outside the season>> "%LOG_FILE%"', 'exit /b 0'
            Assert-That 'owed: a run that published nothing (off-season, exit 0) keeps the marker' $left $script:owedOut
            $left = Invoke-OwedCase nba schedule_daily.bat -Lines ($remark -f 'nba'), $nbaDone, 'exit /b 0'
            Assert-That 'owed: a marker written while the run was going is kept' $left $script:owedOut
            $left = Invoke-OwedCase nba other.bat -Lines $nbaDone, 'exit /b 0'
            Assert-That 'owed: another script keeps the marker' $left $script:owedOut

            # NFL's model refresh is two morning tasks: both have to succeed.
            $left = Invoke-OwedCase nfl schedule_publish.bat publish -Lines $nflDone, 'exit /b 0'
            Assert-That 'owed: NFL publish with no daily run on record keeps the marker' $left $script:owedOut
            $left = Invoke-OwedCase nfl schedule_daily.bat -Lines 'exit /b 0'
            Assert-That 'owed: the NFL daily run alone keeps the marker' $left $script:owedOut
            $left = Invoke-OwedCase nfl schedule_publish.bat -Lines $nflDone, 'exit /b 0' -KeepMarker
            Assert-That 'owed: NFL publish without its "publish" argument keeps the marker' $left $script:owedOut
            $left = Invoke-OwedCase nfl schedule_publish.bat publish -Lines $nflDone, 'exit /b 0' -KeepMarker
            Assert-That 'owed: a good NFL daily run and then a good publish clear the marker' (-not $left) $script:owedOut
            $left = Invoke-OwedCase nfl schedule_publish.bat publish -Lines $nflDone, 'exit /b 0' -MarkerHoursOld 0
            Assert-That 'owed: an NFL daily run from before the marker does not count' $left $script:owedOut
            [void] (Invoke-OwedCase nfl schedule_daily.bat -Lines ($remark -f 'nfl'), 'exit /b 0')
            $left = Invoke-OwedCase nfl schedule_publish.bat publish -Lines $nflDone, 'exit /b 0' -KeepMarker
            Assert-That 'owed: a marker written while the NFL daily run was going is kept' $left $script:owedOut
            [void] (Invoke-OwedCase nfl schedule_daily.bat -Lines 'exit /b 0')
            [void] (Invoke-OwedCase nfl schedule_daily.bat -Lines 'exit /b 1' -KeepMarker)
            $left = Invoke-OwedCase nfl schedule_publish.bat publish -Lines $nflDone, 'exit /b 0' -KeepMarker
            Assert-That 'owed: a failed NFL daily run keeps the marker through a good publish' $left $script:owedOut
        }
        finally {
            Remove-Item -Path (Join-Path $scratch '.model-refresh-owed-*') -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath (Join-Path $scratch '.slot-stamps') -Recurse -Force -ErrorAction SilentlyContinue
            $script:A.Sport = 'nba'; $script:A.Script = ''; $script:A.ScriptArgs = @(); $script:A.DryRun = $true; $script:A.GuardHours = -1
        }

        # --- 4. Slot marker. The stand-in schedule_daily.bat writes down the
        # marker it was given. Invoke-ModelRefresh is the function slots B and C
        # start it through; it needs a clean checkout with an origin.
        # $WORKSPACE_ROOT is a script variable the dot-sourced slot script reads.
        $seen = Join-Path $scratch 'seen.txt'
        Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value @('@echo off', "echo [%FRONT_OFFICE_SLOT%]>> `"$seen`"", 'exit /b 0') -Encoding ascii
        $ErrorActionPreference = 'Continue'
        & git -C $sportDir init --quiet -b main
        & git -C $sportDir -c user.name=test -c user.email=test@example.invalid -c core.autocrlf=false add -A
        & git -C $sportDir -c user.name=test -c user.email=test@example.invalid commit --quiet -m fixture
        & git clone --quiet --bare $sportDir (Join-Path $scratch 'origin.git')
        & git -C $sportDir remote add origin (Join-Path $scratch 'origin.git')
        & git -C $sportDir fetch --quiet origin
        $ErrorActionPreference = 'Stop'
        $WORKSPACE_ROOT = $scratch
        $script:A.Sport = 'nba'; $script:A.DryRun = $true

        function Get-Seen { param([scriptblock] $Run)
            if (Test-Path -LiteralPath $seen) { Remove-Item -LiteralPath $seen -Force }
            [void] (& $Run)
            if (Test-Path -LiteralPath $seen) { return ((Get-Content -LiteralPath $seen) -join ',') }
            return '(not run)'
        }
        $savedSlot = $env:FRONT_OFFICE_SLOT
        try {
            $env:FRONT_OFFICE_SLOT = $null
            $v = Get-Seen { Invoke-SlotA }
            Assert-That 'marker: the script slot A starts reads A' ($v -eq '[A]') $v
            Assert-That 'marker: slot A leaves nothing in the shell' ($null -eq $env:FRONT_OFFICE_SLOT) "$env:FRONT_OFFICE_SLOT"
            $v = Get-Seen { Invoke-ModelRefresh -Sport nba -SlotName B }
            Assert-That 'marker: slot B, same shell, right after slot A, reads B' ($v -eq '[B]') $v
            $env:FRONT_OFFICE_SLOT = 'A'
            $v = Get-Seen { Invoke-ModelRefresh -Sport nba -SlotName C }
            Assert-That 'marker: slot C reads C even when the shell holds an A' ($v -eq '[C]') $v
            Assert-That "marker: a refresh slot puts the shell's own value back" ($env:FRONT_OFFICE_SLOT -eq 'A') "$env:FRONT_OFFICE_SLOT"
            $v = Get-Seen { Invoke-ModelRefresh -Sport nba }
            Assert-That 'marker: a refresh with no slot name does not read A' ($v -eq '[refresh]') $v
            $env:FRONT_OFFICE_SLOT = $null
            $v = Get-Seen { & $psExe -NoProfile -ExecutionPolicy Bypass -File $slotA -Sport nba -DryRun }
            Assert-That 'marker: run_slot_a.ps1 started as the task starts it gives A' ($v -eq '[A]') $v

            # The whole slot path, from Invoke-RefreshSlot down, with the score
            # refresh and the aggregator checkout guard replaced: it must hand its
            # own letter on.
            $realRefresh = ${function:Invoke-LocalRefresh}
            $realGuard = ${function:Assert-ScheduledCheckoutSafety}
            ${function:Invoke-LocalRefresh} = { [pscustomobject]@{ Ok = $true; Committed = $true; ModelReason = '1 newly final game(s)' } }
            ${function:Assert-ScheduledCheckoutSafety} = { }
            try {
                foreach ($s in 'B', 'C') {
                    $v = Get-Seen { Invoke-RefreshSlot -Slot $s -Sports nba -SkipSync }
                    Assert-That "marker: Invoke-RefreshSlot -Slot $s hands on $s" ($v -eq "[$s]") $v
                }
                # A blocked publish gate. NBA's schedule_daily.bat exits with the
                # pipeline's code, so it still exits 0 (the 2026-12-29 slot C log
                # said "completed cleanly" over a blocked publish).
                $ErrorActionPreference = 'Continue'
                & git -C $sportDir rm --quiet --cached pipeline_execution.log
                & git -C $sportDir -c user.name=test -c user.email=test@example.invalid commit --quiet -m 'log untracked'
                $ErrorActionPreference = 'Stop'
                Add-Content -LiteralPath (Join-Path $sportDir '.git\info\exclude') -Value 'pipeline_execution.log' -Encoding ascii
                function Get-SlotOutput { param([string[]] $BatLines)
                    Set-Content -LiteralPath (Join-Path $sportDir 'schedule_daily.bat') -Value $BatLines -Encoding ascii
                    $ErrorActionPreference = 'Continue'
                    & git -C $sportDir -c core.autocrlf=false add schedule_daily.bat 2>$null
                    & git -C $sportDir -c user.name=test -c user.email=test@example.invalid commit --quiet --allow-empty -m bat
                    $ErrorActionPreference = 'Stop'
                    $script:SlotFailed = $false
                    return (Invoke-RefreshSlot -Slot C -Sports nba -SkipSync 6>&1 | Out-String)
                }
                $log = '>> "%~dp0pipeline_execution.log"'
                $gateFail = "echo   [FAIL] G. web dataset contracts - payload FAILS the contract - 1/2 passed$log"
                $gateBlocked = "echo NBA WEB PUBLISH GATE BLOCKED: forced$log"

                $out = Get-SlotOutput @('@echo off', $gateFail, $gateBlocked, 'exit /b 0')
                Assert-That 'slot C, blocked publish with exit 0: not reported as clean' ($out -notmatch 'completed cleanly' -and $script:SlotFailed) $out
                Assert-That 'slot C, blocked publish: the last line names the blocked publish' ($out -match 'slot C finished WITH FAILURES: nba-publish-blocked\s') $out
                Assert-That 'slot C, blocked publish: the log names the failed assertion' ($out -match 'nba publish gate assertion G failed \(web dataset contracts\)') $out
                Assert-That 'slot C, blocked publish: live results are still re-applied' ($out -match 're-applying live results') $out

                # The earlier block is still in the log and must not count again.
                $out = Get-SlotOutput @('@echo off', "echo NBA WEB PUBLISH GATE COMPLETED: ok$log", 'exit /b 0')
                Assert-That 'slot C, next good run: completed cleanly' ($out -match 'slot C completed cleanly' -and -not $script:SlotFailed) $out

                $out = Get-SlotOutput @('@echo off', "echo [ERROR] pipeline broke$log", 'exit /b 4')
                Assert-That 'slot C, failed pipeline: still reported as the model refresh' ($out -match 'finished WITH FAILURES: nba-model-refresh\s') $out

                # A slot that fails takes the real alert path and finds no webhook.
                ${function:Invoke-LocalRefresh} = { [pscustomobject]@{ Ok = $false; Committed = $false; ModelReason = '' } }
                $out = (Invoke-RefreshSlot -Slot B -Sports nba -SkipSync 6>&1 | Out-String)
                Assert-That 'alerts: a forced slot failure finds no webhook to post to' ($out -match 'finished WITH FAILURES: nba' -and $out -match 'no Discord webhook configured') $out
                Assert-That 'alerts: nothing was posted' ($script:posts -eq 0) "$script:posts post(s)"
            }
            finally {
                ${function:Invoke-LocalRefresh} = $realRefresh
                ${function:Assert-ScheduledCheckoutSafety} = $realGuard
            }
            foreach ($scope in 'User', 'Machine') {
                Assert-That "marker: not in the $scope environment" ($null -eq [Environment]::GetEnvironmentVariable('FRONT_OFFICE_SLOT', $scope))
            }
        }
        finally { $env:FRONT_OFFICE_SLOT = $savedSlot }
    }
    else {
        Write-Host '[SKIP] slot A end-to-end and slot marker cases run a .bat; Windows only'
    }

    if (Get-Command node -ErrorAction SilentlyContinue) {
        $site = Join-Path $PSScriptRoot (Join-Path 'fixtures' (Join-Path 'live_freshness' 'site'))
        $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $freshness -DryRun -Base $site -Now '2026-12-10T17:00:00Z' 2>&1 | Out-String)
        $rc = $LASTEXITCODE
        Assert-That 'freshness forced failure: exits 1' ($rc -eq 1) "rc=$rc"
        Assert-That 'freshness forced failure: alert names NBA and its age' ($out -match 'would post Discord failure alert: Front Office Live Site Stale: nba model output generated_at 2026-12-08T14:09:31Z is 50\.8h old \(limit 26h\)') $out
        Assert-That 'freshness forced failure: off-season sports are not in the alert' ($out -notmatch 'Stale:.*(wnba|mlb)') $out
        $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $freshness -DryRun -Base $site -Now '2026-12-09T15:00:00Z' 2>&1 | Out-String)
        Assert-That 'freshness healthy: exits 0, no alert' ($LASTEXITCODE -eq 0 -and $out -notmatch 'would post') $out
    }
    else {
        Write-Host '[SKIP] freshness end-to-end needs node'
    }
}
finally {
    $env:FRONT_OFFICE_ROOT = $savedRoot
    foreach ($n in $savedAlertEnv.Keys) { [Environment]::SetEnvironmentVariable($n, $savedAlertEnv[$n]) }
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}

if ($script:failures -gt 0) {
    Write-Host "$script:failures test(s) failed"
    exit 1
}
Write-Host 'All slot A alert and freshness wrapper tests passed'
