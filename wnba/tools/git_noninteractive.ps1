<#
.SYNOPSIS
    Makes every git call in this process, and in every child it starts,
    non-interactive (front-office#330). Dot-source it at the top of every
    scheduled PowerShell entry point, before anything runs git:

        . (Join-Path $PSScriptRoot 'git_noninteractive.ps1')

.DESCRIPTION
    Shared helper. The same file is in the aggregator and in all four sport
    repos (tools/git_noninteractive.ps1), next to its batch twin
    tools/git_noninteractive.cmd for .bat entry points.
    tools/test_git_noninteractive.ps1 fails CI if a scheduled entry point
    skips it.

    WHY: Git for Windows asks "Deletion of directory '...' failed. Should I
    try again? (y/n)" when it cannot delete a folder (another process has it
    open, or a stale .git/worktrees record). Task Scheduler gives the run a
    console, so git waits for an answer that never comes. On 2026-12-08 the
    17:00 refresh slot stopped on it; on 2026-12-10 the game-flow archive sat
    on it for about 16 minutes.

    GIT_ASK_YESNO: Git for Windows runs this program instead of asking, and
    treats a non-zero exit as "no". false.exe always answers no, so git
    leaves the folder behind and carries on.
    GIT_TERMINAL_PROMPT=0: a missing credential fails instead of prompting.

    Dot-sourcing defines Get-GitFalsePath and Set-NonInteractiveGit and calls
    Set-NonInteractiveGit once. Calling it again is harmless.
#>

function Get-GitFalsePath {
    <#
        Full path of Git for Windows' false.exe, for GIT_ASK_YESNO.
        Task Scheduler starts PowerShell without Git's usr\bin on PATH, so a
        bare 'false' is not guaranteed to resolve there. git.exe lives in
        Git\cmd, Git\bin or Git\mingw64\bin; walk up from it to find
        usr\bin\false.exe. Falls back to bare 'false' (Linux CI, or a Git
        install without usr\bin); git treats a hook it cannot run as "no" too.
    #>
    $gitCmd = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($gitCmd) {
        $dir = Split-Path -Parent $gitCmd.Source
        for ($i = 0; $i -lt 3 -and $dir; $i++) {
            $candidate = Join-Path $dir 'usr\bin\false.exe'
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
            $dir = Split-Path -Parent $dir
        }
    }
    $default = 'C:\Program Files\Git\usr\bin\false.exe'
    if (Test-Path -LiteralPath $default -PathType Leaf) { return $default }
    return 'false'
}

function Set-NonInteractiveGit {
    $env:GIT_ASK_YESNO = Get-GitFalsePath
    $env:GIT_TERMINAL_PROMPT = '0'
}

Set-NonInteractiveGit
