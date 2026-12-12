<#
.SYNOPSIS
    Tests for the slot guard (slot_guard.ps1) and its use by run_slot_a.ps1 and
    run_refresh_slot.ps1.

.DESCRIPTION
    1. The helper: missing, fresh, stale, corrupt and future-dated stamps.
    2. run_slot_a.ps1 end to end against a stand-in .bat (Windows only).
    3. run_refresh_slot.ps1 end to end from a scratch git repo with no remote
       and a stand-in gh.cmd first on PATH (Windows only).

    No real slot, network call or Discord post: everything runs under a temp
    FRONT_OFFICE_ROOT, and the webhook variables are cleared with HOME pointed
    at an empty folder.

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_slot_guard.ps1
#>
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$script:failures = 0
$script:passes = 0
function Assert-That {
    param([string] $Label, [bool] $Condition, [string] $Detail = '')
    if ($Condition) { Write-Host "[PASS] $Label"; $script:passes++ }
    else { Write-Host "[FAIL] $Label$(if ($Detail) { "`n       $Detail" })"; $script:failures++ }
}

$onWindows = [System.IO.Path]::DirectorySeparatorChar -eq '\'
$psExe = (Get-Process -Id $PID).Path
$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ('fo-guard-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $scratch -Force | Out-Null

$envNames = @('FRONT_OFFICE_ROOT', 'FRONT_OFFICE_SLOT_REEXEC', 'FRONT_OFFICE_DISCORD_WEBHOOK', 'DISCORD_WEBHOOK', 'DISCORD_WEBHOOK_URL', 'HOME', 'PATH', 'FAKE_GH_WATCH_EXIT', 'GIT_ASK_YESNO', 'GIT_TERMINAL_PROMPT')
$saved = @{}
foreach ($n in $envNames) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }

function Set-Stamp {
    param([string] $Root, [string] $Key, [double] $HoursAgo, [string] $Text = '')
    $path = Get-SlotGuardPath -Root $Root -Key $Key
    New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
    if (-not $Text) {
        $Text = "completed_utc=$([DateTime]::UtcNow.AddHours(-$HoursAgo).ToString('o'))`nlog=earlier-run.log"
    }
    Set-Content -LiteralPath $path -Value $Text -Encoding ascii
}
function Test-Stamp { param([string] $Root, [string] $Key) Test-Path -LiteralPath (Get-SlotGuardPath -Root $Root -Key $Key) }

try {
    foreach ($n in 'FRONT_OFFICE_SLOT_REEXEC', 'FRONT_OFFICE_DISCORD_WEBHOOK', 'DISCORD_WEBHOOK', 'DISCORD_WEBHOOK_URL') {
        [Environment]::SetEnvironmentVariable($n, $null)
    }
    $env:HOME = $scratch

    . (Join-Path $PSScriptRoot 'slot_guard.ps1')

    # --- 1. Helper ---------------------------------------------------------
    $root = Join-Path $scratch 'unit'
    $skip = { param($hours = 4) Get-SlotGuardSkipReason -Root $root -Key 'C' -WindowHours $hours }

    Assert-That 'no stamp: run' ($null -eq (& $skip))

    Set-SlotGuardStamp -Root $root -Key 'C' -LogName 'slot-C-x.log'
    $why = & $skip
    Assert-That 'recorded stamp: skip, naming the earlier run and when it ran' ($why -match 'finished \d{4}-\d\d-\d\d \d\d:\d\d' -and $why -match 'slot-C-x\.log') "$why"
    Assert-That 'a stamp for one slot does not skip another' ($null -eq (Get-SlotGuardSkipReason -Root $root -Key 'B' -WindowHours 4))
    Assert-That 'a window of 0 turns the guard off' ($null -eq (& $skip 0))

    Set-Stamp $root 'C' 5
    Assert-That 'stale stamp: run' ($null -eq (& $skip))
    Set-Stamp $root 'C' 21
    Assert-That 'a window above the cap is cut to 20 h' ($null -eq (& $skip 48))
    Set-Stamp $root 'C' -1
    Assert-That 'future-dated stamp: run' ($null -eq (& $skip))
    foreach ($bad in @('garbage', 'completed_utc=yesterday', 'log=only.log')) {
        Set-Stamp $root 'C' 0 $bad
        Assert-That "corrupt stamp ($bad): run" ($null -eq (& $skip))
    }
    Set-Content -LiteralPath (Get-SlotGuardPath -Root $root -Key 'C') -Value '' -Encoding ascii
    Assert-That 'empty stamp: run' ($null -eq (& $skip))
    $path = Get-SlotGuardPath -Root $root -Key 'C'
    Set-Stamp $root 'C' 0
    if ($onWindows) {
        $lock = [System.IO.File]::Open($path, 'Open', 'Read', 'None')
        try { Assert-That 'unreadable (locked) stamp: run' ($null -eq (& $skip)) }
        finally { $lock.Dispose() }
    }

    Assert-That 'entering with a fresh stamp skips and keeps the stamp' ((Enter-SlotGuard -Root $root -Key 'C' -WindowHours 4) -and (Test-Stamp $root 'C'))
    Assert-That '-Force runs despite a fresh stamp, and clears it so a failed re-run can be retried' ((-not (Enter-SlotGuard -Root $root -Key 'C' -WindowHours 4 -Force)) -and -not (Test-Stamp $root 'C'))

    $blocker = Join-Path $scratch 'a-file'
    Set-Content -LiteralPath $blocker -Value 'x' -Encoding ascii
    $threw = $false
    try { Set-SlotGuardStamp -Root $blocker -Key 'C' } catch { $threw = $true }
    Assert-That 'a stamp that cannot be written does not throw' (-not $threw)

    Assert-That 'default windows: A 3 h, B 4 h, C 4 h' (((Resolve-SlotGuardHours -Slot A -Hours -1), (Resolve-SlotGuardHours -Slot B -Hours -1), (Resolve-SlotGuardHours -Slot C -Hours -1)) -join ',' -eq '3,4,4')
    Assert-That 'an explicit window wins over the default' ((Resolve-SlotGuardHours -Slot C -Hours 1.5) -eq 1.5)

    if (-not $onWindows) {
        Write-Host '[SKIP] wrapper end-to-end cases run .bat and .cmd stand-ins; Windows only'
    }
    else {
        # --- 2. run_slot_a.ps1 ---------------------------------------------
        $root = Join-Path $scratch 'a'
        $sportDir = Join-Path $root 'NFL Analytics'
        New-Item -ItemType Directory -Path (Join-Path $sportDir 'logs') -Force | Out-Null
        $env:FRONT_OFFICE_ROOT = $root
        $slotA = Join-Path $PSScriptRoot 'run_slot_a.ps1'
        $ran = Join-Path $sportDir 'ran.txt'
        function Set-Bat {
            param([string] $Name, [int] $Exit, [string] $LogLine = '[OK] fine')
            Set-Content -LiteralPath (Join-Path $sportDir $Name) -Encoding ascii -Value @(
                '@echo off',
                'echo run>> "%~dp0ran.txt"',
                "echo $LogLine>> `"%~dp0logs\pipeline_execution.log`"",
                "exit /b $Exit")
        }
        function Invoke-A {
            param([string[]] $More = @())
            $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $slotA -Sport nfl @More 2>&1 | Out-String)
            return [pscustomobject]@{ Out = $out; Code = $LASTEXITCODE; Runs = @(Get-Content -LiteralPath $ran -ErrorAction SilentlyContinue).Count }
        }
        $key = 'A-nfl-schedule_daily.bat'

        Set-Bat 'schedule_daily.bat' 3
        $r = Invoke-A
        Assert-That 'slot A: non-zero exit leaves no stamp' ($r.Code -eq 3 -and -not (Test-Stamp $root $key)) $r.Out
        Set-Bat 'schedule_daily.bat' 0 'NFL WEB PUBLISH GATE BLOCKED: forced'
        $r = Invoke-A
        Assert-That 'slot A: blocked gate with exit 0 leaves no stamp, and the retry ran' ($r.Runs -eq 2 -and -not (Test-Stamp $root $key)) $r.Out

        Set-Bat 'schedule_daily.bat' 0
        $r = Invoke-A -More '-DryRun'
        Assert-That 'slot A: -DryRun records no stamp' (-not (Test-Stamp $root $key)) $r.Out
        $r = Invoke-A
        Assert-That 'slot A: no stamp runs, and success records one' ($r.Runs -eq 4 -and (Test-Stamp $root $key)) $r.Out
        $r = Invoke-A
        $skipLines = @($r.Out -split "`n" | Where-Object { $_ -match 'slot guard: SKIPPED' })
        Assert-That 'slot A: fresh stamp skips with exit 0 and does not run the script' ($r.Code -eq 0 -and $r.Runs -eq 4) $r.Out
        Assert-That 'slot A: the skip is one line and raises no alert' ($skipLines.Count -eq 1 -and $r.Out -notmatch 'Discord') $r.Out
        $r = Invoke-A -More '-Force'
        Assert-That 'slot A: -Force runs despite a fresh stamp' ($r.Runs -eq 5) $r.Out
        $r = Invoke-A -More '-GuardHours', '0'
        Assert-That 'slot A: -GuardHours 0 runs' ($r.Runs -eq 6) $r.Out

        Set-Bat 'schedule_publish.bat' 0
        $r = Invoke-A -More '-Script', 'schedule_publish.bat', '-ScriptArgs', 'publish'
        Assert-That "slot A: NFL's daily stamp does not skip its publish task" ($r.Runs -eq 7) $r.Out

        Set-Bat 'schedule_daily.bat' 1
        $null = Invoke-A -More '-Force'
        Assert-That 'slot A: a failed forced re-run removes the older stamp' (-not (Test-Stamp $root $key))

        # --- 3. run_refresh_slot.ps1 ---------------------------------------
        $root = Join-Path $scratch 'r'
        $repo = Join-Path $root 'agg'
        $bin = Join-Path $scratch 'bin'
        $logs = Join-Path $scratch 'rlogs'
        New-Item -ItemType Directory -Path (Join-Path $repo 'tools'), $bin -Force | Out-Null
        foreach ($f in 'run_refresh_slot.ps1', 'git_noninteractive.ps1', 'slot_guard.ps1') {
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination (Join-Path $repo 'tools')
        }
        & git -C $repo init --quiet
        & git -C $repo config core.autocrlf false
        & git -C $repo checkout --quiet -b main
        & git -C $repo add tools
        & git -C $repo -c user.name=test -c user.email=test@example.invalid commit --quiet -m scratch

        Set-Content -LiteralPath (Join-Path $bin 'gh.cmd') -Encoding ascii -Value @(
            '@echo off',
            'if "%1"=="api" (echo abc123& exit /b 0)',
            'if "%1 %2"=="run list" (echo [{"databaseId":1,"createdAt":"2099-01-01T00:00:00Z","event":"workflow_dispatch"}]& exit /b 0)',
            'if "%1 %2"=="run watch" exit /b %FAKE_GH_WATCH_EXIT%',
            'exit /b 0')
        $env:PATH = "$bin;$env:PATH"
        $env:FRONT_OFFICE_ROOT = $root
        $ghFound = (& $psExe -NoProfile -Command '(Get-Command gh).Source' | Out-String).Trim()
        if ($ghFound -ne (Join-Path $bin 'gh.cmd')) { throw "stand-in gh is not first on PATH (found '$ghFound'); not running the refresh cases" }

        function Invoke-Refresh {
            param([string[]] $More = @(), [string] $Slot = 'C')
            $script = Join-Path $repo 'tools\run_refresh_slot.ps1'
            # The checkout guard cases fail on purpose and print to stderr.
            $ErrorActionPreference = 'Continue'
            $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $script -Slot $Slot -HostedRefresh -LogDir $logs @More 2>&1 | Out-String)
            return [pscustomobject]@{ Out = $out; Code = $LASTEXITCODE; Ran = ($out -match '=== Refresh slot') }
        }

        $env:FAKE_GH_WATCH_EXIT = '1'
        $r = Invoke-Refresh
        Assert-That 'refresh: a slot with failures leaves no stamp' ($r.Ran -and $r.Code -eq 1 -and -not (Test-Stamp $root 'C')) $r.Out
        $env:FAKE_GH_WATCH_EXIT = '0'
        $r = Invoke-Refresh -More '-SkipSync'
        Assert-That 'refresh: a partial run records no stamp' ($r.Ran -and -not (Test-Stamp $root 'C')) $r.Out
        $r = Invoke-Refresh
        Assert-That 'refresh: no stamp runs, and success records one' ($r.Ran -and $r.Code -eq 0 -and (Test-Stamp $root 'C')) $r.Out
        $r = Invoke-Refresh
        $skipLines = @($r.Out -split "`n" | Where-Object { $_ -match 'slot guard: SKIPPED' })
        Assert-That 'refresh: fresh stamp skips with exit 0' ($r.Code -eq 0 -and -not $r.Ran) $r.Out
        Assert-That 'refresh: the skip is one line naming the earlier log, with no alert' ($skipLines.Count -eq 1 -and $skipLines[0] -match 'slot-C-\d{8}-\d{6}\.log' -and $r.Out -notmatch 'Discord') $r.Out
        Assert-That 'refresh: a skip writes no run marker' (-not (Test-Path -LiteralPath (Join-Path $root '.slot-running')))
        $r = Invoke-Refresh -Slot 'B'
        Assert-That "refresh: slot C's stamp does not skip slot B" ($r.Ran) $r.Out
        $r = Invoke-Refresh -More '-SkipSync'
        Assert-That 'refresh: a partial run is never skipped and keeps the stamp' ($r.Ran -and (Test-Stamp $root 'C')) $r.Out
        $r = Invoke-Refresh -More '-Force'
        Assert-That 'refresh: -Force runs despite a fresh stamp' ($r.Ran -and $r.Code -eq 0) $r.Out

        # Interrupted: the checkout guard throws before the slot does any work.
        Remove-Item -LiteralPath (Join-Path $repo '.git') -Recurse -Force
        $r = Invoke-Refresh -More '-Force'
        Assert-That 'refresh: a run that dies on an error leaves no stamp' ($r.Code -ne 0 -and -not (Test-Stamp $root 'C')) $r.Out
    }
}
finally {
    foreach ($n in $envNames) { [Environment]::SetEnvironmentVariable($n, $saved[$n]) }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}

if ($script:failures -gt 0) {
    Write-Host "$script:failures test(s) failed, $script:passes passed"
    exit 1
}
Write-Host "All $script:passes slot guard tests passed"
