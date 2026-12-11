<#
.SYNOPSIS
    Tests for run_refresh_slot.ps1's non-interactive git handling (#330).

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

if ($script:failures -gt 0) {
    Write-Host "$script:failures failure(s)"
    exit 1
}
Write-Host 'All run_refresh_slot git tests passed'
