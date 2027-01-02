<#
.SYNOPSIS
    Tests for run_refresh_slot.ps1's non-interactive git handling (#330) and
    for when it starts a model refresh (NFL_analytics#547).

.DESCRIPTION
    Dot-sources tools/run_refresh_slot.ps1 (its main block does not run when
    dot-sourced) and checks, in throwaway git repos under the temp folder:

      - Set-NonInteractiveGit (from tools/git_noninteractive.ps1, which the
        script dot-sources) sets GIT_ASK_YESNO and GIT_TERMINAL_PROMPT.
      - After a fast-forward that deletes a folder, a folder still on disk is
        reported, recorded in the state file, and removed by the next run's
        cleanup once it is empty. A folder holding files is never deleted.
      - Windows only: a merge that deletes a folder another process holds
        open finishes without waiting for input and leaves the folder behind.
        This is the 2026-12-08 failure itself. Elsewhere it is skipped, since
        Linux deletes an open folder without complaint.
      - The model refresh starts for new finals only, a refresh still owed is
        retried by the next slot, and anything unreadable runs it.

    Runs with Windows PowerShell 5.1 or PowerShell 7 (CI: pwsh on ubuntu).

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_run_refresh_slot_git.ps1
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:failures = 0
function Assert-That {
    param([string] $Label, [bool] $Condition)
    if ($Condition) { Write-Host "[PASS] $Label" }
    else { Write-Host "[FAIL] $Label"; $script:failures++ }
}

# Saved before the dot-source: run_refresh_slot.ps1 dot-sources
# git_noninteractive.ps1, which sets both.
$savedAsk = $env:GIT_ASK_YESNO
$savedPrompt = $env:GIT_TERMINAL_PROMPT

$scriptPath = Join-Path $PSScriptRoot 'run_refresh_slot.ps1'
. $scriptPath
$onWindows = [System.IO.Path]::DirectorySeparatorChar -eq '\'

function New-TestRepo {
    # origin (bare) + clone at commit one; origin/main is commit two, which
    # deletes web/app/series and web/app/offseason-monitor.
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ("fo330-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $seed = Join-Path $root 'seed'
    $origin = Join-Path $root 'origin.git'
    $clone = Join-Path $root 'clone'
    New-Item -ItemType Directory -Path $seed -Force | Out-Null
    $git = @('-c', 'user.email=t@example.com', '-c', 'user.name=t', '-c', 'core.autocrlf=false')
    & git -C $seed init -q -b main
    foreach ($f in @('web/app/series/page.tsx', 'web/app/series/sub/x.ts', 'web/app/offseason-monitor/page.tsx', 'web/app/keep/page.tsx')) {
        $p = Join-Path $seed $f
        New-Item -ItemType Directory -Path (Split-Path -Parent $p) -Force | Out-Null
        Set-Content -LiteralPath $p -Value 'x'
    }
    & git -C $seed add -A
    & git @git -C $seed commit -qm one
    & git clone -q --bare $seed $origin
    & git clone -q $origin $clone
    & git -C $seed rm -rq web/app/series web/app/offseason-monitor
    & git @git -C $seed commit -qm two
    & git -C $seed push -q $origin main
    return @{ Root = $root; Clone = $clone }
}

try {
    # --- environment -----------------------------------------------------
    Remove-Item Env:GIT_ASK_YESNO -ErrorAction SilentlyContinue
    Remove-Item Env:GIT_TERMINAL_PROMPT -ErrorAction SilentlyContinue
    Set-NonInteractiveGit
    Assert-That 'GIT_TERMINAL_PROMPT is 0' ($env:GIT_TERMINAL_PROMPT -eq '0')
    Assert-That 'GIT_ASK_YESNO is set' ([bool] $env:GIT_ASK_YESNO)
    if ($onWindows) {
        Assert-That "GIT_ASK_YESNO is a full path to an existing false.exe ($env:GIT_ASK_YESNO)" (
            [System.IO.Path]::IsPathRooted($env:GIT_ASK_YESNO) -and (Test-Path -LiteralPath $env:GIT_ASK_YESNO -PathType Leaf))
    }
    $src = Get-Content -LiteralPath $scriptPath -Raw
    $mainAt = $src.IndexOf("if (`$MyInvocation.InvocationName -ne '.')")
    $setAt = $src.IndexOf('Set-NonInteractiveGit', $mainAt)
    $guardAt = $src.IndexOf('Assert-ScheduledCheckoutSafety -RepoDir', $mainAt)
    Assert-That 'main block sets non-interactive git before its first git call' ($mainAt -gt 0 -and $setAt -gt $mainAt -and $setAt -lt $guardAt)

    # --- a folder left behind is reported, recorded, then cleaned up ------
    $r = New-TestRepo
    $clone = $r.Clone
    $before = (& git -C $clone rev-parse HEAD).Trim()
    & git -C $clone fetch -q origin main
    & git -C $clone merge --ff-only -q origin/main
    $after = (& git -C $clone rev-parse HEAD).Trim()
    # Stand in for "git could not delete it": recreate the folder, empty.
    New-Item -ItemType Directory -Path (Join-Path $clone 'web/app/series/sub') -Force | Out-Null
    # And one that still holds an untracked file (a build output, say).
    New-Item -ItemType Directory -Path (Join-Path $clone 'web/app/offseason-monitor') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $clone 'web/app/offseason-monitor/untracked.log') -Value 'keep me'

    $found = Get-UndeletedDirs -RepoDir $clone -Before $before -After $after
    Assert-That 'Get-UndeletedDirs names both leftover folders, outermost only' (
        (@($found) -join ',') -eq 'web/app/offseason-monitor,web/app/series')

    $state = Get-LeftoverDirStatePath -RepoDir $clone
    Assert-That 'state file lives inside .git' ($state -match '[\\/]\.git[\\/]')

    $log = (Register-UndeletedDirs -RepoDir $clone -Before $before -After $after 6>&1 | Out-String)
    Assert-That 'an empty leftover folder is removed straight away' (-not (Test-Path -LiteralPath (Join-Path $clone 'web/app/series')))
    Assert-That 'a leftover folder holding a file is never deleted' (Test-Path -LiteralPath (Join-Path $clone 'web/app/offseason-monitor/untracked.log'))
    Assert-That 'the log names the folder that holds files' ($log -match 'could not delete folder web/app/offseason-monitor')
    Assert-That 'a folder holding files is not queued for removal' (-not (Test-Path -LiteralPath $state))

    # Next run: a recorded folder that is now empty is removed; one that now
    # holds files is dropped from the list and left alone.
    New-Item -ItemType Directory -Path (Join-Path $clone 'web/app/series/sub') -Force | Out-Null
    Set-Content -LiteralPath $state -Value @('web/app/series', 'web/app/offseason-monitor')
    $log = (Invoke-LeftoverDirCleanup -RepoDir $clone 6>&1 | Out-String)
    Assert-That 'next run removes the recorded empty folder' (-not (Test-Path -LiteralPath (Join-Path $clone 'web/app/series')))
    Assert-That 'next run logs the removal' ($log -match 'leftover folder from an earlier self-update removed: web/app/series')
    Assert-That 'next run leaves a recorded folder that now holds files' (Test-Path -LiteralPath (Join-Path $clone 'web/app/offseason-monitor/untracked.log'))
    Assert-That 'the state file is gone once nothing is pending' (-not (Test-Path -LiteralPath $state))
    Assert-That 'tracked files outside the deleted folders are untouched' (Test-Path -LiteralPath (Join-Path $clone 'web/app/keep/page.tsx'))
    Remove-Item -LiteralPath $r.Root -Recurse -Force -ErrorAction SilentlyContinue

    # --- Windows: the real failure, a folder held open during the merge ----
    if (-not $onWindows) {
        Write-Host '[SKIP] held-open folder during merge (Windows only)'
    }
    else {
        $r = New-TestRepo
        $clone = $r.Clone
        $held = Join-Path $clone 'web\app\series\sub'
        $holder = Start-Process -PassThru -WindowStyle Hidden -WorkingDirectory $held -FilePath powershell.exe -ArgumentList '-NoProfile', '-Command', 'Start-Sleep 60'
        try {
            Start-Sleep -Seconds 2
            Set-NonInteractiveGit
            $before = (& git -C $clone rev-parse HEAD).Trim()
            & git -C $clone fetch -q origin main
            # The scheduled task has a console, so without GIT_ASK_YESNO git
            # asks there and waits. This job has no console, where git would
            # answer "no" on its own, so a stand-in hook records that git
            # consulted GIT_ASK_YESNO (and answers no, as false.exe does).
            $marker = Join-Path $r.Root 'asked.txt'
            $hook = Join-Path $r.Root 'ask.sh'
            [System.IO.File]::WriteAllText($hook, "#!/bin/sh`necho `"`$*`" >> '$($marker.Replace('\', '/'))'`nexit 1`n")
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $job = Start-Job -ScriptBlock {
                param($c, $ask)
                $env:GIT_ASK_YESNO = $ask
                & git -C $c merge --ff-only -q origin/main 2>&1 | Out-Null
                $LASTEXITCODE
            } -ArgumentList $clone, $hook
            $done = Wait-Job $job -Timeout 60
            $code = if ($done) { Receive-Job $job } else { $null }
            Remove-Job $job -Force
            $sw.Stop()
            Assert-That "merge with a held-open folder finishes without input ($([int]$sw.Elapsed.TotalSeconds) s)" ([bool] $done)
            Assert-That 'that merge exits 0' ($code -eq 0)
            Assert-That 'git asked GIT_ASK_YESNO about the failed deletion' ((Test-Path -LiteralPath $marker) -and ((Get-Content -LiteralPath $marker -Raw) -match 'Deletion of directory'))
            $after = (& git -C $clone rev-parse HEAD).Trim()
            Assert-That 'that merge fast-forwarded' ($after -ne $before)
            Assert-That 'the held-open folder is still on disk' (Test-Path -LiteralPath $held)
            $log = (Register-UndeletedDirs -RepoDir $clone -Before $before -After $after 6>&1 | Out-String)
            Assert-That 'the log names the folder git could not delete' ($log -match 'could not delete folder web/app/series \(another process has it open\)')
            $state = Get-LeftoverDirStatePath -RepoDir $clone
            Assert-That 'the held-open folder is queued for the next run' (
                (Test-Path -LiteralPath $state) -and ((Get-Content -LiteralPath $state) -contains 'web/app/series'))
        }
        finally {
            Stop-Process -Id $holder.Id -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
        }
        $log = (Invoke-LeftoverDirCleanup -RepoDir $clone 6>&1 | Out-String)
        Assert-That 'once released, the next run removes it' (-not (Test-Path -LiteralPath (Join-Path $clone 'web\app\series')))
        Remove-Item -LiteralPath $r.Root -Recurse -Force -ErrorAction SilentlyContinue
    }
}
finally {
    $env:GIT_ASK_YESNO = $savedAsk
    $env:GIT_TERMINAL_PROMPT = $savedPrompt
}

# --- Model refresh only for new finals (NFL_analytics#547) -----------------
#
# Runs the real Invoke-RefreshSlot and Invoke-LocalRefresh against throwaway
# repos. Stood in for: Rscript (a .ps1 that prints and writes what a case asks
# for), the model refresh (records its call and returns $script:ModelResult),
# the GitHub calls, the alert, and the checkout guard.

function New-TestWorkspace {
    # A workspace with one clone per sport, each with its own bare origin.
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ("fo547-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    foreach ($sport in @($SPORT_REFRESH.Keys)) {
        $clone = Join-Path $root $SPORT_REFRESH[$sport].Dir
        $origin = Join-Path $root "$sport-origin.git"
        & git init -q -b main $clone
        foreach ($kv in @(@('user.email', 't@example.com'), @('user.name', 't'), @('core.autocrlf', 'false'))) {
            & git -C $clone config $kv[0] $kv[1]
        }
        New-Item -ItemType Directory -Path (Join-Path $clone 'web/public/data/games') -Force | Out-Null
        foreach ($f in @($SPORT_REFRESH[$sport].Paths)) {
            $p = Join-Path $clone $f
            if (Test-Path -LiteralPath $p -PathType Container) { $p = Join-Path $p 'seed.json' }
            Set-Content -LiteralPath $p -Value 'seed'
        }
        & git -C $clone add -A
        & git -C $clone commit -qm seed
        & git clone -q --bare $clone $origin
        & git -C $clone remote add origin $origin
        & git -C $clone fetch -q origin
    }
    Set-Content -LiteralPath (Join-Path $root 'fake_rscript.ps1') -Value @'
# Stands in for Rscript. The first call in a slot acts out the case; later
# calls (the re-apply) find nothing, like the real refresh.
$n = [int] (Get-Content -LiteralPath $env:FO547_CALLS)
Set-Content -LiteralPath $env:FO547_CALLS -Value ($n + 1)
if ($n -gt 0) { 'Newly completed games written: 0'; 'No files changed.'; exit 0 }
$case = Get-Content -LiteralPath $env:FO547_CASE -Raw | ConvertFrom-Json
foreach ($f in @($case.Files)) { Set-Content -LiteralPath "web/public/data/$f" -Value ([guid]::NewGuid().ToString()) }
foreach ($l in @($case.Lines)) { $l }
exit 0
'@
    return $root
}

function Invoke-TestSlot {
    # One slot run for one sport. Returns Log, Models (model refresh calls),
    # Pushed (origin/main moved), Owed (marker on disk after the run) and
    # OwedDuring (marker on disk while the model refresh ran).
    param([string] $Sport, [string[]] $Lines = @(), [string[]] $Files = @(), [bool] $ModelOk = $true,
        [switch] $DryRun, [switch] $SkipModelRefresh, [switch] $HostedRefresh)
    $script:ModelCalls = 0
    $script:ModelResult = $ModelOk
    $script:OwedDuring = $false
    $env:FO547_CALLS = Join-Path $WORKSPACE_ROOT 'calls.txt'
    $env:FO547_CASE = Join-Path $WORKSPACE_ROOT 'case.json'
    Set-Content -LiteralPath $env:FO547_CALLS -Value '0'
    Set-Content -LiteralPath $env:FO547_CASE -Value (@{ Lines = @($Lines); Files = @($Files) } | ConvertTo-Json)
    $origin = Join-Path $WORKSPACE_ROOT "$Sport-origin.git"
    $before = (& git -C $origin rev-parse main).Trim()
    $log = (Invoke-RefreshSlot -Slot C -Sports $Sport -DryRun:$DryRun -SkipModelRefresh:$SkipModelRefresh -HostedRefresh:$HostedRefresh 6>&1 | Out-String)
    return [pscustomobject]@{
        Log        = $log
        Models     = $script:ModelCalls
        Pushed     = ((& git -C $origin rev-parse main).Trim() -ne $before)
        Owed       = (Test-Path -LiteralPath (Join-Path $WORKSPACE_ROOT ".model-refresh-owed-$Sport"))
        OwedDuring = $script:OwedDuring
    }
}

$savedCalls = $env:FO547_CALLS
$savedCase = $env:FO547_CASE
$realRoot = $WORKSPACE_ROOT
$testRoot = $null
try {
    $testRoot = New-TestWorkspace
    $WORKSPACE_ROOT = $testRoot
    $REFRESH_WORKTREE_ROOT = Join-Path $testRoot '.refresh-worktrees'
    function Get-RscriptPath { return (Join-Path $WORKSPACE_ROOT 'fake_rscript.ps1') }
    function Assert-ScheduledCheckoutSafety { param([string] $RepoDir, [string] $StashMessage, [switch] $WhatIfOnly) }
    function Invoke-WorkflowAndWait { param($Repo, $Workflow, $Inputs, [switch] $WhatIfOnly) return $true }
    function Send-SlotFailureAlert { param($Slot, $FailedSteps, $LogFileName, [switch] $WhatIfOnly) }
    function Get-RemoteHead { param($Repo) $script:HeadCalls++; return "$($script:HeadPrefix)$($script:HeadCalls)" }
    function Invoke-ModelRefresh {
        param([string] $Sport, [string] $SlotName, [switch] $WhatIfOnly)
        $script:PublishBlocked = $false
        if ($WhatIfOnly) { return $true }
        $script:ModelCalls++
        $script:OwedDuring = Test-Path -LiteralPath (Join-Path $WORKSPACE_ROOT ".model-refresh-owed-$Sport")
        if ($script:ModelResult -eq $true) { return $true }
        return $false
    }
    # WNBA has no model refresh entry today. Give it one here, so the rule is
    # shown to hold for it as soon as it gets one.
    $MODEL_REFRESH['wnba'] = @{ Dir = 'WNBA Analytics'; Log = 'x.log'; Steps = @() }

    $zero = 'Newly completed games written: 0'
    $one = 'Newly completed games written: 1'

    foreach ($sport in @('nfl', 'nba', 'wnba')) {
        $r = Invoke-TestSlot $sport @($zero, 'Files rewritten: player_leaders.json') @('player_leaders.json')
        Assert-That "${sport}: a leaders-only change is pushed" $r.Pushed
        Assert-That "${sport}: a leaders-only change does not start the model refresh" ($r.Models -eq 0)
        Assert-That "${sport}: the log says the model refresh was skipped and why" ($r.Log -match "${sport}: no newly final games; model refresh skipped")
        Assert-That "${sport}: a skipped model refresh leaves no owed marker" (-not $r.Owed)

        $r = Invoke-TestSlot $sport @($zero, 'Files rewritten: landing_digest.json') @('landing_digest.json')
        Assert-That "${sport}: a digest-only change is pushed, without a model refresh" ($r.Pushed -and $r.Models -eq 0)

        $r = Invoke-TestSlot $sport @($one, 'Files rewritten: landing_digest.json') @('landing_digest.json')
        Assert-That "${sport}: one new final is pushed and starts the model refresh once" ($r.Pushed -and $r.Models -eq 1)
        Assert-That "${sport}: the log gives the number of new finals" ($r.Log -match '1 newly final game')
        Assert-That "${sport}: the owed marker is on disk while the model refresh runs" $r.OwedDuring
        Assert-That "${sport}: a model refresh that succeeds clears the marker" (-not $r.Owed)

        $r = Invoke-TestSlot $sport @('Games written: none', 'Files rewritten: player_leaders.json') @('player_leaders.json')
        Assert-That "${sport}: without the count line, a changed file starts the model refresh" ($r.Models -eq 1)
        Assert-That "${sport}: the log says the count line was missing" ($r.Log -match 'count line .* missing or unreadable')

        $r = Invoke-TestSlot $sport @($one, 'Files rewritten: landing_digest.json') @('landing_digest.json') -ModelOk $false
        Assert-That "${sport}: a failed model refresh leaves the owed marker" ($r.Models -eq 1 -and $r.Owed)
        $r = Invoke-TestSlot $sport @($zero, 'No files changed.') -ModelOk $false
        Assert-That "${sport}: the next slot retries with no new final, and stays owed if it fails again" ($r.Models -eq 1 -and $r.Owed)
        Assert-That "${sport}: the log says an earlier model refresh was still owed" ($r.Log -match 'an earlier model refresh is still owed')
        $r = Invoke-TestSlot $sport @($zero, 'No files changed.')
        Assert-That "${sport}: a retry that succeeds clears the marker" ($r.Models -eq 1 -and -not $r.Owed)
        $r = Invoke-TestSlot $sport @($zero, 'No files changed.')
        Assert-That "${sport}: after that, a quiet slot runs no model refresh" ($r.Models -eq 0)
    }

    # A count line that is there but not a number, or there twice.
    foreach ($bad in @(@('Newly completed games written: NA'), @($zero, $one))) {
        $r = Invoke-TestSlot nba $bad @('landing_digest.json')
        Assert-That "an unreadable count ($($bad -join ' / ')) is treated as missing" ($r.Models -eq 1 -and $r.Log -match 'missing or unreadable')
    }
    $r = Invoke-TestSlot nba @('something else')
    Assert-That 'no count line and no changed file: no model refresh, as before' ($r.Models -eq 0)

    # A corrected score of a game that was already final is not a new final:
    # all three sports skip completed games, so the count stays 0. It is
    # pushed if it changes a file, and the morning run rebuilds the rest.
    $r = Invoke-TestSlot nfl @($zero, 'Files rewritten: 2026_17_BAL_CIN.json, landing_digest.json') @('games/2026_17_BAL_CIN.json', 'landing_digest.json')
    Assert-That 'a corrected score with no new final is pushed, without a model refresh' ($r.Pushed -and $r.Models -eq 0)

    # NFL playoff finals are not in the count (see $UNCOUNTED_FINALS_FILE).
    $r = Invoke-TestSlot nfl @($zero, 'Files rewritten: postseason.json, player_leaders.json') @('postseason.json', 'player_leaders.json')
    Assert-That 'nfl: a playoff final (count 0, postseason.json rewritten) starts the model refresh' ($r.Models -eq 1 -and $r.Log -match 'postseason\.json')
    $r = Invoke-TestSlot nfl @($zero) @('player_leaders.json')
    Assert-That 'nfl: count 0, files changed but no "Files rewritten" line: runs and says why' ($r.Models -eq 1 -and $r.Log -match '"Files rewritten" line .* missing or unreadable')
    $r = Invoke-TestSlot nba @($zero) @('player_leaders.json')
    Assert-That 'nba: does not need the "Files rewritten" line' ($r.Models -eq 0)

    # Finals NFL defers to its next full run are only logged.
    $r = Invoke-TestSlot nfl @($zero, 'Finals deferred (week > active_week, see header): 2', 'Files rewritten: player_leaders.json') @('player_leaders.json')
    Assert-That 'nfl: deferred finals are logged and left to the morning run' ($r.Models -eq 0 -and $r.Log -match '2 final\(s\) deferred')
    $r = Invoke-TestSlot nfl @($zero, 'No files changed.')
    Assert-That 'nfl: nothing is logged when none are deferred' ($r.Log -notmatch 'deferred')

    # --- the marker when things go wrong ---
    $marker = Join-Path $testRoot '.model-refresh-owed-nba'

    # Unreadable as a file: a folder of that name.
    New-Item -ItemType Directory -Path $marker | Out-Null
    $r = Invoke-TestSlot nba @($zero, 'No files changed.')
    Assert-That 'an unreadable marker runs the model refresh' ($r.Models -eq 1)
    Assert-That 'a marker that cannot be cleared is logged, and stays owed' ($r.Owed -and $r.Log -match 'WARNING: could not clear')
    $r = Invoke-TestSlot nba @($one, 'Files rewritten: landing_digest.json') @('landing_digest.json')
    Assert-That 'a marker that cannot be written is logged, and the model refresh still runs' ($r.Models -eq 1 -and $r.Log -match 'WARNING: could not write')
    Remove-Item -LiteralPath $marker -Force

    # Cannot be looked up at all, or not written: an unusable folder.
    $WORKSPACE_ROOT = Join-Path $testRoot 'no-such-folder'
    Assert-That 'a marker that cannot be looked up counts as owed' ([bool] (Get-OwedModelRefresh -Sport nba))
    $WORKSPACE_ROOT = $testRoot
    Assert-That 'looking leaves no probe file behind' (-not (Test-Path -LiteralPath "$marker.probe"))
    New-Item -ItemType Directory -Path "$marker.probe" | Out-Null
    Assert-That 'a marker that could not be written counts as owed' ([bool] (Get-OwedModelRefresh -Sport nba))
    Remove-Item -LiteralPath "$marker.probe" -Force
    Assert-That 'with a usable folder and no marker, nothing is owed' (-not (Get-OwedModelRefresh -Sport nba))

    # New finals whose push failed: the next slot may no longer count them.
    $hook = Join-Path $testRoot 'nba-origin.git/hooks/pre-receive'
    [System.IO.File]::WriteAllText($hook, "#!/bin/sh`nexit 1`n")
    if (-not $onWindows) { & chmod +x $hook }
    $r = Invoke-TestSlot nba @($one, 'Files rewritten: landing_digest.json') @('landing_digest.json')
    Assert-That 'new finals that could not be pushed: no model refresh now, but owed' (-not $r.Pushed -and $r.Models -eq 0 -and $r.Owed)
    Remove-Item -LiteralPath $hook -Force
    if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker -Force }

    $r = Invoke-TestSlot nba @($one, 'Files rewritten: landing_digest.json') @('landing_digest.json') -SkipModelRefresh
    Assert-That '-SkipModelRefresh with a new final: not run, but owed' ($r.Models -eq 0 -and $r.Owed)
    $r = Invoke-TestSlot nba -DryRun
    Assert-That 'a dry run names the owed refresh and keeps the marker' ($r.Models -eq 0 -and $r.Owed -and $r.Log -match 'an earlier model refresh is still owed')
    Remove-Item -LiteralPath $marker -Force
    $r = Invoke-TestSlot nba -DryRun
    Assert-That 'a dry run writes no marker' (-not $r.Owed)
    $r = Invoke-TestSlot mlb @($one, 'Files rewritten: x.json') @('x.json') -SkipModelRefresh
    Assert-That 'mlb: has no model refresh, so nothing is ever owed' ($r.Pushed -and $r.Models -eq 0 -and -not $r.Owed)

    # -HostedRefresh has no output to read: a moved main is still the signal.
    $script:HeadCalls = 0; $script:HeadPrefix = 'moved'
    $r = Invoke-TestSlot nba -HostedRefresh -ModelOk $false
    Assert-That 'hosted: a moved main starts the model refresh and a failure is owed' ($r.Models -eq 1 -and $r.Owed)
    function Get-RemoteHead { param($Repo) return 'same' }
    $r = Invoke-TestSlot nba -HostedRefresh
    Assert-That 'hosted: an owed refresh is retried when main did not move' ($r.Models -eq 1 -and -not $r.Owed)
}
finally {
    $WORKSPACE_ROOT = $realRoot
    $env:FO547_CALLS = $savedCalls
    $env:FO547_CASE = $savedCase
    if ($testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue }
}

if ($script:failures -gt 0) {
    Write-Host "$script:failures failure(s)"
    exit 1
}
Write-Host 'All run_refresh_slot git tests passed'
