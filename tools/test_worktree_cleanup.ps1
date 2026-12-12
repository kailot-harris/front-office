<#
.SYNOPSIS
    Tests for tools/run_worktree_cleanup.ps1 (nightly worktree clean-up).

.DESCRIPTION
    1. Get-CleanupVerdict, the pure decision, case by case.
    2. End to end in a throwaway workspace under %TEMP%. Every path has a
       space in it ("work space", "repo A", ".repo worktrees"), like
       "NBA Analytics", so the real removal and the powershell.exe argument
       quoting are exercised. A bare origin whose config URL is a GitHub URL
       (rewritten to the local bare repo with insteadOf), a primary checkout
       with tools/remove_worktree.ps1, a stand-in gh that lists merged pull
       requests, and one worktree per case: merged+idle, uncommitted edit,
       untracked file, not merged, recently active, *-fo-shared, holds a
       junction, rebase in progress, outside the workspace, squash-merged
       into main (pull-request head), and merged into a feature branch.
       Idle worktrees are made idle by setting their file times 48 h back
       (a live run uses the real clock). A dry run must remove nothing; a
       live run must remove only the merged, clean, idle, link-free one;
       -Live before -NotBefore must refuse with exit 2; -MaxRemovals caps
       attempts, refusals included.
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
$base = @{ IsPrimary = $false; Exists = $true; Prunable = $false; OutsideWorkspace = $false; Locked = $false; MatchesSkip = $false
           OperationInProgress = ''; InUse = $false
           IdleHoursSeen = 48; IdleHoursNeeded = 24; DirtyCount = 0; StatusFailed = $false; InMain = $true; PrMerged = $false }
function Verdict([hashtable] $Change) { $h = $base.Clone(); foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }; Get-CleanupVerdict @h }
Assert-That 'merged, clean, idle -> removable' ((Verdict @{}) -eq 'removable')
Assert-That 'squash-merged (PR head) -> removable' ((Verdict @{ InMain = $false; PrMerged = $true }) -eq 'removable')
Assert-That 'primary -> skip' ((Verdict @{ IsPrimary = $true }) -like 'skip: primary*')
Assert-That 'prunable -> skip' ((Verdict @{ Prunable = $true }) -like 'skip: folder missing*')
Assert-That 'outside the workspace -> skip' ((Verdict @{ OutsideWorkspace = $true }) -eq 'skip: outside the workspace')
Assert-That 'locked -> skip' ((Verdict @{ Locked = $true }) -eq 'skip: locked')
Assert-That 'skip pattern -> skip' ((Verdict @{ MatchesSkip = $true }) -like 'skip: matches a skip pattern*')
Assert-That 'rebase in progress -> skip' ((Verdict @{ OperationInProgress = 'rebase' }) -eq 'skip: rebase in progress')
Assert-That 'in use by a process -> skip' ((Verdict @{ InUse = $true }) -eq 'skip: in use by a running process')
Assert-That 'active 2 h ago -> skip' ((Verdict @{ IdleHoursSeen = 2 }) -like 'skip: active*')
Assert-That 'exactly at the idle limit -> removable' ((Verdict @{ IdleHoursSeen = 24 }) -eq 'removable')
Assert-That 'dirty -> skip' ((Verdict @{ DirtyCount = 3 }) -eq 'skip: 3 uncommitted')
Assert-That 'status failed -> skip' ((Verdict @{ StatusFailed = $true }) -eq 'skip: git status failed')
Assert-That 'not merged -> skip' ((Verdict @{ InMain = $false; PrMerged = $false }) -eq 'skip: not merged')
Assert-That 'dirty wins over not merged (nothing is lost either way)' ((Verdict @{ DirtyCount = 1; InMain = $false }) -eq 'skip: 1 uncommitted')
Assert-That 'path check: inside' (Test-UnderFolder -Path 'C:\a b\c\d' -Root 'C:\a b\c')
Assert-That 'path check: sibling with the same prefix is outside' (-not (Test-UnderFolder -Path 'C:\a b\cd\e' -Root 'C:\a b\c'))
Assert-That 'path check: the root itself is outside' (-not (Test-UnderFolder -Path 'C:\a b\c' -Root 'C:\a b\c'))

# --- 2. end to end ---------------------------------------------------------------
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("wtclean test " + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp | Out-Null
function G { & git @args 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { throw "git $args failed" } }
$linkTarget = Join-Path $tmp 'elsewhere'
$junction = ''
try {
    $ws = Join-Path $tmp 'work space'; New-Item -ItemType Directory -Path $ws | Out-Null
    $origin = Join-Path $tmp 'origin.git'
    G init -q --bare -b main $origin
    $repo = Join-Path $ws 'repo A'
    G clone -q $origin $repo
    G -C $repo config user.email 'test@example.invalid'; G -C $repo config user.name 'test'
    New-Item -ItemType Directory -Path (Join-Path $repo 'tools') | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'remove_worktree.ps1') (Join-Path $repo 'tools\remove_worktree.ps1')
    Set-Content -Path (Join-Path $repo 'a.txt') -Value 'one'
    G -C $repo add -A; G -C $repo commit -q -m one; G -C $repo push -q origin main
    # The configured URL is a GitHub one (so the pull-request lookup finds a slug); fetches go to the local bare repo.
    $fakeUrl = 'https://github.com/wtclean-test/repo-a.git'
    G -C $repo remote set-url origin $fakeUrl
    G -C $repo config ("url." + $origin.Replace('\', '/') + ".insteadOf") $fakeUrl
    G -C $repo fetch -q origin

    $wtRoot = Join-Path $ws '.repo worktrees'
    function New-Wt([string] $Name, [string] $Parent = $wtRoot) { $p = Join-Path $Parent "$Name wt"; G -C $repo worktree add -q -b $Name $p origin/main; return $p }
    function Add-Commit([string] $Dir, [string] $File) {
        G -C $Dir config user.email 'test@example.invalid'; G -C $Dir config user.name 'test'
        Set-Content -Path (Join-Path $Dir $File) -Value $File; G -C $Dir add -A; G -C $Dir commit -q -m $File
        return (& git -C $Dir rev-parse HEAD)
    }
    $merged   = New-Wt 'merged-old'
    $dirty    = New-Wt 'merged-dirty'; Add-Content -Path (Join-Path $dirty 'a.txt') -Value 'edit'
    $untr     = New-Wt 'merged-untracked'; Set-Content -Path (Join-Path $untr 'new.txt') -Value 'x'
    $unmerged = New-Wt 'not-merged'; [void] (Add-Commit $unmerged 'b.txt')
    $recent   = New-Wt 'merged-recent'
    $shared   = New-Wt 'nba-fo-shared'
    # Rename so the folder leaf matches *-fo-shared exactly, as the real ones do.
    $sharedDir = Join-Path $wtRoot 'nba-fo-shared'; G -C $repo worktree move $shared $sharedDir; $shared = $sharedDir
    $linked   = New-Wt 'merged-linked'
    $rebasing = New-Wt 'merged-rebasing'
    $outside  = New-Wt 'outside-old' -Parent (Join-Path $tmp 'not the workspace')
    $squash   = New-Wt 'squash-merged';     $squashHead  = Add-Commit $squash 'c.txt'
    $toFeat   = New-Wt 'merged-to-feature'; $featureHead = Add-Commit $toFeat 'd.txt'

    New-Item -ItemType Directory -Path $linkTarget | Out-Null
    Set-Content -Path (Join-Path $linkTarget 'keep.txt') -Value 'must survive'
    $junction = Join-Path $linked 'node_modules'
    New-Item -ItemType Junction -Path $junction -Target $linkTarget | Out-Null
    # Ignore the junction so the worktree is otherwise clean, like a real node_modules.
    Set-Content -Path (Join-Path $repo '.git\info\exclude') -Value 'node_modules'
    New-Item -ItemType Directory -Path (Join-Path (& git -C $rebasing rev-parse --absolute-git-dir) 'rebase-merge') | Out-Null

    # Stand-in gh: two merged pull requests, one into main, one into a feature branch.
    $ghDir = Join-Path $tmp 'fake gh'; New-Item -ItemType Directory -Path $ghDir | Out-Null
    $prs = "[{`"headRefOid`":`"$squashHead`",`"baseRefName`":`"main`"},{`"headRefOid`":`"$featureHead`",`"baseRefName`":`"feature-x`"}]"
    [System.IO.File]::WriteAllText((Join-Path $ghDir 'prs.json'), $prs)
    $fakeGh = Join-Path $ghDir 'gh.cmd'
    [System.IO.File]::WriteAllText($fakeGh, "@echo off`r`ntype `"%~dp0prs.json`"`r`n")

    # Make every worktree except merged-recent look idle: file times 48 h back.
    # A junction's own time can only be set without following it (FILE_FLAG_OPEN_REPARSE_POINT).
    Add-Type -Namespace WtCleanTest -Name Native -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
public static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr sec, uint disp, uint flags, IntPtr tmpl);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool SetFileTime(Microsoft.Win32.SafeHandles.SafeFileHandle h, IntPtr c, IntPtr a, ref long w);
'@
    function Set-LinkTime([string] $Path, [datetime] $When) {
        # FILE_WRITE_ATTRIBUTES, share all, OPEN_EXISTING, BACKUP_SEMANTICS | OPEN_REPARSE_POINT
        $h = [WtCleanTest.Native]::CreateFileW($Path, 0x100, 7, [IntPtr]::Zero, 3, 0x02200000, [IntPtr]::Zero)
        if ($h.IsInvalid) { throw "cannot open $Path" }
        try { $ft = $When.ToFileTimeUtc(); if (-not [WtCleanTest.Native]::SetFileTime($h, [IntPtr]::Zero, [IntPtr]::Zero, [ref] $ft)) { throw "cannot set time on $Path" } }
        finally { $h.Dispose() }
    }
    $old = (Get-Date).AddHours(-48)
    function Set-AllIdle {
        foreach ($wt in @($merged, $dirty, $untr, $unmerged, $shared, $linked, $rebasing, $outside, $squash, $toFeat)) {
            if (-not (Test-Path -LiteralPath $wt)) { continue }
            $gd = (& git -C $wt rev-parse --absolute-git-dir)
            foreach ($p in @($wt, (Join-Path $wt 'node_modules'), (Join-Path $gd 'index'), (Join-Path $gd 'HEAD'), (Join-Path $gd 'logs\HEAD'), (Join-Path $gd 'ORIG_HEAD'), (Join-Path $gd 'FETCH_HEAD'))) {
                if (Test-Path -LiteralPath $p) { Set-LinkTime $p $old }
            }
        }
    }
    $common = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $cleanup, '-Workspace', $ws, '-Repos', 'repo A',
                '-NoTaskCheck', '-SkipPattern', '*-fo-shared', '-LogDir', (Join-Path $tmp 'log dir'))

    Set-AllIdle
    $dry = & powershell.exe @common -GhCommand $fakeGh 2>&1 | ForEach-Object { "$_" }
    $dryCode = $LASTEXITCODE
    $dryText = $dry -join "`n"
    Assert-That "dry run exits 0 (got $dryCode)" ($dryCode -eq 0)
    Assert-That 'dry run: merged-old would be removed (path with spaces)' ($dryText -match 'WOULD REMOVE .*merged-old wt.*in origin/main')
    Assert-That 'dry run: squash-merged into main would be removed via the PR list' ($dryText -match 'WOULD REMOVE .*squash-merged wt.*merged pull request')
    Assert-That 'dry run: PR merged into a feature branch is not merged' ($dryText -match 'SKIP .*merged-to-feature wt.*not merged')
    Assert-That 'dry run: merged-dirty skipped as uncommitted' ($dryText -match 'SKIP .*merged-dirty wt.*uncommitted')
    Assert-That 'dry run: untracked file counts as work' ($dryText -match 'SKIP .*merged-untracked wt.*uncommitted')
    Assert-That 'dry run: not-merged skipped' ($dryText -match 'SKIP .*not-merged wt.*not merged')
    Assert-That 'dry run: merged-recent skipped as active' ($dryText -match 'SKIP .*merged-recent wt.*active')
    $skipDefault = ([System.Management.Automation.Language.Parser]::ParseFile($cleanup, [ref]$null, [ref]$null)).ParamBlock.Parameters |
        Where-Object { $_.Name.VariablePath.UserPath -eq 'SkipPattern' }
    Assert-That 'SkipPattern skips nothing by default' ($skipDefault.DefaultValue.Extent.Text -eq '@()')
    Assert-That 'dry run: *-fo-shared skipped by pattern' ($dryText -match 'SKIP .*nba-fo-shared.*skip pattern')
    Assert-That 'dry run: junction worktree skipped as holding links' ($dryText -match 'SKIP .*merged-linked wt.*holds links')
    if ($dryText -notmatch "SKIP .*merged-linked wt.*holds links") { $dry | Where-Object { $_ -match "merged-linked" } | ForEach-Object { Write-Host "  got: $_" } }
    Assert-That 'dry run: rebase in progress skipped' ($dryText -match 'SKIP .*merged-rebasing wt.*rebase in progress')
    Assert-That 'dry run: worktree outside the workspace skipped' ($dryText -match 'SKIP .*outside-old wt.*outside the workspace')
    Assert-That 'dry run removed nothing' ((Test-Path $merged) -and (Test-Path $linked) -and (Test-Path $squash))
    Assert-That 'dry run wrote the log with a DONE line' ((Get-Content -LiteralPath (Join-Path $tmp 'log dir\worktree-cleanup.log') -Raw) -match 'DONE DRY RUN')

    $early = & powershell.exe @common -Live -NotBefore ((Get-Date).AddDays(1).ToString('yyyy-MM-dd')) 2>&1 | ForEach-Object { "$_" }
    Assert-That "-Live before -NotBefore refuses with exit 2 (got $LASTEXITCODE)" ($LASTEXITCODE -eq 2)
    Assert-That '-Live before -NotBefore removed nothing' (Test-Path $merged)

    Set-AllIdle
    # -GhCommand and -NoTaskCheck are passed but must be ignored; -NoPullRequests keeps the real gh off the network.
    $liveOut = & powershell.exe @common -Live -NoPullRequests -GhCommand $fakeGh -NotBefore ((Get-Date).AddDays(-1).ToString('yyyy-MM-dd')) 2>&1 | ForEach-Object { "$_" }
    $liveCode = $LASTEXITCODE
    $liveText = $liveOut -join "`n"
    Assert-That "live run exits 0 (got $liveCode)" ($liveCode -eq 0)
    Assert-That 'live run warns that the test hooks are ignored' ($liveText -match 'test hooks and are ignored under -Live')
    Assert-That 'live run removed merged-old (path with spaces)' ((-not (Test-Path $merged)) -and ($liveText -match 'REMOVED .*merged-old wt'))
    foreach ($kept in @($dirty, $untr, $unmerged, $recent, $shared, $linked, $rebasing, $outside, $squash, $toFeat)) {
        Assert-That "live run kept $(Split-Path -Leaf $kept)" (Test-Path $kept)
    }
    Assert-That 'junction target untouched' ((Get-Content -LiteralPath (Join-Path $linkTarget 'keep.txt')) -eq 'must survive')
    Assert-That 'uncommitted edit still there' ((Get-Content -LiteralPath (Join-Path $dirty 'a.txt')) -contains 'edit')

    Set-AllIdle
    $capped = (& powershell.exe @common -MaxRemovals 0 -GhCommand $fakeGh 2>&1 | ForEach-Object { "$_" }) -join "`n"
    Assert-That '-MaxRemovals 0 proposes nothing' (-not ($capped -match 'WOULD REMOVE|remove_worktree.ps1 refused'))
    Set-AllIdle
    $one = @(& powershell.exe @common -MaxRemovals 1 -GhCommand $fakeGh 2>&1 | ForEach-Object { "$_" })
    $tries = @($one | Where-Object { $_ -match 'WOULD REMOVE|remove_worktree.ps1 refused|FAILED' }).Count
    Assert-That "-MaxRemovals 1 makes one attempt, refusals included (got $tries)" ($tries -eq 1)
}
catch { Write-Host "[FAIL] end-to-end test threw: $($_.Exception.Message)"; $script:Failures++ }
finally {
    # Remove the junction on its own first (never recursively through it), then the temp tree.
    try { if ($junction -and (Test-Path -LiteralPath $junction)) { [System.IO.Directory]::Delete($junction, $false) } } catch { }
    try { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}

if ($script:Failures -gt 0) { Write-Host "$script:Failures check(s) failed"; exit 1 }
Write-Host 'all checks passed'
exit 0
