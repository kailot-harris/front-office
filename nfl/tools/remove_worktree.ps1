<#
.SYNOPSIS
    Remove a git worktree of this repository only when it holds no directory links.

.DESCRIPTION
    NFL_analytics issue #151, ported unchanged in logic from NBA_analytics #163.
    On 2026-11-16, in the NBA repo, plain `git worktree remove` followed Windows
    directory junctions (web/node_modules, cache/) from worktrees into the primary
    checkout and deleted files there, silently emptying the primary's cache/. This
    repo had the same kind of link (web/node_modules junctions in three worktrees).
    This guard removes a worktree only when that cannot happen:

      1. Refuses the primary checkout (the main worktree, the first entry of
         `git worktree list --porcelain`).
      2. Refuses a path that is not a registered worktree of this repository.
      3. Scans the worktree for reparse points (junctions, symlinks, mount points,
         any directory or file link) without following any of them. If it finds
         one, it refuses and lists each, with its target where Windows reports it.
         Delete each link on its own first, never recursively, for example
         `cmd /c rmdir "<link>"` or `[System.IO.Directory]::Delete("<link>", $false)`,
         then run this script again.
      4. Looks for live processes running out of the worktree (a hung `vitest run`,
         a `next` build, an editor). Windows will not let git delete a file another
         process holds open, and git's own failure path is not atomic: on 2026-12-07
         it deregistered `.nfl-worktrees/livewall-resort-flake` and deleted most of
         its files, then failed on `web/` with "Invalid argument" because a
         `vitest run` started four hours earlier still held `web/node_modules`. The
         result was a half-deleted tree that `git worktree list` no longer mentioned.
         Refusing up front is the only way to keep that from happening again.
      5. Only then runs `git worktree remove` (never --force: git still refuses a
         worktree with uncommitted changes).
      6. If the removal fails anyway, re-reads the actual state (still registered?
         directory still there? `.git` file still there?) and says which of the three
         it found, because "the command failed" and "nothing happened" are not the
         same thing.

    Two modes:
      -WhatIf   read-only check: runs steps 1-4 and changes nothing.
                Exit 0 = nothing blocking; exit 1 = links found (each listed);
                exit 7 = a process is running out of the worktree.
      (no flag) guarded removal: steps 1-4.

    "This repository" is the one this script lives in (its parent folder's repo).

.PARAMETER Path
    The worktree to remove.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/remove_worktree.ps1 -Path ..\.nfl-worktrees\<name> -WhatIf

.NOTES
    Exit codes: 0 removed (or -WhatIf found nothing blocking), 1 links found,
    2 path is the primary checkout, 3 path is not a registered worktree,
    4 the scan could not read part of the worktree, 5 git worktree remove failed
    and the worktree is intact, 6 this script's folder is not inside a git
    repository, 7 a live process is running out of the worktree, 8 the removal
    failed partway and the worktree is now in a half-removed state.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [string]$Path
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Get-NormalPath([string]$p) {
    $full = [System.IO.Path]::GetFullPath($p.Replace('/', '\'))
    return $full.TrimEnd('\')
}

$repoDir = Split-Path -Parent $PSScriptRoot
$porcelain = & git -C $repoDir worktree list --porcelain 2>$null
if ($LASTEXITCODE -ne 0 -or -not $porcelain) {
    Write-Host "[ERROR] remove_worktree.ps1: '$repoDir' is not inside a git repository."
    exit 6
}

$worktrees = @()
foreach ($line in $porcelain) {
    if ($line -like 'worktree *') { $worktrees += (Get-NormalPath $line.Substring(9)) }
}
$mainWorktree = $worktrees[0]

if ([System.IO.Path]::IsPathRooted($Path)) {
    $target = Get-NormalPath $Path
} else {
    $target = Get-NormalPath (Join-Path (Get-Location).ProviderPath $Path)
}

if ($target -ieq $mainWorktree) {
    Write-Host "[REFUSED] '$target' is the primary checkout (main worktree). This script never removes it."
    exit 2
}
if (-not ($worktrees | Where-Object { $_ -ieq $target })) {
    Write-Host "[REFUSED] '$target' is not a registered worktree of this repository."
    Write-Host "          Registered worktrees: see 'git worktree list'."
    exit 3
}

# Walk the tree without following links: a reparse point is recorded and never entered.
$links = New-Object System.Collections.Generic.List[object]
$unreadable = New-Object System.Collections.Generic.List[string]
$pending = New-Object System.Collections.Generic.Stack[System.IO.DirectoryInfo]
$rootInfo = New-Object System.IO.DirectoryInfo($target)
if ($rootInfo.Exists) {
    if ($rootInfo.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        $links.Add($rootInfo)
    } else {
        $pending.Push($rootInfo)
    }
}
while ($pending.Count -gt 0) {
    $dir = $pending.Pop()
    try {
        $entries = $dir.GetFileSystemInfos()
    } catch {
        $unreadable.Add($dir.FullName)
        continue
    }
    foreach ($e in $entries) {
        if ($e.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            $links.Add($e)
        } elseif ($e -is [System.IO.DirectoryInfo]) {
            $pending.Push($e)
        }
    }
}

if ($links.Count -gt 0) {
    Write-Host "[REFUSED] '$target' contains $($links.Count) link(s) (reparse points). git worktree remove could follow them and delete the target's files:"
    foreach ($l in $links) {
        $kind = 'link'
        $dest = '(target not reported)'
        try {
            $item = Get-Item -LiteralPath $l.FullName -Force
            if ($item.PSObject.Properties['LinkType'] -and $item.LinkType) { $kind = $item.LinkType }
            if ($item.PSObject.Properties['Target'] -and $item.Target) { $dest = ($item.Target | Select-Object -First 1) }
        } catch { }
        Write-Host "  - [$kind] $($l.FullName) -> $dest"
    }
    Write-Host "Delete each link on its own, non-recursively (cmd /c rmdir `"<link>`"), then run this script again."
    exit 1
}
if ($unreadable.Count -gt 0) {
    Write-Host "[REFUSED] Could not read $($unreadable.Count) folder(s) under '$target', so the link scan is incomplete:"
    foreach ($u in $unreadable) { Write-Host "  - $u" }
    exit 4
}

# Live processes running out of the worktree. Windows refuses to delete a file another
# process holds open, and git's removal is not atomic: it deregisters the worktree and
# deletes what it can, so one held file leaves a half-removed tree that no longer shows
# up in `git worktree list`. Checking first is what keeps that from happening.
$holders = New-Object System.Collections.Generic.List[object]
$targetPrefix = $target + [System.IO.Path]::DirectorySeparatorChar
# Load the CIM cmdlets with -WhatIf suppressed: under -WhatIf, auto-loading the module
# narrates every alias it sets ("What if: ... Set Alias"), burying the real output.
# Import-Module takes no -WhatIf of its own, so the preference is what has to be set.
$savedWhatIf = $WhatIfPreference
$WhatIfPreference = $false
Import-Module CimCmdlets -ErrorAction SilentlyContinue
$WhatIfPreference = $savedWhatIf
try {
    foreach ($proc in Get-CimInstance Win32_Process -ErrorAction Stop) {
        $cmd = $proc.CommandLine
        $exe = $proc.ExecutablePath
        $hit = $false
        foreach ($field in @($cmd, $exe)) {
            if ($field -and ($field.IndexOf($targetPrefix, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)) { $hit = $true }
        }
        if ($hit -and $proc.ProcessId -ne $PID) { $holders.Add($proc) }
    }
} catch {
    # No process inventory (no WMI, or no permission): say so rather than implying a clean check.
    Write-Host "[WARN] Could not list running processes, so this script cannot tell whether one is"
    Write-Host "       running out of '$target'. If the removal fails on a held file, close whatever"
    Write-Host "       is using the worktree and run this script again."
}
if ($holders.Count -gt 0) {
    Write-Host "[REFUSED] $($holders.Count) running process(es) are using '$target'. git worktree remove"
    Write-Host "          would deregister the worktree, delete what it can, and then fail on the files"
    Write-Host "          they hold open, leaving a half-removed tree:"
    foreach ($h in $holders) {
        $line = $h.CommandLine
        if (-not $line) { $line = $h.ExecutablePath }
        if (-not $line) { $line = '(no command line reported)' }
        if ($line.Length -gt 160) { $line = $line.Substring(0, 160) + '...' }
        Write-Host "  - pid $($h.ProcessId) $($h.Name): $line"
    }
    Write-Host "Stop each one (it is finished work in a worktree you are deleting), then run this script again."
    exit 7
}

Write-Host "[OK] '$target' is a registered worktree with no links and no process using it."
if ($PSCmdlet.ShouldProcess($target, 'git worktree remove')) {
    & git -C $repoDir worktree remove $target
    if ($LASTEXITCODE -ne 0) {
        $failed = $LASTEXITCODE
        # git's removal is not atomic, so do not claim nothing happened: go and look.
        $after = & git -C $repoDir worktree list --porcelain 2>$null
        $stillRegistered = $false
        foreach ($line in $after) {
            if ($line -like 'worktree *' -and ((Get-NormalPath $line.Substring(9)) -ieq $target)) { $stillRegistered = $true }
        }
        $dirThere = Test-Path -LiteralPath $target
        $gitFileThere = Test-Path -LiteralPath (Join-Path $target '.git')
        if ($stillRegistered -and $dirThere -and $gitFileThere) {
            Write-Host "[ERROR] git worktree remove failed (exit $failed). The worktree is intact: still"
            Write-Host "        registered, directory and .git still present. Nothing was changed."
            exit 5
        }
        Write-Host "[PARTIAL] git worktree remove failed (exit $failed) AFTER changing things. Current state:"
        Write-Host "          registered in git worktree list : $stillRegistered"
        Write-Host "          directory still on disk          : $dirThere"
        Write-Host "          .git file still present          : $gitFileThere"
        Write-Host "          path                             : $target"
        Write-Host "        This is a half-removed worktree, not an untouched one. Do not repair and"
        Write-Host "        continue: record the incident, audit every worktree, and report the leftover"
        Write-Host "        path to the user before deleting anything (see CLAUDE.md, worktree links)."
        exit 8
    }
    Write-Host "[REMOVED] $target"
} else {
    Write-Host "[WHATIF] Nothing was changed."
}
exit 0
