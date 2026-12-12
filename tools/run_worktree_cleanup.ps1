<#
.SYNOPSIS
    Nightly clean-up: removes worktrees that are merged, clean, idle and hold no
    links, in the aggregator and the four sport repos. Dry run unless -Live.

.DESCRIPTION
    On 2026-12-11 the drive fell from 61.5 GB to 3.3 GB free in about a day:
    sessions made well over a hundred worktrees, most with their own
    node_modules, and nothing removed the merged ones. This job removes only a
    worktree that passes every check below, in this order. The first failed
    check skips it and the reason is logged; a skipped worktree is never touched.

      1. Not the primary checkout, registered with git (not "prunable"), and
         its folder is under -Workspace (anything elsewhere is never touched).
      2. Not locked (git worktree lock) and not matched by -SkipPattern
         (default: none. The _worktrees/*-fo-shared worktrees were skipped until
         their node_modules junctions were removed on 2026-12-12.)
      3. No git operation in progress (rebase, merge, cherry-pick, revert,
         bisect), and no running process has the worktree's path on its
         command line.
      4. Idle: the worktree's index, HEAD, logs/HEAD, ORIG_HEAD, FETCH_HEAD,
         its folder and its node_modules folders are all older than -IdleHours
         (default 24). These times are read BEFORE any git command runs in the
         worktree, because git status itself can rewrite the index.
         LIMIT: a session that only reads files, or writes only ignored files,
         changes none of these and looks idle.
      5. Clean: `git status --porcelain` prints nothing (untracked files count
         as work). IGNORED files (.env*, caches, build output, node_modules)
         are NOT work: they are deleted with the worktree.
      6. Merged: its HEAD is in origin/main, or equals the head commit of a
         pull request merged INTO main (squash merges). A worktree whose HEAD
         is origin/main itself (never committed to) counts as merged. If the
         pull-request list cannot be read, only the first test is used and
         the log says so.
      7. No links: the repo's own tools/remove_worktree.ps1 scans for links
         (junctions, symlinks) without following them and refuses if it finds
         any. In a dry run it is called with -WhatIf; with -Live it removes.
         A repo whose primary checkout has no tools/remove_worktree.ps1 is
         skipped whole (logged, exit 0).

    The run stops before removing anything if another scheduled task that
    works in this workspace is running (its action or working folder is under
    the workspace). The check is repeated before each repo. A repo is skipped
    if its fetch fails. -MaxRemovals (default 60) caps removal ATTEMPTS per
    run: removals, refusals and failures all count.

    -Live is refused before -NotBefore (default 2026-12-17): the owner held the
    first live run until after 2026-12-16. -NotBefore is a parameter, so a
    caller can move it; the owner's registered task does not, and a live run
    with a non-default -NotBefore is logged as a warning. Under -Live the test
    hooks -NoTaskCheck and -GhCommand are ignored.

    WORKS ON A FULL DISK. The log is written line by line, best effort: a
    failed write is reported on the console and never stops the run. Nothing
    else is written except by git and remove_worktree.ps1.

    Exit codes: 0 finished (skips are normal); 1 a removal failed or a repo
    could not be read; 2 refused (live before -NotBefore, or a workspace task
    is running); 3 unexpected error.

    Owner registers it (this script never touches Task Scheduler). Dry run
    nightly at 02:30, before the 03:15 HP backup:

      $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "<aggregator checkout>\tools\run_worktree_cleanup.ps1" -LogDir "<aggregator checkout>\logs"'
      $t = New-ScheduledTaskTrigger -Daily -At 02:30
      Register-ScheduledTask -TaskName 'Front Office Worktree Cleanup' -Action $a -Trigger $t

    After 2026-12-16, to go live, add -Live to the -Argument string and
    re-register.

    Manual dry run:
      powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_worktree_cleanup.ps1
#>
[CmdletBinding()]
param(
    [switch] $Live,
    [string] $LogDir = '',
    [double] $IdleHours = 24,
    [int] $MaxRemovals = 60,
    [string] $NotBefore = '2026-12-17',
    # Folder that holds the repos. Default: the folder above this repo's primary checkout.
    [string] $Workspace = '',
    [string[]] $Repos = @('front-office-aggregator', 'NBA Analytics', 'NFL Analytics', 'MLB Analytics', 'WNBA Analytics'),
    [string[]] $SkipPattern = @(),
    # Test hooks. -NoPullRequests only makes the run stricter. -NoTaskCheck and
    # -GhCommand (a stand-in for gh) are ignored under -Live.
    [switch] $NoPullRequests,
    [switch] $NoTaskCheck,
    [string] $GhCommand = ''
)

# Non-interactive git for everything this starts (front-office#330);
# tools/test_git_noninteractive.ps1 requires it before anything else.
. (Join-Path $PSScriptRoot 'git_noninteractive.ps1')

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

$script:LogFile = ''
$script:LogWarned = $false
$script:DefaultNotBefore = '2026-12-17'
$script:TaskName = 'Front Office Worktree Cleanup'

function Write-CleanupLine {
    <# Console always; log file best effort (a full disk must not stop the run). #>
    param([string] $Message)
    $line = "[{0:yyyy-MM-dd HH:mm:ss}] {1}" -f (Get-Date), $Message
    Write-Host $line
    if ($script:LogFile) {
        try { [System.IO.File]::AppendAllText($script:LogFile, $line + "`r`n") }
        catch {
            if (-not $script:LogWarned) {
                Write-Host "[WARN] could not write the log ($($_.Exception.Message)); continuing without it."
                $script:LogWarned = $true
            }
        }
    }
}

function Get-CleanupVerdict {
    <# The skip reason for one worktree, or 'removable'. Pure: every fact is passed in.
       Order matters and matches .DESCRIPTION (checks 1-6; the link check is remove_worktree.ps1). #>
    param(
        [bool] $IsPrimary, [bool] $Exists, [bool] $Prunable, [bool] $OutsideWorkspace = $false, [bool] $Locked,
        [bool] $MatchesSkip, [string] $OperationInProgress = '', [bool] $InUse = $false,
        [double] $IdleHoursSeen, [double] $IdleHoursNeeded,
        [int] $DirtyCount, [bool] $StatusFailed, [bool] $InMain, [bool] $PrMerged
    )
    if ($IsPrimary) { return 'skip: primary checkout' }
    if ($Prunable -or -not $Exists) { return 'skip: folder missing (prunable)' }
    if ($OutsideWorkspace) { return 'skip: outside the workspace' }
    if ($Locked) { return 'skip: locked' }
    if ($MatchesSkip) { return 'skip: matches a skip pattern (holds links)' }
    if ($OperationInProgress) { return "skip: $OperationInProgress in progress" }
    if ($InUse) { return 'skip: in use by a running process' }
    if ($IdleHoursSeen -lt $IdleHoursNeeded) { return ('skip: active {0:N1} h ago' -f $IdleHoursSeen) }
    if ($StatusFailed) { return 'skip: git status failed' }
    if ($DirtyCount -gt 0) { return "skip: $DirtyCount uncommitted" }
    if (-not ($InMain -or $PrMerged)) { return 'skip: not merged' }
    return 'removable'
}

function Test-UnderFolder {
    <# True if Path is strictly inside Root (both full paths, case-insensitive). #>
    param([string] $Path, [string] $Root)
    try { $p = [System.IO.Path]::GetFullPath($Path).TrimEnd('\'); $r = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') }
    catch { return $false }
    return $p.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Get-GitOperation {
    <# Name of a git operation left in progress in this git dir, or ''. #>
    param([string] $GitDir)
    if (-not $GitDir) { return '' }
    $marks = [ordered]@{ 'rebase-merge' = 'rebase'; 'rebase-apply' = 'rebase or am'; 'MERGE_HEAD' = 'merge'
                         'CHERRY_PICK_HEAD' = 'cherry-pick'; 'REVERT_HEAD' = 'revert'; 'BISECT_LOG' = 'bisect' }
    foreach ($k in $marks.Keys) { if (Test-Path -LiteralPath (Join-Path $GitDir $k)) { return $marks[$k] } }
    return ''
}

function Get-ProcessCommandLines {
    <# Command lines of running processes (best effort; empty if unreadable). #>
    try { return @(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object { $_.CommandLine } | ForEach-Object { [string] $_.CommandLine }) }
    catch { return @() }
}

function Get-LatestWriteTime {
    <# Newest LastWriteTimeUtc among the paths that exist; [datetime]::MinValue if none. Reads only. #>
    param([string[]] $Paths)
    $latest = [datetime]::MinValue
    foreach ($p in $Paths) {
        if (-not $p) { continue }
        try {
            if (Test-Path -LiteralPath $p) {
                $t = (Get-Item -LiteralPath $p -Force).LastWriteTimeUtc
                if ($t -gt $latest) { $latest = $t }
            }
        } catch { }
    }
    return $latest
}

function Get-WorktreeList {
    <# Parsed `git worktree list --porcelain`: objects with Path, Head, Branch, Locked, Prunable; first is the primary. #>
    param([string] $RepoDir)
    $out = & git -C $RepoDir worktree list --porcelain 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    $list = New-Object System.Collections.Generic.List[object]
    $cur = $null
    foreach ($line in @($out) + '') {
        if ($line -like 'worktree *') {
            $cur = [pscustomobject]@{ Path = $line.Substring(9).Replace('/', '\'); Head = ''; Branch = '(detached)'; Locked = $false; Prunable = $false }
        } elseif ($null -ne $cur -and $line -like 'HEAD *') { $cur.Head = $line.Substring(5) }
        elseif ($null -ne $cur -and $line -like 'branch *') { $cur.Branch = $line.Substring(7) -replace '^refs/heads/', '' }
        elseif ($null -ne $cur -and $line -like 'locked*') { $cur.Locked = $true }
        elseif ($null -ne $cur -and $line -like 'prunable*') { $cur.Prunable = $true }
        elseif ($line -eq '' -and $null -ne $cur) { $list.Add($cur); $cur = $null }
    }
    return $list
}

function Get-MergedPrHeads {
    <# Set of head SHAs of pull requests merged INTO main for the repo's origin, or $null if they cannot be read.
       The URL is read from config as written (not rewritten by insteadOf), so the slug is the GitHub one. #>
    param([string] $RepoDir, [string] $Gh = '')
    $url = (& git -C $RepoDir config --get remote.origin.url 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $url) { return $null }
    if ($url -notmatch 'github\.com[:/]+([^/]+)/([^/]+?)(\.git)?/?$') { return $null }
    $slug = "$($Matches[1])/$($Matches[2])"
    if (-not $Gh) {
        $cmd = Get-Command gh -ErrorAction SilentlyContinue
        if (-not $cmd) { return $null }
        $Gh = $cmd.Source
    }
    $json = & $Gh pr list -R $slug --state merged --base main --limit 1000 --json headRefOid,baseRefName 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $json) { return $null }
    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    try {
        foreach ($p in (($json -join "`n") | ConvertFrom-Json)) {
            # --base main already filters; check again so a stand-in or a changed gh cannot widen it.
            if ([string] $p.baseRefName -eq 'main' -and $p.headRefOid) { [void] $set.Add([string] $p.headRefOid) }
        }
    }
    catch { return $null }
    return , $set
}

function Get-RunningWorkspaceTasks {
    <# Names of other running scheduled tasks whose action or working folder is under the workspace. #>
    param([string] $WorkspaceDir, [string] $Self)
    $names = @()
    try {
        foreach ($t in (Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.State -eq 'Running' })) {
            if ($Self -and $t.TaskName -eq $Self) { continue }
            foreach ($a in @($t.Actions)) {
                $text = (@($a.PSObject.Properties['Execute'], $a.PSObject.Properties['Arguments'], $a.PSObject.Properties['WorkingDirectory']) |
                    Where-Object { $_ } | ForEach-Object { [string] $_.Value }) -join ' '
                if ($text -and $text.IndexOf($WorkspaceDir, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $names += $t.TaskName; break }
            }
        }
    } catch { return @('(could not read the task list)') }
    return $names
}

function Invoke-WorktreeCleanup {
    $exit = 0
    $mode = if ($Live) { 'LIVE' } else { 'DRY RUN' }
    # Test hooks never apply to a live run.
    $taskCheck = $Live -or -not $NoTaskCheck
    $gh = if ($Live) { '' } else { $GhCommand }
    # Default: the folder that holds this repo's PRIMARY checkout, so a copy run from a worktree finds the same repos.
    $ws = $Workspace
    if (-not $ws) {
        $wtList = Get-WorktreeList -RepoDir (Split-Path -Parent $PSScriptRoot)
        $ws = if ($wtList -and $wtList.Count -gt 0) { Split-Path -Parent $wtList[0].Path } else { Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }
    }
    $ws = [System.IO.Path]::GetFullPath($ws).TrimEnd('\')
    $nowLocal = Get-Date
    $nowUtc = $nowLocal.ToUniversalTime()

    if ($LogDir) {
        try {
            if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
            $script:LogFile = Join-Path $LogDir 'worktree-cleanup.log'
        } catch { Write-Host "[WARN] log folder unusable ($($_.Exception.Message)); console only." }
    }

    $freeBefore = $null
    try { $freeBefore = (Get-PSDrive -Name $ws.Substring(0, 1)).Free } catch { }
    Write-CleanupLine ("START {0}  workspace={1}  idle>={2}h  max={3}  free={4}" -f $mode, $ws, $IdleHours, $MaxRemovals,
        $(if ($null -ne $freeBefore) { '{0:N1} GB' -f ($freeBefore / 1GB) } else { 'unknown' }))

    if ($Live -and $nowLocal.Date -lt ([datetime]::Parse($NotBefore)).Date) {
        Write-CleanupLine "REFUSED -Live before $NotBefore (owner's hold). Nothing was removed. Run without -Live for a dry run."
        return 2
    }
    if ($Live -and $NotBefore -ne $script:DefaultNotBefore) {
        Write-CleanupLine "WARN live run with -NotBefore $NotBefore (default $($script:DefaultNotBefore))."
    }
    if ($Live -and ($NoTaskCheck -or $GhCommand)) { Write-CleanupLine 'WARN -NoTaskCheck and -GhCommand are test hooks and are ignored under -Live.' }
    if ($taskCheck) {
        $busy = @(Get-RunningWorkspaceTasks -WorkspaceDir $ws -Self $script:TaskName)
        if ($busy.Count -gt 0) {
            Write-CleanupLine ("REFUSED: scheduled task(s) running in the workspace: {0}. Nothing was removed." -f ($busy -join ', '))
            return 2
        }
    }
    $cmdLines = Get-ProcessCommandLines

    $removed = 0; $wouldRemove = 0; $skipped = 0; $attempts = 0
    foreach ($name in $Repos) {
        $repo = Join-Path $ws $name
        $tool = Join-Path $repo 'tools\remove_worktree.ps1'
        if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) { Write-CleanupLine "REPO $name : not found, skipped"; $exit = 1; continue }
        if (-not (Test-Path -LiteralPath $tool)) { Write-CleanupLine "REPO $name : no tools\remove_worktree.ps1 in the primary checkout, skipped"; continue }
        if ($taskCheck) {
            # Again before each repo: a scheduled run may have started since the last check.
            $busy = @(Get-RunningWorkspaceTasks -WorkspaceDir $ws -Self $script:TaskName)
            if ($busy.Count -gt 0) {
                Write-CleanupLine ("STOPPED: scheduled task(s) started in the workspace: {0}. Remaining repos not touched." -f ($busy -join ', '))
                $exit = 2; break
            }
        }
        & git -C $repo fetch -q --prune origin 2>$null
        if ($LASTEXITCODE -ne 0) { Write-CleanupLine "REPO $name : git fetch failed, skipped"; $exit = 1; continue }
        $prHeads = $null
        if (-not $NoPullRequests) { $prHeads = Get-MergedPrHeads -RepoDir $repo -Gh $gh }
        if ($null -eq $prHeads) { Write-CleanupLine "REPO $name : merged pull requests unreadable or skipped; only commits in origin/main count as merged" }
        $wts = Get-WorktreeList -RepoDir $repo
        if ($null -eq $wts) { Write-CleanupLine "REPO $name : git worktree list failed, skipped"; $exit = 1; continue }
        Write-CleanupLine ("REPO {0} : {1} worktree(s) besides the primary" -f $name, ($wts.Count - 1))

        for ($i = 1; $i -lt $wts.Count; $i++) {
            $w = $wts[$i]
            $exists = Test-Path -LiteralPath $w.Path
            $outside = -not (Test-UnderFolder -Path $w.Path -Root $ws)
            $leaf = Split-Path -Leaf $w.Path
            $matchesSkip = [bool] ($SkipPattern | Where-Object { $leaf -like $_ })
            # Idle times first: git status below may rewrite the index.
            $idle = 0.0; $op = ''; $inUse = $false
            if ($exists -and -not $w.Prunable -and -not $outside) {
                $gitDir = (& git -C $w.Path rev-parse --absolute-git-dir 2>$null)
                $paths = @($w.Path, (Join-Path $w.Path 'node_modules'), (Join-Path $w.Path 'web\node_modules'))
                if ($gitDir) {
                    $paths += @('index', 'HEAD', 'logs\HEAD', 'ORIG_HEAD', 'FETCH_HEAD' | ForEach-Object { Join-Path $gitDir $_ })
                    $op = Get-GitOperation -GitDir $gitDir
                }
                $latest = Get-LatestWriteTime -Paths $paths
                $idle = if ($latest -eq [datetime]::MinValue) { 0.0 } else { ($nowUtc - $latest).TotalHours }
                $inUse = [bool] ($cmdLines | Where-Object { $_.IndexOf($w.Path, [StringComparison]::OrdinalIgnoreCase) -ge 0 } | Select-Object -First 1)
            }
            $dirty = 0; $statusFailed = $false; $inMain = $false; $prMerged = $false
            $preVerdict = Get-CleanupVerdict -IsPrimary $false -Exists $exists -Prunable $w.Prunable -OutsideWorkspace $outside -Locked $w.Locked `
                -MatchesSkip $matchesSkip -OperationInProgress $op -InUse $inUse -IdleHoursSeen $idle -IdleHoursNeeded $IdleHours `
                -DirtyCount 0 -StatusFailed $false -InMain $true -PrMerged $true
            if ($preVerdict -eq 'removable') {
                $st = & git -C $w.Path status --porcelain 2>$null
                if ($LASTEXITCODE -ne 0) { $statusFailed = $true } else { $dirty = @($st | Where-Object { $_ }).Count }
                if ($w.Head) {
                    & git -C $repo merge-base --is-ancestor $w.Head origin/main 2>$null
                    $inMain = ($LASTEXITCODE -eq 0)
                    $prMerged = ($null -ne $prHeads -and $prHeads.Contains($w.Head))
                }
            }
            $verdict = Get-CleanupVerdict -IsPrimary $false -Exists $exists -Prunable $w.Prunable -OutsideWorkspace $outside -Locked $w.Locked `
                -MatchesSkip $matchesSkip -OperationInProgress $op -InUse $inUse -IdleHoursSeen $idle -IdleHoursNeeded $IdleHours `
                -DirtyCount $dirty -StatusFailed $statusFailed -InMain $inMain -PrMerged $prMerged
            $label = "{0} [{1}]" -f $w.Path, $w.Branch
            if ($verdict -ne 'removable') { Write-CleanupLine "  SKIP $label : $($verdict.Substring(6))"; $skipped++; continue }
            if ($attempts -ge $MaxRemovals) { Write-CleanupLine "  SKIP $label : -MaxRemovals ($MaxRemovals) reached"; $skipped++; continue }

            $attempts++
            $how = if ($inMain) { 'in origin/main' } else { 'merged pull request' }
            $toolArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $tool, '-Path', $w.Path)
            if (-not $Live) { $toolArgs += '-WhatIf' }
            $toolOut = & powershell.exe @toolArgs 2>&1 | ForEach-Object { "$_" }
            $code = $LASTEXITCODE
            $first = (@($toolOut) | Where-Object { $_ -match '^\[(REFUSED|ERROR)\]' } | Select-Object -First 1)
            if ($code -eq 0) {
                if ($Live) { Write-CleanupLine "  REMOVED $label ($how, idle $('{0:N0}' -f $idle) h)"; $removed++ }
                else { Write-CleanupLine "  WOULD REMOVE $label ($how, idle $('{0:N0}' -f $idle) h)"; $wouldRemove++ }
            } elseif ($code -eq 1) {
                Write-CleanupLine "  SKIP $label : holds links (remove_worktree.ps1 refused)"; $skipped++
            } else {
                Write-CleanupLine "  FAILED $label : remove_worktree.ps1 exit $code $first"; $skipped++
                if ($code -eq 5) { $exit = 1 }
            }
        }
    }

    $freeAfter = $null
    try { $freeAfter = (Get-PSDrive -Name $ws.Substring(0, 1)).Free } catch { }
    Write-CleanupLine ("DONE {0}  removed={1}  would-remove={2}  skipped={3}  free={4}" -f $mode, $removed, $wouldRemove, $skipped,
        $(if ($null -ne $freeAfter) { '{0:N1} GB' -f ($freeAfter / 1GB) } else { 'unknown' }))
    return $exit
}

if ($MyInvocation.InvocationName -ne '.') {
    $code = 3
    try { $code = Invoke-WorktreeCleanup } catch { Write-CleanupLine "ERROR unexpected: $($_.Exception.Message)"; $code = 3 }
    exit $code
}
