rem ---------------------------------------------------------------------------
rem git_noninteractive.cmd -- batch twin of tools\git_noninteractive.ps1
rem (front-office#330). Makes every git call in the calling .bat, and in every
rem child it starts (Rscript, powershell, node), non-interactive. Call it from
rem every scheduled .bat entry point, before anything runs git:
rem
rem     call "%~dp0tools\git_noninteractive.cmd"
rem
rem No setlocal here on purpose: the variables must land in the caller.
rem Shared helper: the same file is in the aggregator and all four sport repos.
rem tools\test_git_noninteractive.ps1 fails CI if an entry point skips it.
rem
rem WHY: Git for Windows asks "Deletion of directory '...' failed. Should I try
rem again? (y/n)" when it cannot delete a folder (another process has it open,
rem or a stale .git\worktrees record). A scheduled run has a console, so git
rem waits forever. GIT_ASK_YESNO names a program git runs instead of asking; a
rem non-zero exit means "no", and Git's usr\bin\false.exe always exits 1.
rem GIT_TERMINAL_PROMPT=0 makes a missing credential fail instead of prompting.
rem
rem false.exe lookup matches Get-GitFalsePath in the .ps1: walk up three levels
rem from git.exe (Git\cmd, Git\bin, Git\mingw64\bin), then the default install
rem path, then bare "false". No labels, so it works with LF or CRLF endings.
rem ---------------------------------------------------------------------------
set "GIT_TERMINAL_PROMPT=0"
set "GIT_ASK_YESNO="
for /f "delims=" %%G in ('where git.exe 2^>nul') do (
    for %%D in ("%%~dpG." "%%~dpG.." "%%~dpG..\..") do (
        if not defined GIT_ASK_YESNO if exist "%%~fD\usr\bin\false.exe" set "GIT_ASK_YESNO=%%~fD\usr\bin\false.exe"
    )
)
if not defined GIT_ASK_YESNO if exist "%ProgramFiles%\Git\usr\bin\false.exe" set "GIT_ASK_YESNO=%ProgramFiles%\Git\usr\bin\false.exe"
if not defined GIT_ASK_YESNO set "GIT_ASK_YESNO=false"
exit /b 0
