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
            ${function:Invoke-LocalRefresh} = { [pscustomobject]@{ Ok = $true; Committed = $true } }
            ${function:Assert-ScheduledCheckoutSafety} = { }
            try {
                foreach ($s in 'B', 'C') {
                    $v = Get-Seen { Invoke-RefreshSlot -Slot $s -Sports nba -SkipSync }
                    Assert-That "marker: Invoke-RefreshSlot -Slot $s hands on $s" ($v -eq "[$s]") $v
                }
                # A slot that fails takes the real alert path and finds no webhook.
                ${function:Invoke-LocalRefresh} = { [pscustomobject]@{ Ok = $false; Committed = $false } }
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
