<#
.SYNOPSIS
    Tests for tools/run_worktree_cleanup.ps1 (nightly worktree clean-up).

.DESCRIPTION
    1. Get-CleanupVerdict, the pure decision, case by case.
    2. End to end in a throwaway workspace under %TEMP%: a bare origin, a
       primary checkout with tools/remove_worktree.ps1, and one worktree per
       case (merged+old, merged+dirty, untracked file, not merged, recently
       active, *-fo-shared, holds a junction, squash-merged commit). A dry run
       must remove nothing; a live run must remove only the merged, clean, idle,
       link-free one; -Live before -NotBefore must refuse with exit 2.
    Nothing outside the temp folder is touched.

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_worktree_cleanup.ps1
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$script:Failures = 0
function Assert-That([string] $Name, [bool] $Ok) {
    if ($Ok) { Write-Host "[PASS] $Name" } else { Write-Host "[FAIL] $Name"; $script:Failures++ }
}

$cleanup = Join-Path $PSScriptRoot 'run_worktree_cleanup.ps1'
. $cleanup

# --- 1. the pure decision -----------------------------------------------------
$base = @{ IsPrimary = $false; Exists = $true; Prunable = $false; Locked = $false; MatchesSkip = $false
           IdleHoursSeen = 48; IdleHoursNeeded = 24; DirtyCount = 0; StatusFailed = $false; InMain = $true; PrMerged = $false }
function Verdict([hashtable] $Change) { $h = $base.Clone(); foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }; Get-CleanupVerdict @h }
Assert-That 'merged, clean, idle -> removable' ((Verdict @{}) -eq 'removable')
Assert-That 'squash-merged (PR head) -> removable' ((Verdict @{ InMain = $false; PrMerged = $true }) -eq 'removable')
Assert-That 'primary -> skip' ((Verdict @{ IsPrimary = $true }) -like 'skip: primary*')
Assert-That 'prunable -> skip' ((Verdict @{ Prunable = $true }) -like 'skip: folder missing*')
Assert-That 'locked -> skip' ((Verdict @{ Locked = $true }) -eq 'skip: locked')
Assert-That 'skip pattern -> skip' ((Verdict @{ MatchesSkip = $true }) -like 'skip: matches a skip pattern*')
Assert-That 'active 2 h ago -> skip' ((Verdict @{ IdleHoursSeen = 2 }) -like 'skip: active*')
Assert-That 'exactly at the idle limit -> removable' ((Verdict @{ IdleHoursSeen = 24 }) -eq 'removable')
Assert-That 'dirty -> skip' ((Verdict @{ DirtyCount = 3 }) -eq 'skip: 3 uncommitted')
Assert-That 'status failed -> skip' ((Verdict @{ StatusFailed = $true }) -eq 'skip: git status failed')
Assert-That 'not merged -> skip' ((Verdict @{ InMain = $false; PrMerged = $false }) -eq 'skip: not merged')
Assert-That 'dirty wins over not merged (nothing is lost either way)' ((Verdict @{ DirtyCount = 1; InMain = $false }) -eq 'skip: 1 uncommitted')

# --- 2. end to end ---------------------------------------------------------------
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("wtclean-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp | Out-Null
function G { & git @args 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { throw "git $args failed" } }
try {
    $ws = Join-Path $tmp 'ws'; New-Item -ItemType Directory -Path $ws | Out-Null
    $origin = Join-Path $tmp 'origin.git'
    G init -q --bare -b main $origin
    $repo = Join-Path $ws 'repoA'
    G clone -q $origin $repo
    G -C $repo config user.email 'test@example.invalid'; G -C $repo config user.name 'test'
    New-Item -ItemType Directory -Path (Join-Path $repo 'tools') | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'remove_worktree.ps1') (Join-Path $repo 'tools\remove_worktree.ps1')
    Set-Content -Path (Join-Path $repo 'a.txt') -Value 'one'
    G -C $repo add -A; G -C $repo commit -q -m one; G -C $repo push -q origin main

    $wtRoot = Join-Path $ws '.repo-worktrees'
    function New-Wt([string] $Name) { $p = Join-Path $wtRoot $Name; G -C $repo worktree add -q -b $Name $p origin/main; return $p }
    $merged   = New-Wt 'merged-old'
    $dirty    = New-Wt 'merged-dirty'; Add-Content -Path (Join-Path $dirty 'a.txt') -Value 'edit'
    $untr     = New-Wt 'merged-untracked'; Set-Content -Path (Join-Path $untr 'new.txt') -Value 'x'
    $unmerged = New-Wt 'not-merged'
    G -C $unmerged config user.email 'test@example.invalid'; G -C $unmerged config user.name 'test'
    Set-Content -Path (Join-Path $unmerged 'b.txt') -Value 'b'; G -C $unmerged add -A; G -C $unmerged commit -q -m b
    $recent   = New-Wt 'merged-recent'
    $shared   = New-Wt 'nba-fo-shared'
    $linked   = New-Wt 'merged-linked'
    $linkTarget = Join-Path $tmp 'elsewhere'; New-Item -ItemType Directory -Path $linkTarget | Out-Null
    Set-Content -Path (Join-Path $linkTarget 'keep.txt') -Value 'must survive'
    New-Item -ItemType Junction -Path (Join-Path $linked 'node_modules') -Target $linkTarget | Out-Null
    # Ignore the junction so the worktree is otherwise clean, like a real node_modules.
    Set-Content -Path (Join-Path $repo '.git\info\exclude') -Value 'node_modules'

    # "Now" is 48 h ahead, so everything looks idle except merged-recent, which we touch to 1 h before "now".
    $fakeNow = (Get-Date).AddHours(48)
    $soon = $fakeNow.AddHours(-1)
    $recentGitDir = (& git -C $recent rev-parse --absolute-git-dir)
    foreach ($p in @($recent, (Join-Path $recentGitDir 'index'), (Join-Path $recentGitDir 'HEAD'))) { (Get-Item -LiteralPath $p -Force).LastWriteTime = $soon }
    $nowText = $fakeNow.ToString('o')
    $common = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $cleanup, '-Workspace', $ws, '-Repos', 'repoA',
                '-NoPullRequests', '-NoTaskCheck', '-Now', $nowText, '-LogDir', (Join-Path $tmp 'logs'))

    $dry = & powershell.exe @common 2>&1 | ForEach-Object { "$_" }
    $dryCode = $LASTEXITCODE
    $dryText = $dry -join "`n"
    Assert-That "dry run exits 0 (got $dryCode)" ($dryCode -eq 0)
    Assert-That 'dry run: merged-old would be removed' ($dryText -match 'WOULD REMOVE .*merged-old')
    Assert-That 'dry run: merged-dirty skipped as uncommitted' ($dryText -match 'SKIP .*merged-dirty.*uncommitted')
    Assert-That 'dry run: untracked file counts as work' ($dryText -match 'SKIP .*merged-untracked.*uncommitted')
    Assert-That 'dry run: not-merged skipped' ($dryText -match 'SKIP .*not-merged.*not merged')
    Assert-That 'dry run: merged-recent skipped as active' ($dryText -match 'SKIP .*merged-recent.*active')
    Assert-That 'dry run: *-fo-shared skipped by pattern' ($dryText -match 'SKIP .*nba-fo-shared.*skip pattern')
    Assert-That 'dry run: junction worktree skipped as holding links' ($dryText -match 'SKIP .*merged-linked.*holds links')
    Assert-That 'dry run removed nothing' ((Test-Path $merged) -and (Test-Path $linked))
    Assert-That 'dry run wrote the log with a DONE line' ((Get-Content (Join-Path $tmp 'logs\worktree-cleanup.log') -Raw) -match 'DONE DRY RUN')

    $early = & powershell.exe @common -Live -NotBefore ($fakeNow.AddDays(1).ToString('yyyy-MM-dd')) 2>&1 | ForEach-Object { "$_" }
    Assert-That "-Live before -NotBefore refuses with exit 2 (got $LASTEXITCODE)" ($LASTEXITCODE -eq 2)
    Assert-That '-Live before -NotBefore removed nothing' (Test-Path $merged)

    $liveOut = & powershell.exe @common -Live -NotBefore ($fakeNow.AddDays(-1).ToString('yyyy-MM-dd')) 2>&1 | ForEach-Object { "$_" }
    $liveCode = $LASTEXITCODE
    $liveText = $liveOut -join "`n"
    Assert-That "live run exits 0 (got $liveCode)" ($liveCode -eq 0)
    Assert-That 'live run removed merged-old' ((-not (Test-Path $merged)) -and ($liveText -match 'REMOVED .*merged-old'))
    foreach ($kept in @($dirty, $untr, $unmerged, $recent, $shared, $linked)) {
        Assert-That "live run kept $(Split-Path -Leaf $kept)" (Test-Path $kept)
    }
    Assert-That 'junction target untouched' ((Get-Content (Join-Path $linkTarget 'keep.txt')) -eq 'must survive')
    Assert-That 'uncommitted edit still there' ((Get-Content (Join-Path $dirty 'a.txt')) -contains 'edit')

    $capped = & powershell.exe @common -MaxRemovals 0 2>&1 | ForEach-Object { "$_" }
    Assert-That '-MaxRemovals 0 removes and proposes nothing' (-not (($capped -join "`n") -match 'WOULD REMOVE'))
}
catch { Write-Host "[FAIL] end-to-end test threw: $($_.Exception.Message)"; $script:Failures++ }
finally {
    # Remove the junction on its own first (never recursively through it), then the temp tree.
    try { $j = Join-Path $tmp 'ws\.repo-worktrees\merged-linked\node_modules'; if (Test-Path $j) { [System.IO.Directory]::Delete($j, $false) } } catch { }
    try { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}

if ($script:Failures -gt 0) { Write-Host "$script:Failures check(s) failed"; exit 1 }
Write-Host 'all checks passed'
exit 0
