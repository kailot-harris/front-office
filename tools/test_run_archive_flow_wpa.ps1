<#
.SYNOPSIS
    Tests that run_archive_flow.ps1 commits a sport's season WPA files with
    its new flow archives (NBA_analytics main red, 2026-12-10).

.DESCRIPTION
    The workstation archive pass committed only web/public/data/flow, while
    NBA's archive-flow.yml (the hosted fallback) also rebuilds and commits
    player_wpa.json, wpa_methodology.json and wpa_games/. NBA's WPA contract
    needs one wpa_games file per final flow file, so main failed it from the
    first evening archive until the next morning's pipeline run.

    Dot-sources tools/run_archive_flow.ps1 (its main block does not run when
    dot-sourced) and checks:

      - drift: every sport whose <sport>/.github/workflows/archive-flow.yml
        runs build_wpa_dataset.R has Wpa enabled here, and every WPA path
        that workflow commits is in $WPA_PATHS;
      - Invoke-WpaRebuild: skipped when disabled or when the builder is
        missing; on exit 0 returns the WPA paths that exist; on a non-zero
        exit or a throw returns no paths;
      - Invoke-SportArchive stages the WPA paths with the flow path.

    Runs with Windows PowerShell 5.1 or PowerShell 7 (CI: pwsh on ubuntu).

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_run_archive_flow_wpa.ps1
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:failures = 0
function Assert-That {
    param([string] $Label, [bool] $Condition)
    if ($Condition) { Write-Host "[PASS] $Label" }
    else { Write-Host "[FAIL] $Label"; $script:failures++ }
}

$scriptPath = Join-Path $PSScriptRoot 'run_archive_flow.ps1'
. $scriptPath
$repoRoot = Split-Path -Parent $PSScriptRoot
# Read through Get-Variable so an older runner without these fails the asserts
# below instead of stopping the test.
$stagedWpa = if (Get-Variable WPA_PATHS -ErrorAction SilentlyContinue) { @($WPA_PATHS) } else { @() }

# --- drift against each sport's hosted archive workflow -------------------
foreach ($sport in $SPORT_ARCHIVE.Keys) {
    $yml = Join-Path $repoRoot "$sport/.github/workflows/archive-flow.yml"
    if (-not (Test-Path $yml)) { Write-Host "[SKIP] $sport has no archive-flow.yml in this repo"; continue }
    $text = Get-Content -Raw -Encoding utf8 $yml
    $runsBuilder = $text -match [regex]::Escape("Rscript build_wpa_dataset.R")
    $ymlPaths = @([regex]::Matches($text, 'web/public/data/(?:player_wpa\.json|wpa_methodology\.json|wpa_games)\b') |
        ForEach-Object { $_.Value } | Sort-Object -Unique)
    if ($runsBuilder -or $ymlPaths.Count -gt 0) {
        Assert-That "${sport}: archive-flow.yml rebuilds WPA, so the workstation pass does too (Wpa enabled)" ($SPORT_ARCHIVE[$sport].Contains('Wpa') -and [bool] $SPORT_ARCHIVE[$sport]['Wpa'])
        foreach ($p in $ymlPaths) {
            Assert-That "${sport}: '$p' committed by archive-flow.yml is staged by the workstation pass" ($stagedWpa -contains $p)
        }
    }
    else {
        Write-Host "[INFO] ${sport}: archive-flow.yml does not rebuild WPA "
    }
}

# --- Invoke-WpaRebuild -------------------------------------------------------
$root = Join-Path ([System.IO.Path]::GetTempPath()) ("fo-wpa-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
try {
    $wt = Join-Path $root 'wt'
    New-Item -ItemType Directory -Path (Join-Path $wt 'web/public/data/flow') -Force | Out-Null

    $calls = 0
    $writer = {
        param($Dir, $Builder)
        $script:calls++
        $d = Join-Path $Dir 'web/public/data'
        New-Item -ItemType Directory -Path (Join-Path $d 'wpa_games') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $d 'wpa_games/1.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $d 'player_wpa.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $d 'wpa_methodology.json') -Value '{}'
        return 0
    }

    $r = Invoke-WpaRebuild -Wt $wt -Enabled $true -Runner $writer
    Assert-That 'no builder in the worktree: not run' (-not $r.Ran -and $script:calls -eq 0 -and @($r.Paths).Count -eq 0)

    Set-Content -LiteralPath (Join-Path $wt $WPA_BUILDER) -Value '# fake'

    $r = Invoke-WpaRebuild -Wt $wt -Enabled $false -Runner $writer
    Assert-That 'disabled for the sport: not run' (-not $r.Ran -and $script:calls -eq 0)

    $r = Invoke-WpaRebuild -Wt $wt -Enabled $true -Runner $writer
    Assert-That 'builder exits 0: Ran and Ok' ($r.Ran -and $r.Ok -and $script:calls -eq 1)
    Assert-That 'builder exits 0: all three WPA paths returned for staging' (
        @($r.Paths).Count -eq 3 -and -not (Compare-Object @($r.Paths) $WPA_PATHS))

    $r = Invoke-WpaRebuild -Wt $wt -Enabled $true -Runner { param($Dir, $Builder) return 1 }
    Assert-That 'builder exits 1: Ran, not Ok, nothing staged' ($r.Ran -and -not $r.Ok -and @($r.Paths).Count -eq 0)

    $r = Invoke-WpaRebuild -Wt $wt -Enabled $true -Runner { param($Dir, $Builder) throw 'boom' }
    Assert-That 'builder throws: Ran, not Ok, nothing staged' ($r.Ran -and -not $r.Ok -and @($r.Paths).Count -eq 0)

    Remove-Item -LiteralPath (Join-Path $wt 'web/public/data/wpa_methodology.json')
    $r = Invoke-WpaRebuild -Wt $wt -Enabled $true -Runner { param($Dir, $Builder) return 0 }
    Assert-That 'only existing WPA paths are returned (git add fails on a missing path)' (
        @($r.Paths).Count -eq 2 -and -not (@($r.Paths) -contains 'web/public/data/wpa_methodology.json'))
}
finally {
    if (Test-Path $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}

# --- Invoke-SportArchive stages the WPA paths with the flow path ---------------
$body = (Get-Command Invoke-SportArchive).ScriptBlock.ToString()
$rebuildAt = $body.IndexOf('Invoke-WpaRebuild')
$addAt = $body.IndexOf('git -C $wt add -- $FLOW_PATH @($wpa.Paths)')
$commitAt = $body.IndexOf('git -C $wt commit')
Assert-That 'Invoke-SportArchive rebuilds WPA, then stages flow + WPA paths, then commits' (
    $rebuildAt -gt 0 -and $addAt -gt $rebuildAt -and $commitAt -gt $addAt)

if ($script:failures -gt 0) { Write-Host "$($script:failures) failure(s)"; exit 1 }
Write-Host 'all passed'
