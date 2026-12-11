<#
.SYNOPSIS
    Scheduled wrapper for tools/check_live_freshness.mjs: alerts when an
    in-season sport's live model output is more than ~26 hours old.

.DESCRIPTION
    Runs the Node check with --json and, when any in-season sport is stale or
    its probe cannot be read, posts the same Discord alert slots B and C use
    (Send-SlotFailureAlert in run_refresh_slot.ps1, dot-sourced here) titled
    "Front Office Live Site Stale". A check that cannot run at all (node
    missing, bad output) alerts too: a silent watchdog is the failure this
    exists to stop.

    Run it after the daily run and its deploy. Slot A starts at 09:00 local
    and the sync it dispatches deploys within about 30 minutes, so 11:30 local
    is late enough that a missed run reads as ~26h+ and a healthy one as ~2h.
    Owner registers it (this script never touches Task Scheduler):

      $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -ExecutionPolicy Bypass -File "C:\Users\kailo\kayceeslices\front-office\front-office-aggregator\tools\run_freshness_check.ps1" -LogDir "C:\Users\kailo\kayceeslices\front-office\front-office-aggregator\logs"'
      Register-ScheduledTask -TaskName 'Front Office Live Freshness Check' -Action $a -Trigger (New-ScheduledTaskTrigger -Daily -At 11:30)

    -DryRun prints the alert instead of posting it. -Now evaluates as of a
    later time, which is the forced-failure check:
      powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_freshness_check.ps1 -DryRun -Now 2030-01-01T00:00:00Z
#>
[CmdletBinding()]
param(
    [string] $LogDir = '',
    [switch] $DryRun,
    [string] $Now = '',
    [string] $Base = '',
    [double] $MaxAgeHours = 26
)

# run_refresh_slot.ps1's param block binds in this scope when dot-sourced
# (its $DryRun, $LogDir); copy ours first.
$script:F = @{ LogDir = $LogDir; DryRun = [bool] $DryRun; Now = $Now; Base = $Base; MaxAgeHours = $MaxAgeHours }

. (Join-Path $PSScriptRoot 'run_refresh_slot.ps1')

# Non-interactive git for anything this starts (front-office#330). Uses the
# shared helper once it is on main; until then, the slot script's own copy.
$gitHelper = Join-Path $PSScriptRoot 'git_noninteractive.ps1'
if (Test-Path -LiteralPath $gitHelper) {
    . (Join-Path $PSScriptRoot 'git_noninteractive.ps1')
}
elseif (Get-Command Set-NonInteractiveGit -ErrorAction SilentlyContinue) {
    Set-NonInteractiveGit
}

$FRESHNESS_TITLE = 'Front Office Live Site Stale'

function Get-NodePath {
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in @("$env:ProgramFiles\nodejs\node.exe", "${env:ProgramFiles(x86)}\nodejs\node.exe")) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    return ''
}

function Get-FreshnessFailures {
    <# Failure lines from check_live_freshness.mjs --json output. Pure. #>
    param([AllowEmptyString()] [string] $JsonText)
    try {
        $summary = $JsonText | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        return @("live freshness check gave no readable result: $($_.Exception.Message)")
    }
    $out = @()
    foreach ($r in @($summary.results)) {
        if ($r.status -eq 'stale' -or $r.status -eq 'error') { $out += [string] $r.reason }
    }
    return $out
}

function Invoke-FreshnessCheck {
    $node = Get-NodePath
    if (-not $node) {
        $failures = @('live freshness check could not run: node not found on PATH or under Program Files')
    }
    else {
        $nodeArgs = @((Join-Path $PSScriptRoot 'check_live_freshness.mjs'), '--json', '--max-age-hours', [string] $script:F.MaxAgeHours)
        if ($script:F.Now) { $nodeArgs += @('--now', $script:F.Now) }
        if ($script:F.Base) { $nodeArgs += @('--base', $script:F.Base) }
        Write-Step "running: node $($nodeArgs -join ' ')"
        $raw = & $node @nodeArgs 2>&1
        $rc = $LASTEXITCODE
        $text = (@($raw) | Where-Object { $_ -is [string] }) -join "`n"
        Write-Step "  exit code $rc"
        $failures = @(Get-FreshnessFailures -JsonText $text)
        try {
            foreach ($r in @(($text | ConvertFrom-Json).results)) {
                Write-Step ("  [{0}] {1}: {2}" -f $r.status.ToUpper(), $r.sport, $r.reason)
            }
        }
        catch { Write-Step "  output: $text" }
        if ($rc -ne 0 -and $failures.Count -eq 0) {
            $failures = @("live freshness check exited $rc without naming a stale sport")
        }
    }

    if ($failures.Count -gt 0) {
        Send-SlotFailureAlert -Slot 'freshness' -Title $FRESHNESS_TITLE -FailedSteps $failures `
            -LogFileName $script:CurrentLogFileName -WhatIfOnly:$script:F.DryRun
        return 1
    }
    Write-Step '  every in-season sport is fresh'
    return 0
}

$script:CurrentLogFileName = ''

if ($MyInvocation.InvocationName -ne '.') {
    $transcribing = $false
    if ($script:F.LogDir) {
        if (-not (Test-Path $script:F.LogDir)) { New-Item -ItemType Directory -Path $script:F.LogDir -Force | Out-Null }
        $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')
        $script:CurrentLogFileName = "freshness-$stamp.log"
        Start-Transcript -Path (Join-Path $script:F.LogDir $script:CurrentLogFileName) | Out-Null
        $transcribing = $true
    }
    $exitCode = 1
    try { $exitCode = Invoke-FreshnessCheck }
    finally { if ($transcribing) { Stop-Transcript | Out-Null } }
    exit $exitCode
}
