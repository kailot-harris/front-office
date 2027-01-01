<#
.SYNOPSIS
    Tests that the weekly shadow step cannot fail or hold up the daily run (NBA_analytics#699).

.DESCRIPTION
    Runs tools/weekly_shadow_step.ps1 with stand-ins for Rscript that hang, fail
    or are missing, and runs the real end of schedule_daily.bat with a step that
    fails. Everything lives in a temp folder. No R, no network, nothing real is
    read or written.

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_weekly_shadow_step.ps1
#>
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:failures = 0
$script:passes = 0
function Assert-That {
    param([string] $Label, [bool] $Condition)
    if ($Condition) { Write-Host "[PASS] $Label"; $script:passes++ }
    else { Write-Host "[FAIL] $Label"; $script:failures++ }
}

$repo = Split-Path -Parent $PSScriptRoot
$wrapper = Join-Path $PSScriptRoot 'weekly_shadow_step.ps1'
$root = Join-Path ([System.IO.Path]::GetTempPath()) ('weekly shadow ' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null

function New-Stub([string]$Name, [string[]]$Lines) {
    $p = Join-Path $root $Name
    Set-Content -LiteralPath $p -Value (@('@echo off') + $Lines) -Encoding ASCII
    return $p
}
function Invoke-Step([string]$Rscript, [int]$Limit = 30) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $wrapper -Rscript $Rscript -ProjectDir $root -TimeoutSec $Limit
    return [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n"); Seconds = $sw.Elapsed.TotalSeconds }
}

try {
    $good = New-Stub 'good.cmd' @('echo saved 3 [%~nx1]', 'exit /b 0')
    $r = Invoke-Step $good
    Assert-That 'a good run: exit 0, its output is passed on, no warning' ($r.Code -eq 0 -and $r.Out -match 'saved 3' -and $r.Out -notmatch 'WARN')
    Assert-That 'it is given the weekly shadow script' ($r.Out -match '\[weekly_shadow_forecast\.R\]')

    $bad = New-Stub 'bad.cmd' @('echo half way', 'echo broken 1>&2', 'exit /b 5')
    $r = Invoke-Step $bad
    Assert-That 'a failing run: still exit 0, with a warning that has its exit code' ($r.Code -eq 0 -and $r.Out -match '\[WARN\].*exit code 5')
    Assert-That 'its output and its error text are in the log' ($r.Out -match 'half way' -and $r.Out -match 'broken')

    # The address marks this test's own ping, so nothing else is matched.
    $mark = '127.77.' + (Get-Random -Minimum 1 -Maximum 254) + '.' + (Get-Random -Minimum 1 -Maximum 254)
    $hang = New-Stub 'hang.cmd' @('echo started', "ping -n 60 $mark >nul", 'exit /b 0')
    $r = Invoke-Step $hang 3
    Assert-That ('a hung run is stopped at its limit ({0:n0} s for a limit of 3)' -f $r.Seconds) ($r.Seconds -lt 25)
    Assert-That 'and still exits 0, with a warning that names the limit' ($r.Code -eq 0 -and $r.Out -match '\[WARN\].*3 s')
    $left = @(Get-CimInstance Win32_Process -Filter "Name = 'PING.EXE'" | Where-Object { $_.CommandLine -like "*$mark*" })
    Assert-That 'the programs it started are stopped too' ($left.Count -eq 0)
    foreach ($p in $left) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }

    $r = Invoke-Step (Join-Path $root 'no such Rscript.exe')
    Assert-That 'a missing Rscript: exit 0 and a warning' ($r.Code -eq 0 -and $r.Out -match '\[WARN\]')

    $params = (Get-Command $wrapper).ScriptBlock.Ast.ParamBlock.Parameters
    $limit = $params | Where-Object { $_.Name.VariablePath.UserPath -eq 'TimeoutSec' }
    Assert-That 'the limit in the daily run is at most three minutes' ([int]$limit.DefaultValue.Extent.Text -le 180)

    # The real end of schedule_daily.bat, from the step to the last line.
    $bat = @(Get-Content -LiteralPath (Join-Path $repo 'schedule_daily.bat'))
    $from = @(0..($bat.Count - 1) | Where-Object { $bat[$_] -match '^if .*weekly_shadow_step\.ps1' })
    Assert-That 'schedule_daily.bat calls the step once' ($from.Count -eq 1)
    if ($from.Count -eq 1) {
        New-Item -ItemType Directory -Path (Join-Path $root 'tools') | Out-Null
        $stepCopy = Join-Path $root 'tools\weekly_shadow_step.ps1'
        $log = Join-Path $root 'run.log'
        function Invoke-Tail([string]$Live, [string]$Rscript) {
            if (Test-Path -LiteralPath $log) { Remove-Item -LiteralPath $log -Confirm:$false }
            $lines = @('@echo off', 'setlocal enabledelayedexpansion', "set PROJECT_DIR=$root", "set LOG_FILE=$log",
                       "set HISTORY_LIVE=$Live", 'set PIPELINE_EXIT=3', "set RSCRIPT=$Rscript") + $bat[$from[0]..($bat.Count - 1)]
            $tail = Join-Path $root 'tail.bat'
            Set-Content -LiteralPath $tail -Value $lines -Encoding ASCII
            & cmd /c "`"$tail`"" | Out-Null
            $text = if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Raw } else { '' }
            return [pscustomobject]@{ Code = $LASTEXITCODE; Log = "$text" }
        }
        Set-Content -LiteralPath $stepCopy -Value "'step ran'; exit 7" -Encoding ASCII
        $t = Invoke-Tail '1' 'Rscript'
        Assert-That 'even a step that exits 7 leaves the run with the pipeline''s own exit code' ($t.Code -eq 3 -and $t.Log -match 'step ran')
        $t = Invoke-Tail '0' 'Rscript'
        Assert-That 'a dry run does not call the step' ($t.Code -eq 3 -and $t.Log -notmatch 'step ran')
        Copy-Item -LiteralPath $wrapper -Destination $stepCopy -Force
        $t = Invoke-Tail '1' "`"$good`""
        Assert-That 'a quoted Rscript path with spaces reaches the step' ($t.Code -eq 3 -and $t.Log -match 'saved 3')
    }
}
finally {
    if ($root -like '*weekly shadow *') { Remove-Item -LiteralPath $root -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue }
}
Write-Host ''
Write-Host "$($script:passes) passed, $($script:failures) failed"
if ($script:failures -gt 0) { exit 1 }
exit 0
