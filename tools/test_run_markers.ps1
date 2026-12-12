<#
    Tests for the run markers shared by run_refresh_slot.ps1 and
    run_archive_flow.ps1 (front-office#418): Get-LiveRunMarker in both
    scripts, and an archive pass skipping itself while a live slot marker
    exists. Run: powershell -NoProfile -File tools/test_run_markers.ps1
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$failures = 0
function Check([string] $Name, [bool] $Ok) {
    if ($Ok) { Write-Output "ok   $Name" } else { Write-Output "FAIL $Name"; $script:failures++ }
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("fo-markers-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$env:FRONT_OFFICE_ROOT = $tmp
try {
    foreach ($script in 'run_archive_flow.ps1', 'run_refresh_slot.ps1') {
        . (Join-Path $PSScriptRoot $script)
        $m = Join-Path $tmp 'marker'
        Remove-Item $m -ErrorAction SilentlyContinue
        Check "$script missing marker reads as not running" ($null -eq (Get-LiveRunMarker -Path $m))
        Set-Content $m "$PID 2026-12-11T07:00:00Z" -Encoding ascii
        Check "$script live powershell pid is running" ((Get-LiveRunMarker -Path $m) -eq $PID)
        Set-Content $m "999999 2026-12-11T07:00:00Z" -Encoding ascii
        Check "$script dead pid reads as not running" ($null -eq (Get-LiveRunMarker -Path $m))
        Set-Content $m "garbage" -Encoding ascii
        Check "$script unreadable marker reads as not running" ($null -eq (Get-LiveRunMarker -Path $m))
        Check "$script marker paths are under the workspace" (($SLOT_MARKER -eq (Join-Path $tmp '.slot-running')) -and ($ARCHIVE_MARKER -eq (Join-Path $tmp '.archive-running')))
    }

    # An archive pass with a live slot marker skips without failing and
    # without writing its own marker. The slot marker names this test's
    # powershell process, which is alive for the duration.
    Set-Content (Join-Path $tmp '.slot-running') "$PID 2026-12-11T07:00:00Z slot-C" -Encoding ascii
    $shell = (Get-Process -Id $PID).Path   # powershell.exe locally, pwsh in CI
    $out = & $shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'run_archive_flow.ps1') -DryRun 2>&1 | Out-String
    Check 'archive pass exits 0 while a slot runs' ($LASTEXITCODE -eq 0)
    Check 'archive pass logs the skip' ($out -match 'refresh slot running \(pid \d+\); skipping this pass')
    Check 'archive pass wrote no marker of its own' (-not (Test-Path (Join-Path $tmp '.archive-running')))
}
finally {
    Remove-Item Env:FRONT_OFFICE_ROOT -ErrorAction SilentlyContinue
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
if ($failures -gt 0) { Write-Output "$failures failure(s)"; exit 1 }
Write-Output 'all run-marker tests passed'
