<#
.SYNOPSIS
    Runs the weekly shadow forecast at the end of the daily run (NBA_analytics#699).

.DESCRIPTION
    Starts tools\weekly_shadow_forecast.R with a time limit and stops it, with
    everything it started, when the limit is reached. The step is a comparison
    record only, so it must never fail or hold up the daily run: every problem is
    a [WARN] line and the exit code is always 0.

    Tests: tools\test_weekly_shadow_step.ps1
#>
[CmdletBinding()]
param(
    [string] $Rscript = 'Rscript',
    [string] $ProjectDir = (Split-Path -Parent $PSScriptRoot),
    [int] $TimeoutSec = 180
)
$ErrorActionPreference = 'Stop'
$outFile = $null
$errFile = $null
try {
    $script = Join-Path $ProjectDir 'tools\weekly_shadow_forecast.R'
    $outFile = [System.IO.Path]::GetTempFileName()
    $errFile = [System.IO.Path]::GetTempFileName()
    $p = Start-Process -FilePath $Rscript -ArgumentList "`"$script`"" -PassThru -NoNewWindow `
        -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    # Without the handle Windows PowerShell loses the exit code.
    $null = $p.Handle
    $done = $p.WaitForExit($TimeoutSec * 1000)
    if (-not $done) {
        # Rscript.exe starts a second process, so stop the whole tree.
        & "$env:SystemRoot\System32\taskkill.exe" /PID $p.Id /T /F | Out-Null
        $null = $p.WaitForExit(5000)
    }
    Get-Content -LiteralPath $outFile, $errFile -ErrorAction SilentlyContinue
    if (-not $done) {
        Write-Output "[WARN] weekly shadow: stopped at its limit of $TimeoutSec s. The daily run is not affected."
    }
    elseif ($p.ExitCode -ne 0) {
        Write-Output "[WARN] weekly shadow: ended with exit code $($p.ExitCode). The daily run is not affected."
    }
}
catch {
    Write-Output "[WARN] weekly shadow: $($_.Exception.Message) The daily run is not affected."
}
finally {
    foreach ($f in @($outFile, $errFile)) {
        if ($f) { Remove-Item -LiteralPath $f -Force -Confirm:$false -ErrorAction SilentlyContinue }
    }
}
exit 0
