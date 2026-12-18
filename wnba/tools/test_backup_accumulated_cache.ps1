<#
.SYNOPSIS
    Tests tools/backup_accumulated_cache.ps1's source checks (WNBA_analytics#385;
    ported from NBA_analytics#522's tools/test_backup_accumulated_cache.ps1).

.DESCRIPTION
    Replays a full-disk failure: a good prediction_accuracy_log.rds sits in
    today's backup folder, then the cache copy becomes (a) 0 bytes, (b) not
    gzip, (c) readable but with fewer rows. Each run must keep the backup copy
    unchanged, print a [WARN] line and exit 0. The same for
    series_length_predictions.rds (0 bytes, not gzip, smaller), logs.duckdb
    (0 bytes, no "DUCK" magic, smaller) and the data/history files (0 bytes,
    wrong header, NUL padding, smaller). Also covers the earlier-day comparison
    for the prediction log, and that a normal run still copies and counts every
    good file.

    The prediction log is judged by readability and row count, not bytes, and
    its .rds and .csv as one pair. The "log rows" cases cover: a log with
    fewer bytes but as many rows is copied; fewer rows is skipped; an
    unreadable log is skipped; the pair is copied or skipped together; with
    Rscript unavailable the log is copied into today's folder and an earlier
    copy is untouched. Real logs are written with Rscript, so R must be
    installed.

    Everything lives in a temp folder outside any git checkout; nothing real
    is read or written.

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

function New-Bytes([byte[]]$Head, [int]$Total) {
    $b = New-Object byte[] $Total
    for ($i = 0; $i -lt $Total; $i++) { $b[$i] = [byte](65 + ($i % 26)) }
    for ($i = 0; $i -lt $Head.Length -and $i -lt $Total; $i++) { $b[$i] = $Head[$i] }
    return ,$b
}
$GZ   = [byte[]](0x1F, 0x8B, 0x08, 0x00)
# A DuckDB file starts with an 8-byte checksum, then the ASCII magic "DUCK".
$DUCK = [byte[]](0x94, 0x2D, 0x89, 0x5A, 0x81, 0x6E, 0x8F, 0x0F, 0x44, 0x55, 0x43, 0x4B)
function Set-Bytes([string]$Path, [byte[]]$Bytes) { [System.IO.File]::WriteAllBytes($Path, $Bytes) }
function Get-Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }

function Invoke-Backup([string]$Cache, [string]$Logs, [string]$Root, [string]$History, [string]$Rscript) {
    if ($Rscript) {
        $out = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $backupScript -CacheDir $Cache -LogsDir $Logs -BackupRoot $Root -HistoryDir $History -RscriptPath $Rscript
    } else {
        $out = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $backupScript -CacheDir $Cache -LogsDir $Logs -BackupRoot $Root -HistoryDir $History
    }
    return [pscustomobject]@{ Lines = @($out | ForEach-Object { "$_" }); Code = $LASTEXITCODE }
}
function Test-Warned($Run, [string]$Name, [string]$Pattern) {
    return [bool](@($Run.Lines | Where-Object { $_ -like '`[WARN`]*' -and $_ -like "*$Name*" -and $_ -match $Pattern }).Count -gt 0)
}
function Test-Noted($Run, [string]$Name, [string]$Pattern) {
    return [bool](@($Run.Lines | Where-Object { ($_ -like '`[WARN`]*' -or $_ -like '`[BACKUP`]*') -and $_ -like "*$Name*" -and $_ -match $Pattern }).Count -gt 0)
}
function Get-CopiedCount($Run, [string]$Kind) {
    $line = @($Run.Lines | Where-Object { $_ -match "^\[BACKUP\] (\d+) $Kind" })
    if ($line.Count -eq 0) { return -1 }
    return [int]([regex]::Match($line[0], "^\[BACKUP\] (\d+)").Groups[1].Value)
}

# Real prediction logs, written by R: New-Log <dir> <rows> [-Wide] writes
# prediction_accuracy_log.rds and .csv. -Wide adds a long text column, so a
# wide log has more bytes than a narrow one with as many (or more) rows.
$rscriptExe = (Get-Command Rscript -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1)
if ($rscriptExe) { $rscriptExe = $rscriptExe.Source }
else { $rscriptExe = @(Get-ChildItem -Path 'C:\Program Files\R\R-*\bin\x64\Rscript.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | ForEach-Object { $_.FullName }) | Select-Object -First 1 }
if (-not $rscriptExe) { Write-Host '[FAIL] Rscript not found; these tests write real logs with R'; exit 1 }
$script:makeLogR = $null
function New-Log([string]$Dir, [int]$Rows, [switch]$Wide, [string]$Only = 'both') {
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    $rds = if ($Only -eq 'csv') { 'none' } else { Join-Path $Dir 'prediction_accuracy_log.rds' }
    $csv = if ($Only -eq 'rds') { 'none' } else { Join-Path $Dir 'prediction_accuracy_log.csv' }
    $w = if ($Wide) { '1' } else { '0' }
    & $rscriptExe --vanilla $script:makeLogR $rds $csv $Rows $w
    if ($LASTEXITCODE -ne 0) { throw "could not write a test log in $Dir" }
}

$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ("wnba-backup-test-" + [guid]::NewGuid().ToString('N'))
try {
    $cache = Join-Path $scratch 'cache'
    $logs  = Join-Path $scratch 'logs'
    $root  = Join-Path $scratch 'bk'
    $hist  = Join-Path $scratch 'history'
    New-Item -ItemType Directory -Force -Path $cache, $logs, $root, $hist | Out-Null
    $script:makeLogR = Join-Path $scratch 'make_log.R'
    Set-Content -LiteralPath $script:makeLogR -Encoding ASCII -Value @(
        'a <- commandArgs(TRUE); n <- as.integer(a[3])',
        'df <- data.frame(schema_version = rep(3L, n), game_id = as.character(seq_len(n)), p = round(seq_len(n) / (n + 1), 3))',
        "if (a[4] == '1') df`$note <- vapply(seq_len(n), function(i) paste(rep(letters[(i %% 26) + 1], 400), collapse = ''), '')",
        "if (a[1] != 'none') saveRDS(df, a[1])",
        "if (a[2] != 'none') utils::write.csv(df, a[2], row.names = FALSE, na = '')"
    )
    $today = Get-Date -Format 'yyyy-MM-dd'
    $day   = Join-Path (Join-Path $root 'wnba') $today
    $dayCache = Join-Path $day 'cache'
    $dayLogs  = Join-Path $day 'logs'
    New-Item -ItemType Directory -Force -Path $dayCache, $dayLogs | Out-Null

    $log    = 'prediction_accuracy_log.rds'
    $bkLog  = Join-Path $dayCache $log
    $srcLog = Join-Path $cache $log
    New-Log $dayCache 10 -Only rds
    $goodHash = Get-Hash $bkLog
    # The log's .csv next to it. The pair is copied or skipped together.
    New-Log $cache 12 -Only csv

    # (a) 0-byte source.
    Set-Bytes $srcLog ([byte[]]@())
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(a) 0-byte log: exit code 0' ($r.Code -eq 0)
    Assert-That '(a) 0-byte log: backup copy unchanged' ((Get-Hash $bkLog) -eq $goodHash)
    Assert-That '(a) 0-byte log: [WARN] names the file and says empty' (Test-Warned $r $log 'empty')
    Assert-That '(a) the .csv of the pair is skipped with it' (-not (Test-Path -LiteralPath (Join-Path $dayCache 'prediction_accuracy_log.csv')))
    Assert-That '(a) [WARN] says the .csv was skipped because of the pair' (Test-Warned $r 'prediction_accuracy_log.csv' 'pair')
    Assert-That '(a) skipped files not counted: the run says nothing was copied' ([bool](@($r.Lines | Where-Object { $_ -match 'Nothing copied' }).Count -gt 0))

    # (b) non-gzip source (larger than the backup, so only the header check can stop it).
    Set-Bytes $srcLog (New-Bytes ([byte[]](0x58, 0x0A)) 5000)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(b) non-gzip log: exit code 0' ($r.Code -eq 0)
    Assert-That '(b) non-gzip log: backup copy unchanged' ((Get-Hash $bkLog) -eq $goodHash)
    Assert-That '(b) non-gzip log: [WARN] names the file and the gzip header' (Test-Warned $r $log 'gzip')

    # (c) readable source with fewer rows than today's copy.
    New-Log $cache 5 -Only rds
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(c) fewer rows: exit code 0' ($r.Code -eq 0)
    Assert-That '(c) fewer rows: backup copy unchanged' ((Get-Hash $bkLog) -eq $goodHash)
    Assert-That '(c) fewer rows: [WARN] names the file and says fewer rows' (Test-Warned $r $log 'fewer rows')

    # (d) good source with more rows replaces it.
    New-Log $cache 12 -Only rds
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(d) good log: exit code 0' ($r.Code -eq 0)
    Assert-That '(d) good log: backup copy refreshed' ((Get-Hash $bkLog) -eq (Get-Hash $srcLog))
    Assert-That '(d) good log: no [WARN] for it' (-not (Test-Warned $r $log '.'))
    Assert-That '(d) good log: 2 files copied' ((Get-CopiedCount $r 'append-only') -eq 2)

    # series_length_predictions.rds: a write-once file, byte and gzip rules.
    $sl = 'series_length_predictions.rds'
    $srcSl = Join-Path $cache $sl
    $bkSl = Join-Path $dayCache $sl
    Set-Bytes $srcSl (New-Bytes $GZ 2000)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That 'series length: a good file is copied' ((Test-Path -LiteralPath $bkSl) -and ((Get-Hash $bkSl) -eq (Get-Hash $srcSl)))
    $slHash = Get-Hash $bkSl
    Set-Bytes $srcSl ([byte[]]@())
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That 'series length: 0-byte source keeps the backup, [WARN] says empty, exit 0' (((Get-Hash $bkSl) -eq $slHash) -and (Test-Warned $r $sl 'empty') -and $r.Code -eq 0)
    Set-Bytes $srcSl (New-Bytes ([byte[]](0x00, 0x00)) 3000)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That 'series length: non-gzip source keeps the backup, [WARN] says gzip' (((Get-Hash $bkSl) -eq $slHash) -and (Test-Warned $r $sl 'gzip') -and $r.Code -eq 0)
    Set-Bytes $srcSl (New-Bytes $GZ 1000)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That 'series length: smaller source keeps the backup, [WARN] says smaller' (((Get-Hash $bkSl) -eq $slHash) -and (Test-Warned $r $sl 'smaller') -and $r.Code -eq 0)
    Set-Bytes $srcSl (New-Bytes $GZ 2000)

    # logs.duckdb: "DUCK" magic at bytes 8-11, byte rule.
    $db = 'logs.duckdb'
    $srcDb = Join-Path $logs $db
    $bkDb = Join-Path $dayLogs $db
    Set-Bytes $srcDb (New-Bytes $DUCK 4096)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That 'duckdb: a good file is copied into logs/' ((Test-Path -LiteralPath $bkDb) -and ((Get-Hash $bkDb) -eq (Get-Hash $srcDb)))
    $dbHash = Get-Hash $bkDb
    Set-Bytes $srcDb ([byte[]]@())
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That 'duckdb: 0-byte source keeps the backup, [WARN] says empty, exit 0' (((Get-Hash $bkDb) -eq $dbHash) -and (Test-Warned $r $db 'empty') -and $r.Code -eq 0)
    Set-Bytes $srcDb (New-Bytes ([byte[]](0x00)) 8192)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That 'duckdb: source without the DUCK magic keeps the backup, [WARN] says DUCK' (((Get-Hash $bkDb) -eq $dbHash) -and (Test-Warned $r $db 'DUCK') -and $r.Code -eq 0)
    Set-Bytes $srcDb (New-Bytes $DUCK 2048)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That 'duckdb: smaller source keeps the backup, [WARN] says smaller' (((Get-Hash $bkDb) -eq $dbHash) -and (Test-Warned $r $db 'smaller') -and $r.Code -eq 0)
    Set-Bytes $srcDb (New-Bytes $DUCK 8192)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That 'duckdb: a larger good file replaces the backup' ((Get-Hash $bkDb) -eq (Get-Hash $srcDb))

    # A normal run: every good named file is copied and counted, the same set as before.
    $root1 = Join-Path $scratch 'bk1'
    $r = Invoke-Backup $cache $logs $root1 $hist
    $d1 = Join-Path (Join-Path $root1 'wnba') $today
    Assert-That 'normal run: exit code 0' ($r.Code -eq 0)
    Assert-That 'normal run: the 4 named files are copied and counted' ((Get-CopiedCount $r 'append-only') -eq 4)
    Assert-That 'normal run: cache/ holds the log pair and the series file, logs/ the duckdb' (
        (Test-Path -LiteralPath (Join-Path $d1 'cache\prediction_accuracy_log.rds')) -and
        (Test-Path -LiteralPath (Join-Path $d1 'cache\prediction_accuracy_log.csv')) -and
        (Test-Path -LiteralPath (Join-Path $d1 'cache\series_length_predictions.rds')) -and
        (Test-Path -LiteralPath (Join-Path $d1 'logs\logs.duckdb')))
    Assert-That 'normal run: no [WARN] at all' (@($r.Lines | Where-Object { $_ -like '`[WARN`]*' }).Count -eq 0)

    # Earlier-day comparison: today's folder has no copy of the log yet.
    $root2 = Join-Path $scratch 'bk2'
    $prevName = (Get-Date).AddDays(-3).ToString('yyyy-MM-dd')
    $olderName = (Get-Date).AddDays(-5).ToString('yyyy-MM-dd')
    $prev = Join-Path (Join-Path (Join-Path $root2 'wnba') $prevName) 'cache'
    $older = Join-Path (Join-Path (Join-Path $root2 'wnba') $olderName) 'cache'
    New-Log $prev 10
    New-Log $older 30
    New-Log $cache 8
    $r = Invoke-Backup $cache $logs $root2 $hist
    $day2Log = Join-Path (Join-Path (Join-Path (Join-Path $root2 'wnba') $today) 'cache') $log
    Assert-That 'earlier day: exit code 0' ($r.Code -eq 0)
    Assert-That 'earlier day: a log with fewer rows than the newest earlier backup is not copied' (-not (Test-Path -LiteralPath $day2Log))
    Assert-That 'earlier day: [WARN] names the file and the earlier day' (Test-Warned $r $log $prevName)
    New-Log $cache 12
    $r = Invoke-Backup $cache $logs $root2 $hist
    Assert-That 'earlier day: a log with at least as many rows as the newest earlier backup is copied' ((Test-Path -LiteralPath $day2Log) -and ((Get-Hash $day2Log) -eq (Get-Hash $srcLog)))
    Assert-That 'earlier day: compares with the newest earlier day, not an older one' (-not (Test-Warned $r $log 'fewer rows'))

    # data/history: bad files are skipped, a good one copied, a smaller one kept back.
    $root3 = Join-Path $scratch 'bk3'
    $hDay = Join-Path (Join-Path (Join-Path $root3 'wnba') $today) 'history'
    Set-Content -LiteralPath (Join-Path $hist 'ratings_history.csv') -Value "`"date`",`"team`",`"metric`",`"value`"`r`n`"2026-07-01`",`"LV`",`"net_rating`",`"5.1`"`r`n`"2026-07-01`",`"NY`",`"net_rating`",`"3.2`"" -Encoding ASCII
    Set-Bytes (Join-Path $hist 'empty_history.csv') ([byte[]]@())
    Set-Bytes (Join-Path $hist 'padded_history.csv') ([byte[]](@(0x64, 0x61, 0x74, 0x65, 0x0A) + @(0) * 40))
    $r = Invoke-Backup $cache $logs $root3 $hist
    Assert-That 'history: exit code 0' ($r.Code -eq 0)
    Assert-That 'history: good ratings_history.csv copied' (Test-Path -LiteralPath (Join-Path $hDay 'ratings_history.csv'))
    Assert-That 'history: 0-byte file not copied' (-not (Test-Path -LiteralPath (Join-Path $hDay 'empty_history.csv')))
    Assert-That 'history: [WARN] names the 0-byte file' (Test-Warned $r 'empty_history.csv' 'empty')
    Assert-That 'history: NUL-padded file not copied' (-not (Test-Path -LiteralPath (Join-Path $hDay 'padded_history.csv')))
    Assert-That 'history: [WARN] names the NUL-padded file' (Test-Warned $r 'padded_history.csv' 'NUL')
    Assert-That 'history: count excludes the skipped files' ((Get-CopiedCount $r 'data/history') -eq 1)
    Remove-Item -LiteralPath (Join-Path $hist 'empty_history.csv'), (Join-Path $hist 'padded_history.csv')
    $hGoodHash = Get-Hash (Join-Path $hDay 'ratings_history.csv')
    # Wrong header, but larger: only the header check can stop it.
    Set-Content -LiteralPath (Join-Path $hist 'ratings_history.csv') -Value ("garbage,line`r`n" + ('x' * 400)) -Encoding ASCII
    $r = Invoke-Backup $cache $logs $root3 $hist
    Assert-That 'history: a ratings_history.csv without its "date" header keeps the existing copy' ((Get-Hash (Join-Path $hDay 'ratings_history.csv')) -eq $hGoodHash)
    Assert-That 'history: [WARN] names the file and the header' (Test-Warned $r 'ratings_history.csv' 'header')
    # Valid header, fewer bytes (one day lost).
    Set-Content -LiteralPath (Join-Path $hist 'ratings_history.csv') -Value "`"date`",`"team`",`"metric`",`"value`"" -Encoding ASCII
    $r = Invoke-Backup $cache $logs $root3 $hist
    Assert-That 'history: smaller source keeps the existing copy' ((Get-Hash (Join-Path $hDay 'ratings_history.csv')) -eq $hGoodHash)
    Assert-That 'history: [WARN] names the smaller file' (Test-Warned $r 'ratings_history.csv' 'smaller')
    Assert-That 'history: exit code 0 after skipping' ($r.Code -eq 0)

    # Log rows (WNBA_analytics#385): readability and row count decide, not bytes;
    # the .rds and .csv go together. Each case: fresh cache and backup root,
    # yesterday's folder holds a WIDE 10-row log (more bytes per row).
    $script:lr = 0
    function New-LogCase {
        $script:lr++
        $c = Join-Path $scratch "lcache$($script:lr)"
        $rt = Join-Path $scratch "lbk$($script:lr)"
        $y = Join-Path (Join-Path (Join-Path $rt 'wnba') ((Get-Date).AddDays(-1).ToString('yyyy-MM-dd'))) 'cache'
        New-Log $y 10 -Wide
        return [pscustomobject]@{
            Cache = $c; Root = $rt; Yday = $y
            Today = Join-Path (Join-Path (Join-Path $rt 'wnba') $today) 'cache'
            YRds = Get-Hash (Join-Path $y 'prediction_accuracy_log.rds')
            YCsv = Get-Hash (Join-Path $y 'prediction_accuracy_log.csv')
        }
    }
    function Test-YdayKept($Case) {
        return ((Get-Hash (Join-Path $Case.Yday 'prediction_accuracy_log.rds')) -eq $Case.YRds) -and
               ((Get-Hash (Join-Path $Case.Yday 'prediction_accuracy_log.csv')) -eq $Case.YCsv)
    }
    function Test-InToday($Case, [string]$Name) {
        $t = Join-Path $Case.Today $Name
        return (Test-Path -LiteralPath $t) -and ((Get-Hash $t) -eq (Get-Hash (Join-Path $Case.Cache $Name)))
    }
    $lrds = 'prediction_accuracy_log.rds'
    $lcsv = 'prediction_accuracy_log.csv'
    $noLogs = Join-Path $scratch 'no-logs'

    # (lr-a) fewer bytes, same rows -> copied.
    $k = New-LogCase
    New-Log $k.Cache 10
    Assert-That '(lr-a) setup: the source .rds and .csv are smaller in bytes than yesterday''s' (
        ((Get-Item (Join-Path $k.Cache $lrds)).Length -lt (Get-Item (Join-Path $k.Yday $lrds)).Length) -and
        ((Get-Item (Join-Path $k.Cache $lcsv)).Length -lt (Get-Item (Join-Path $k.Yday $lcsv)).Length))
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist
    Assert-That '(lr-a) smaller but valid log: exit code 0' ($r.Code -eq 0)
    Assert-That '(lr-a) smaller but valid log: .rds copied into today''s folder' (Test-InToday $k $lrds)
    Assert-That '(lr-a) smaller but valid log: .csv copied into today''s folder' (Test-InToday $k $lcsv)
    Assert-That '(lr-a) smaller but valid log: no [WARN] for the log' (-not (Test-Warned $r 'prediction_accuracy_log' '.'))
    Assert-That '(lr-a) smaller but valid log: 2 files counted' ((Get-CopiedCount $r 'append-only') -eq 2)
    Assert-That '(lr-a) yesterday''s copies byte-identical' (Test-YdayKept $k)
    # More rows, still fewer bytes, replaces today's copy.
    New-Log $k.Cache 11
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist
    Assert-That '(lr-a) more rows replaces today''s copy (both files)' ((Test-InToday $k $lrds) -and (Test-InToday $k $lcsv) -and $r.Code -eq 0)

    # (lr-b) fewer rows -> skipped, both files.
    $k = New-LogCase
    New-Log $k.Cache 9
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist
    Assert-That '(lr-b) fewer rows: exit code 0' ($r.Code -eq 0)
    Assert-That '(lr-b) fewer rows: [WARN] for the .rds says fewer rows' (Test-Warned $r $lrds 'fewer rows')
    Assert-That '(lr-b) fewer rows: [WARN] for the .csv says fewer rows' (Test-Warned $r $lcsv 'fewer rows')
    Assert-That '(lr-b) fewer rows: nothing of the log in today''s folder' (-not (Test-Path -LiteralPath (Join-Path $k.Today $lrds)) -and -not (Test-Path -LiteralPath (Join-Path $k.Today $lcsv)))
    Assert-That '(lr-b) yesterday''s copies byte-identical' (Test-YdayKept $k)

    # (lr-c) unreadable log (gzip header, then garbage) -> skipped, with its .csv.
    $k = New-LogCase
    New-Log $k.Cache 12
    Set-Bytes (Join-Path $k.Cache $lrds) (New-Bytes $GZ 5000)
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist
    Assert-That '(lr-c) unreadable log: exit code 0' ($r.Code -eq 0)
    Assert-That '(lr-c) unreadable log: [WARN] says R cannot read it' (Test-Warned $r $lrds 'cannot read')
    Assert-That '(lr-c) unreadable log: [WARN] for the .csv names the pair' (Test-Warned $r $lcsv 'pair')
    Assert-That '(lr-c) unreadable log: nothing of the log in today''s folder' (-not (Test-Path -LiteralPath (Join-Path $k.Today $lrds)) -and -not (Test-Path -LiteralPath (Join-Path $k.Today $lcsv)))
    Assert-That '(lr-c) yesterday''s copies byte-identical' (Test-YdayKept $k)
    Assert-That '(lr-c) one [WARN] per skipped log file' (@($r.Lines | Where-Object { $_ -like '`[WARN`]*prediction_accuracy_log*' }).Count -eq 2)

    # (lr-d) pair: the .rds is fine (12 rows) but the .csv has fewer rows (9) -> both skipped.
    $k = New-LogCase
    New-Log $k.Cache 12 -Only rds
    New-Log $k.Cache 9 -Only csv
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist
    Assert-That '(lr-d) pair: exit code 0' ($r.Code -eq 0)
    Assert-That '(lr-d) pair: [WARN] for the .csv says fewer rows' (Test-Warned $r $lcsv 'fewer rows')
    Assert-That '(lr-d) pair: [WARN] for the good .rds names the pair' (Test-Warned $r $lrds 'pair')
    Assert-That '(lr-d) pair: the good .rds is not copied alone' (-not (Test-Path -LiteralPath (Join-Path $k.Today $lrds)))
    Assert-That '(lr-d) pair: the .csv is not copied' (-not (Test-Path -LiteralPath (Join-Path $k.Today $lcsv)))
    Assert-That '(lr-d) yesterday''s copies byte-identical' (Test-YdayKept $k)
    # And the other way round: the .csv is fine, the .rds unreadable.
    New-Log $k.Cache 12 -Only csv
    Set-Bytes (Join-Path $k.Cache $lrds) (New-Bytes $GZ 5000)
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist
    Assert-That '(lr-d) pair: a good .csv is not copied when the .rds is refused' (-not (Test-Path -LiteralPath (Join-Path $k.Today $lcsv)) -and $r.Code -eq 0)
    # A .csv whose header lost game_id is refused before R is asked.
    New-Log $k.Cache 12
    Set-Content -LiteralPath (Join-Path $k.Cache $lcsv) -Value ("x,y`r`n" + ('1,2' + "`r`n") * 50) -Encoding ASCII
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist
    Assert-That '(lr-d) pair: a .csv without game_id in its header is refused with its .rds' (
        (Test-Warned $r $lcsv 'game_id') -and (Test-Warned $r $lrds 'pair') -and -not (Test-Path -LiteralPath (Join-Path $k.Today $lrds)))

    # (lr-e) Rscript unavailable -> copied into today's folder, yesterday untouched.
    $noR = Join-Path $scratch 'no-such-R\Rscript.exe'
    $k = New-LogCase
    New-Log $k.Cache 9
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist $noR
    Assert-That '(lr-e) no Rscript: exit code 0' ($r.Code -eq 0)
    Assert-That '(lr-e) no Rscript: .rds copied into today''s folder' (Test-InToday $k $lrds)
    Assert-That '(lr-e) no Rscript: .csv copied into today''s folder' (Test-InToday $k $lcsv)
    Assert-That '(lr-e) no Rscript: a line says the row count could not be determined' (Test-Noted $r $lrds 'could not be determined')
    Assert-That '(lr-e) no Rscript: 2 files counted' ((Get-CopiedCount $r 'append-only') -eq 2)
    Assert-That '(lr-e) yesterday''s copies byte-identical' (Test-YdayKept $k)
    # Today's folder now holds a copy: a smaller source keeps it (byte rule), as a pair.
    $todayRds = Get-Hash (Join-Path $k.Today $lrds)
    $todayCsv = Get-Hash (Join-Path $k.Today $lcsv)
    New-Log $k.Cache 3
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist $noR
    Assert-That '(lr-e) no Rscript, today has a copy: smaller source keeps today''s copies' (
        ((Get-Hash (Join-Path $k.Today $lrds)) -eq $todayRds) -and ((Get-Hash (Join-Path $k.Today $lcsv)) -eq $todayCsv) -and $r.Code -eq 0)
    Assert-That '(lr-e) no Rscript, today has a copy: [WARN] says smaller' (Test-Warned $r $lrds 'smaller')
    # With R back, a readable source with as many rows as today's copy replaces it.
    New-Log $k.Cache 9
    $r = Invoke-Backup $k.Cache $noLogs $k.Root $hist
    Assert-That '(lr-e) R back: a log with as many rows as today''s copy replaces it' ((Test-InToday $k $lrds) -and (Test-InToday $k $lcsv) -and $r.Code -eq 0)

    # Temp files the R helper writes (".<name>.<random>.tmp") are never picked up.
    Set-Bytes (Join-Path $cache '.prediction_accuracy_log.rds.1a2b3c.tmp') (New-Bytes $GZ 50)
    Set-Bytes (Join-Path $hist '.ratings_history.csv.1a2b3c.tmp') (New-Bytes ([byte[]](0x22)) 50)
    $root5 = Join-Path $scratch 'bk5'
    $r = Invoke-Backup $cache $logs $root5 $hist
    $d5 = Join-Path (Join-Path $root5 'wnba') $today
    Assert-That 'temp files from R/atomic_write.R are not backed up' (
        -not (Test-Path -LiteralPath (Join-Path $d5 'cache\.prediction_accuracy_log.rds.1a2b3c.tmp')) -and
        -not (Test-Path -LiteralPath (Join-Path $d5 'history\.ratings_history.csv.1a2b3c.tmp')))
}
finally {
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}

Write-Host ("{0} passed, {1} failed" -f $script:passes, $script:failures)
if ($script:failures -gt 0) { exit 1 }
exit 0
