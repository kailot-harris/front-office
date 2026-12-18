<#
.SYNOPSIS
    Tests tools/backup_accumulated_cache.ps1's source checks (MLB-Analytics#292).

.DESCRIPTION
    Replays the failure behind NBA_analytics#514 against this repo's backup: a
    good logs.duckdb, logs_pending_*.tsv and data/history/ratings_history.csv
    sit in today's backup folder, then the source becomes
      (1) 0 bytes, (2) a file that is not DuckDB, (3) a valid DuckDB file with
      fewer `logs` rows, (4) a file with a logs.duckdb.wal next to it, and
      (5) a file held open by another process.
    Each run must keep the backup copy byte-identical, print a [WARN] line
    naming the file and exit 0. The same for ratings_history.csv (fewer rows
    in the same date range, cut down to the newest day, a wrong header, a
    cut-off last row, 0 bytes) and for a .tsv (wrong field count, fewer
    lines, a cut-off last line, 0 bytes).
    Also: a normal run still copies the same files; a prune day (days older
    than the newest date minus 400 dropped) is copied; a failed swap keeps
    today's copy; a broken spill file with no readable copy anywhere is copied
    with a [WARN]; the first run of a day compares with the newest earlier
    day's copy; an unreadable earlier copy does not block a good source;
    without Rscript the DuckDB file is copied into today's folder with a
    [WARN] and an earlier copy is untouched; a 100000-row count is read as a
    number; no .partial file is ever left behind.

    Real DuckDB files are written with Rscript (DBI + duckdb), so R and those
    packages must be installed. Everything lives in a temp folder outside any
    git checkout; nothing real is read or written.

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_backup_accumulated_cache.ps1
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

$backupScript = Join-Path $PSScriptRoot 'backup_accumulated_cache.ps1'
$hostExe = (Get-Process -Id $PID).Path

function Get-Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
function Set-Bytes([string]$Path, [byte[]]$Bytes) { [System.IO.File]::WriteAllBytes($Path, $Bytes) }
function Set-Text([string]$Path, [string]$Text) { [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false))) }
function New-Filler([int]$Total, [byte[]]$Head) {
    $b = New-Object byte[] $Total
    for ($i = 0; $i -lt $Total; $i++) { $b[$i] = [byte](65 + ($i % 26)) }
    for ($i = 0; $i -lt $Head.Length -and $i -lt $Total; $i++) { $b[$i] = $Head[$i] }
    return ,$b
}

function Invoke-Backup([string]$Project, [string]$Root, [string]$Rscript) {
    if ($Rscript) {
        $out = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $backupScript -ProjectDir $Project -BackupRoot $Root -RscriptPath $Rscript
    } else {
        $out = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $backupScript -ProjectDir $Project -BackupRoot $Root
    }
    return [pscustomobject]@{ Lines = @($out | ForEach-Object { "$_" }); Code = $LASTEXITCODE }
}
function Test-Warned($Run, [string]$Name, [string]$Pattern) {
    return [bool](@($Run.Lines | Where-Object { $_ -like '`[WARN`]*' -and $_ -like "*$Name*" -and $_ -match $Pattern }).Count -gt 0)
}
function Get-CopiedCount($Run, [string]$Kind) {
    $line = @($Run.Lines | Where-Object { $_ -match "^\[BACKUP\] (\d+) $Kind" })
    if ($line.Count -eq 0) { return -1 }
    return [int]([regex]::Match($line[0], '^\[BACKUP\] (\d+)').Groups[1].Value)
}
function Get-Partials([string]$Root) {
    if (-not (Test-Path -LiteralPath $Root)) { return @() }
    return @(Get-ChildItem -LiteralPath $Root -Recurse -Force -File -Filter '*.partial')
}

# Real DuckDB log stores, written by R with the logging_utils.R table layout.
$rscriptExe = (Get-Command Rscript -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1)
if ($rscriptExe) { $rscriptExe = $rscriptExe.Source }
else {
    $rscriptExe = @(Get-ChildItem -Path 'C:\Program Files\R\R-*\bin\Rscript.exe', 'C:\Program Files\R\R-*\bin\x64\Rscript.exe' -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | ForEach-Object { $_.FullName }) | Select-Object -First 1
}
if (-not $rscriptExe) { Write-Host '[FAIL] Rscript not found; these tests write real DuckDB files with R'; exit 1 }

$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ('mlb-backup-test-' + [guid]::NewGuid().ToString('N'))
$makeDuckR = Join-Path $scratch 'make_duck.R'
function New-Duck([string]$Path, [int]$Rows) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
    foreach ($p in @($Path, "$Path.wal")) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force } }
    & $rscriptExe --vanilla $makeDuckR $Path $Rows
    if ($LASTEXITCODE -ne 0) { throw "could not write a test DuckDB file at $Path" }
}

# ratings_history.csv rows: two teams per day from $First for $Days days.
function New-HistoryText([string]$First, [int]$Days, [string[]]$Skip = @()) {
    $lines = @('date,team,metric,value')
    $d0 = [datetime]::ParseExact($First, 'yyyy-MM-dd', $null)
    $k = 0
    for ($i = 0; $i -lt $Days; $i++) {
        $d = $d0.AddDays($i).ToString('yyyy-MM-dd')
        foreach ($t in @('NYY', 'BOS')) {
            $k++
            if ($Skip -contains "$d,$t") { continue }
            $lines += ('{0},{1},elo_rating,{2}' -f $d, $t, (1500 + $k / 10).ToString([System.Globalization.CultureInfo]::InvariantCulture))
        }
    }
    return (($lines -join "`r`n") + "`r`n")
}
# logs_pending_*.tsv lines: timestamp, level, script, message, extra_json.
function New-TsvText([int]$Lines) {
    $out = @()
    for ($i = 1; $i -le $Lines; $i++) { $out += ("2026-12-1{0} 10:00:00`tINFO`tR`tmessage {0}`t" -f ($i % 10)) }
    return (($out -join "`r`n") + "`r`n")
}

try {
    New-Item -ItemType Directory -Force -Path $scratch | Out-Null
    Set-Content -LiteralPath $makeDuckR -Encoding ASCII -Value @(
        'a <- commandArgs(TRUE)',
        'con <- DBI::dbConnect(duckdb::duckdb(), a[1])',
        "invisible(DBI::dbExecute(con, 'CREATE TABLE IF NOT EXISTS logs (timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP, level VARCHAR, script VARCHAR, message TEXT, extra_json TEXT)'))",
        'n <- as.integer(a[2])',
        'if (n > 0) invisible(DBI::dbExecute(con, sprintf("INSERT INTO logs (level, script, message, extra_json) SELECT ''INFO'', ''t'', ''m'' || i, '''' FROM range(%d) t(i)", n)))',
        'DBI::dbDisconnect(con, shutdown = TRUE)'
    )
    $today = Get-Date -Format 'yyyy-MM-dd'

    # ------------------------------------------------------------------
    # A normal run copies the same files as before the change.
    # ------------------------------------------------------------------
    $proj = Join-Path $scratch 'proj'
    $root = Join-Path $scratch 'bk'
    $duck = Join-Path $proj 'logs\logs.duckdb'
    $tsv  = Join-Path $proj 'logs\logs_pending_1234.tsv'
    $hist = Join-Path $proj 'data\history\ratings_history.csv'
    New-Item -ItemType Directory -Force -Path (Join-Path $proj 'data\history') | Out-Null
    New-Duck $duck 10
    Set-Text $tsv (New-TsvText 3)
    Set-Text $hist (New-HistoryText '2026-01-01' 10)
    $day   = Join-Path (Join-Path $root 'mlb') $today
    $bDuck = Join-Path $day 'logs\logs.duckdb'
    $bTsv  = Join-Path $day 'logs\logs_pending_1234.tsv'
    $bHist = Join-Path $day 'history\ratings_history.csv'

    $r = Invoke-Backup $proj $root
    Assert-That 'normal: exit code 0' ($r.Code -eq 0)
    Assert-That 'normal: no [WARN]' (@($r.Lines | Where-Object { $_ -like '`[WARN`]*' }).Count -eq 0)
    Assert-That 'normal: logs.duckdb copied byte-identical' ((Test-Path -LiteralPath $bDuck) -and (Get-Hash $bDuck) -eq (Get-Hash $duck))
    Assert-That 'normal: the .tsv copied byte-identical' ((Test-Path -LiteralPath $bTsv) -and (Get-Hash $bTsv) -eq (Get-Hash $tsv))
    Assert-That 'normal: ratings_history.csv copied byte-identical' ((Test-Path -LiteralPath $bHist) -and (Get-Hash $bHist) -eq (Get-Hash $hist))
    Assert-That 'normal: 2 append-only files counted' ((Get-CopiedCount $r 'append-only') -eq 2)
    Assert-That 'normal: 1 data/history file counted' ((Get-CopiedCount $r 'data/history') -eq 1)
    Assert-That 'normal: no .partial file left' (@(Get-Partials $root).Count -eq 0)
    $goodDuck = Get-Hash $bDuck

    # ------------------------------------------------------------------
    # logs.duckdb: the five failure cases from the issue, each against the
    # good 10-row copy now in today's folder.
    # ------------------------------------------------------------------
    Set-Bytes $duck ([byte[]]@())
    $r = Invoke-Backup $proj $root
    Assert-That '(1) 0-byte logs.duckdb: exit code 0' ($r.Code -eq 0)
    Assert-That '(1) 0-byte logs.duckdb: backup copy unchanged' ((Get-Hash $bDuck) -eq $goodDuck)
    Assert-That '(1) 0-byte logs.duckdb: [WARN] names it and says empty' (Test-Warned $r 'logs.duckdb' 'empty')

    Set-Bytes $duck (New-Filler 900000 ([byte[]](0x58, 0x0A)))
    $r = Invoke-Backup $proj $root
    Assert-That '(2) not a DuckDB file (and larger): exit code 0' ($r.Code -eq 0)
    Assert-That '(2) not a DuckDB file: backup copy unchanged' ((Get-Hash $bDuck) -eq $goodDuck)
    Assert-That '(2) not a DuckDB file: [WARN] names the DuckDB header' (Test-Warned $r 'logs.duckdb' 'DuckDB file header')

    New-Duck $duck 5
    $r = Invoke-Backup $proj $root
    Assert-That '(3) fewer logs rows: exit code 0' ($r.Code -eq 0)
    Assert-That '(3) fewer logs rows: backup copy unchanged' ((Get-Hash $bDuck) -eq $goodDuck)
    Assert-That '(3) fewer logs rows: [WARN] says fewer rows (5 < 10)' (Test-Warned $r 'logs.duckdb' 'fewer rows.*5 < 10')

    New-Duck $duck 12
    Set-Text "$duck.wal" 'pending'
    $r = Invoke-Backup $proj $root
    Assert-That '(4) logs.duckdb.wal present: exit code 0' ($r.Code -eq 0)
    Assert-That '(4) logs.duckdb.wal present: backup copy unchanged' ((Get-Hash $bDuck) -eq $goodDuck)
    Assert-That '(4) logs.duckdb.wal present: [WARN] names the .wal' (Test-Warned $r 'logs.duckdb' '\.wal exists')
    Remove-Item -LiteralPath "$duck.wal" -Force

    $holder = [System.IO.File]::Open($duck, 'Open', 'ReadWrite', 'ReadWrite')
    try { $r = Invoke-Backup $proj $root } finally { $holder.Dispose() }
    Assert-That '(5) held open by another process: exit code 0' ($r.Code -eq 0)
    Assert-That '(5) held open by another process: backup copy unchanged' ((Get-Hash $bDuck) -eq $goodDuck)
    Assert-That '(5) held open by another process: [WARN] says so' (Test-Warned $r 'logs.duckdb' 'another process has it open')

    # DUCK header but not a readable database.
    Set-Bytes $duck (New-Filler 900000 ([byte[]](0, 0, 0, 0, 0, 0, 0, 0, 0x44, 0x55, 0x43, 0x4B)))
    $r = Invoke-Backup $proj $root
    Assert-That '(6) DUCK header but unreadable: backup copy unchanged' ((Get-Hash $bDuck) -eq $goodDuck)
    Assert-That '(6) DUCK header but unreadable: [WARN] says DuckDB cannot read it' (Test-Warned $r 'logs.duckdb' 'DuckDB cannot read')
    Assert-That '(1-6) no .partial file left' (@(Get-Partials $root).Count -eq 0)

    # More rows, released, no WAL: replaces today's copy.
    New-Duck $duck 12
    $r = Invoke-Backup $proj $root
    Assert-That '(7) more logs rows: today''s copy refreshed' ((Get-Hash $bDuck) -eq (Get-Hash $duck))
    Assert-That '(7) more logs rows: no [WARN] for it' (-not (Test-Warned $r 'logs.duckdb' '.'))
    Assert-That '(7) more logs rows: 2 append-only files counted' ((Get-CopiedCount $r 'append-only') -eq 2)

    # ------------------------------------------------------------------
    # logs_pending_*.tsv
    # ------------------------------------------------------------------
    $goodTsv = Get-Hash $bTsv
    Set-Text $tsv ("a`tb`tc`r`n" + (New-TsvText 5))
    $r = Invoke-Backup $proj $root
    Assert-That 'tsv: wrong field count keeps the copy' ((Get-Hash $bTsv) -eq $goodTsv)
    Assert-That 'tsv: wrong field count [WARN]' (Test-Warned $r 'logs_pending_1234.tsv' 'tab-separated fields')
    Set-Text $tsv (New-TsvText 2)
    $r = Invoke-Backup $proj $root
    Assert-That 'tsv: fewer lines keeps the copy' ((Get-Hash $bTsv) -eq $goodTsv)
    Assert-That 'tsv: fewer lines [WARN]' (Test-Warned $r 'logs_pending_1234.tsv' 'fewer rows')
    $t = New-TsvText 5
    Set-Text $tsv ($t.Substring(0, $t.Length - 6))
    $r = Invoke-Backup $proj $root
    Assert-That 'tsv: cut-off last line keeps the copy' ((Get-Hash $bTsv) -eq $goodTsv)
    Assert-That 'tsv: cut-off last line [WARN]' (Test-Warned $r 'logs_pending_1234.tsv' 'newline')
    Set-Bytes $tsv ([byte[]]@())
    $r = Invoke-Backup $proj $root
    Assert-That 'tsv: 0 bytes keeps the copy' ((Get-Hash $bTsv) -eq $goodTsv)
    Assert-That 'tsv: 0 bytes [WARN]' (Test-Warned $r 'logs_pending_1234.tsv' 'empty')
    Set-Text $tsv (New-TsvText 5)
    $r = Invoke-Backup $proj $root
    Assert-That 'tsv: more lines replaces the copy' ((Get-Hash $bTsv) -eq (Get-Hash $tsv))

    # A failed swap (today's copy held without delete sharing, so
    # File.Replace cannot replace it) keeps today's copy as it was.
    $goodTsv = Get-Hash $bTsv
    Set-Text $tsv (New-TsvText 6)
    $holder = [System.IO.File]::Open($bTsv, 'Open', 'Read', 'Read')
    try { $r = Invoke-Backup $proj $root } finally { $holder.Dispose() }
    Assert-That 'failed swap: exit code 0' ($r.Code -eq 0)
    Assert-That 'failed swap: today''s copy is still there and unchanged' ((Test-Path -LiteralPath $bTsv) -and (Get-Hash $bTsv) -eq $goodTsv)
    Assert-That 'failed swap: [WARN] names the file' (Test-Warned $r 'logs_pending_1234.tsv' 'kept the existing copy')
    Assert-That 'failed swap: no .partial file left' (@(Get-Partials $root).Count -eq 0)
    $r = Invoke-Backup $proj $root
    Assert-That 'failed swap: the next run replaces the copy' ((Get-Hash $bTsv) -eq (Get-Hash $tsv))

    # A broken spill file with no readable copy anywhere is copied anyway
    # (spill files are never written again; a partial copy beats none).
    $tsv2 = Join-Path $proj 'logs\logs_pending_5678.tsv'
    $bTsv2 = Join-Path $day 'logs\logs_pending_5678.tsv'
    $t = New-TsvText 4
    Set-Text $tsv2 ($t.Substring(0, $t.Length - 6))
    $r = Invoke-Backup $proj $root
    Assert-That 'tsv, no readable copy anywhere: a cut-off spill file is copied' ((Test-Path -LiteralPath $bTsv2) -and (Get-Hash $bTsv2) -eq (Get-Hash $tsv2))
    Assert-That 'tsv, no readable copy anywhere: [WARN] says it was copied anyway' (Test-Warned $r 'logs_pending_5678.tsv' 'copied it anyway')
    # ... but with a readable copy (the 1234 case above) it is still refused.
    $t = New-TsvText 9
    Set-Text $tsv ($t.Substring(0, $t.Length - 6))
    $before1234 = Get-Hash $bTsv
    $r = Invoke-Backup $proj $root
    Assert-That 'tsv, readable copy exists: a cut-off spill file is refused' ((Get-Hash $bTsv) -eq $before1234 -and (Test-Warned $r 'logs_pending_1234.tsv' 'newline'))
    Remove-Item -LiteralPath $tsv2 -Force
    Set-Text $tsv (New-TsvText 9)

    # ------------------------------------------------------------------
    # data/history/ratings_history.csv
    # ------------------------------------------------------------------
    $goodHist = Get-Hash $bHist
    Set-Text $hist (New-HistoryText '2026-01-01' 10 @('2026-01-05,BOS'))
    $r = Invoke-Backup $proj $root
    Assert-That 'history: fewer rows in the same date range: exit code 0' ($r.Code -eq 0)
    Assert-That 'history: fewer rows in the same date range keeps the copy' ((Get-Hash $bHist) -eq $goodHist)
    Assert-That 'history: fewer rows [WARN] names the file' (Test-Warned $r 'ratings_history.csv' 'fewer rows.*19 < 20')
    Set-Text $hist ((New-HistoryText '2026-01-01' 10) -replace '^date,team,metric,value', 'date,team,value,metric')
    $r = Invoke-Backup $proj $root
    Assert-That 'history: wrong header keeps the copy' ((Get-Hash $bHist) -eq $goodHist)
    Assert-That 'history: wrong header [WARN]' (Test-Warned $r 'ratings_history.csv' 'expected header')
    $t = New-HistoryText '2026-01-01' 11
    Set-Text $hist ($t.Substring(0, $t.Length - 9))
    $r = Invoke-Backup $proj $root
    Assert-That 'history: cut-off last row keeps the copy' ((Get-Hash $bHist) -eq $goodHist)
    Assert-That 'history: cut-off last row [WARN]' (Test-Warned $r 'ratings_history.csv' 'newline')
    Set-Text $hist ((New-HistoryText '2026-01-01' 10) + "2026-01-1,NYY,elo_rating,`r`n")
    $r = Invoke-Backup $proj $root
    Assert-That 'history: a row without a full date keeps the copy' ((Get-Hash $bHist) -eq $goodHist -and (Test-Warned $r 'ratings_history.csv' 'date'))
    Set-Bytes $hist ([byte[]]@())
    $r = Invoke-Backup $proj $root
    Assert-That 'history: 0 bytes keeps the copy' ((Get-Hash $bHist) -eq $goodHist)
    Assert-That 'history: 0 bytes [WARN]' (Test-Warned $r 'ratings_history.csv' 'empty')
    Assert-That 'history: 0 bytes not counted' ((Get-CopiedCount $r 'data/history') -le 0)
    # Cut down to the newest day only: refused (the cutoff is the newest date
    # minus 400 days, not the new file's own oldest date).
    Set-Text $hist (New-HistoryText '2026-01-10' 1)
    $r = Invoke-Backup $proj $root
    Assert-That 'history: cut down to the newest day keeps the copy' ((Get-Hash $bHist) -eq $goodHist)
    Assert-That 'history: cut down to the newest day [WARN] (2 < 20)' (Test-Warned $r 'ratings_history.csv' 'fewer rows.*2 < 20')
    # A real prune day: a new day 400 days after 2026-01-03 is added, so the
    # writer drops 2026-01-01 and -02 and keeps 2026-01-03 onward. Copied.
    $pruneDay = ([datetime]'2026-01-03').AddDays(400).ToString('yyyy-MM-dd')
    $pruned = (New-HistoryText '2026-01-03' 8) + ("{0},NYY,elo_rating,1501.5`r`n{0},BOS,elo_rating,1498.5`r`n" -f $pruneDay)
    Set-Text $hist $pruned
    $r = Invoke-Backup $proj $root
    Assert-That 'history: a prune day (old days past 400 dropped) is copied' ((Get-Hash $bHist) -eq (Get-Hash $hist))
    Assert-That 'history: a prune day, no [WARN] for it' (-not (Test-Warned $r 'ratings_history.csv' '.'))
    # One row inside the kept window lost on a prune day: refused.
    $goodHist = Get-Hash $bHist
    Set-Text $hist ($pruned -replace "2026-01-05,BOS,[^\r\n]*\r\n", '')
    $r = Invoke-Backup $proj $root
    Assert-That 'history: a row lost inside the kept window is refused' ((Get-Hash $bHist) -eq $goodHist -and (Test-Warned $r 'ratings_history.csv' 'fewer rows'))
    Set-Text $hist $pruned
    Assert-That 'all cases: no .partial file left' (@(Get-Partials $root).Count -eq 0)

    # ------------------------------------------------------------------
    # First run of a day: compare with the newest earlier day that has a copy.
    # ------------------------------------------------------------------
    $root2 = Join-Path $scratch 'bk2'
    $prevName  = (Get-Date).AddDays(-2).ToString('yyyy-MM-dd')
    $olderName = (Get-Date).AddDays(-4).ToString('yyyy-MM-dd')
    $prev  = Join-Path (Join-Path $root2 'mlb') $prevName
    $older = Join-Path (Join-Path $root2 'mlb') $olderName
    New-Duck (Join-Path $prev 'logs\logs.duckdb') 20
    New-Duck (Join-Path $older 'logs\logs.duckdb') 50
    New-Item -ItemType Directory -Force -Path (Join-Path $prev 'history') | Out-Null
    Set-Text (Join-Path $prev 'history\ratings_history.csv') (New-HistoryText '2026-01-01' 12)
    $prevDuckHash = Get-Hash (Join-Path $prev 'logs\logs.duckdb')
    New-Duck $duck 12
    Set-Text $hist (New-HistoryText '2026-01-01' 10)
    $r = Invoke-Backup $proj $root2
    $d2 = Join-Path (Join-Path $root2 'mlb') $today
    Assert-That 'earlier day: exit code 0' ($r.Code -eq 0)
    Assert-That 'earlier day: logs.duckdb with fewer rows than the newest earlier copy is not copied' (-not (Test-Path -LiteralPath (Join-Path $d2 'logs\logs.duckdb')))
    Assert-That 'earlier day: [WARN] names the earlier day' (Test-Warned $r 'logs.duckdb' $prevName)
    Assert-That 'earlier day: history with fewer rows than the earlier copy is not copied' (-not (Test-Path -LiteralPath (Join-Path $d2 'history\ratings_history.csv')))
    Assert-That 'earlier day: the earlier copy is untouched' ((Get-Hash (Join-Path $prev 'logs\logs.duckdb')) -eq $prevDuckHash)
    New-Duck $duck 25
    $r = Invoke-Backup $proj $root2
    Assert-That 'earlier day: more rows than the newest earlier copy is copied (older day ignored)' ((Test-Path -LiteralPath (Join-Path $d2 'logs\logs.duckdb')) -and -not (Test-Warned $r 'logs.duckdb' 'fewer rows'))

    # An unreadable earlier copy does not block a good source.
    $root3 = Join-Path $scratch 'bk3'
    $prev3 = Join-Path (Join-Path $root3 'mlb') $prevName
    New-Item -ItemType Directory -Force -Path (Join-Path $prev3 'logs') | Out-Null
    Set-Bytes (Join-Path $prev3 'logs\logs.duckdb') (New-Filler 4000 ([byte[]](0x58)))
    $r = Invoke-Backup $proj $root3
    $d3 = Join-Path (Join-Path $root3 'mlb') $today
    Assert-That 'unreadable earlier copy: the good source is copied into today' ((Test-Path -LiteralPath (Join-Path $d3 'logs\logs.duckdb')) -and (Get-Hash (Join-Path $d3 'logs\logs.duckdb')) -eq (Get-Hash $duck))
    Assert-That 'unreadable earlier copy: [WARN] says the earlier copy cannot be read' (Test-Warned $r 'logs.duckdb' 'cannot be read')

    # ------------------------------------------------------------------
    # No Rscript: header and size checks only.
    # ------------------------------------------------------------------
    $noR = Join-Path $scratch 'no-such-R\Rscript.exe'
    $root4 = Join-Path $scratch 'bk4'
    $prev4 = Join-Path (Join-Path $root4 'mlb') $prevName
    New-Duck (Join-Path $prev4 'logs\logs.duckdb') 40
    $prev4Hash = Get-Hash (Join-Path $prev4 'logs\logs.duckdb')
    $r = Invoke-Backup $proj $root4 $noR
    $d4Duck = Join-Path (Join-Path (Join-Path $root4 'mlb') $today) 'logs\logs.duckdb'
    Assert-That 'no Rscript: exit code 0' ($r.Code -eq 0)
    Assert-That 'no Rscript: copied into today''s folder' ((Test-Path -LiteralPath $d4Duck) -and (Get-Hash $d4Duck) -eq (Get-Hash $duck))
    Assert-That 'no Rscript: [WARN] says the row count could not be determined' (Test-Warned $r 'logs.duckdb' 'could not be determined')
    Assert-That 'no Rscript: the earlier copy is untouched' ((Get-Hash (Join-Path $prev4 'logs\logs.duckdb')) -eq $prev4Hash)
    Set-Bytes $duck (New-Filler 900000 ([byte[]](0x58)))
    $before4 = Get-Hash $d4Duck
    $r = Invoke-Backup $proj $root4 $noR
    Assert-That 'no Rscript: the header check still refuses a non-DuckDB file' ((Get-Hash $d4Duck) -eq $before4 -and (Test-Warned $r 'logs.duckdb' 'DuckDB file header'))
    New-Duck $duck 0
    $r = Invoke-Backup $proj $root4 $noR
    if ((Get-Item -LiteralPath $duck).Length -lt (Get-Item -LiteralPath $d4Duck).Length) {
        Assert-That 'no Rscript: a smaller DuckDB file keeps today''s copy' ((Get-Hash $d4Duck) -eq $before4 -and (Test-Warned $r 'logs.duckdb' 'smaller'))
    } else {
        Assert-That 'no Rscript: a DuckDB file not smaller in bytes replaces today''s copy with a [WARN]' ((Get-Hash $d4Duck) -eq (Get-Hash $duck) -and (Test-Warned $r 'logs.duckdb' 'could not be determined'))
    }

    # Temp files the R helper writes (".<name>.<random>.tmp") are never picked up.
    Set-Text (Join-Path $proj 'data\history\.ratings_history.csv.1a2b.tmp') 'x'
    Set-Text (Join-Path $proj 'logs\.logs_pending_1.tsv.1a2b.tmp') 'x'
    $root5 = Join-Path $scratch 'bk5'
    $r = Invoke-Backup $proj $root5
    $d5 = Join-Path (Join-Path $root5 'mlb') $today
    Assert-That 'temp files from R/atomic_write.R are not backed up' (@(Get-ChildItem -LiteralPath $d5 -Recurse -Force -File -Filter '*.tmp').Count -eq 0)

    # A round row count (R's cat() would print 100000 as 1e+05) is read as a count.
    $root6 = Join-Path $scratch 'bk6'
    $d6Duck = Join-Path (Join-Path (Join-Path $root6 'mlb') $today) 'logs\logs.duckdb'
    New-Duck $duck 100000
    $r = Invoke-Backup $proj $root6
    Assert-That '100000 rows: copied, no [WARN] for it' ((Test-Path -LiteralPath $d6Duck) -and (Get-Hash $d6Duck) -eq (Get-Hash $duck) -and -not (Test-Warned $r 'logs.duckdb' '.'))
    $d6Hash = Get-Hash $d6Duck
    New-Duck $duck 99999
    $r = Invoke-Backup $proj $root6
    Assert-That '99999 rows after 100000: refused with both counts' ((Get-Hash $d6Duck) -eq $d6Hash -and (Test-Warned $r 'logs.duckdb' 'fewer rows.*99999 < 100000'))
}
finally {
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}

Write-Host ("{0} passed, {1} failed" -f $script:passes, $script:failures)
if ($script:failures -gt 0) { exit 1 }
exit 0
