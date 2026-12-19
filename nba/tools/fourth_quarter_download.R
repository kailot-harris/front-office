# ==============================================================================
# tools/fourth_quarter_download.R - fetch past NBA play-by-play for the
# fourth-quarter study (NBA_analytics#556) into THIS checkout's cache/q4/.
#
# Research only. Writes only cache/q4/ (gitignored via cache/), never the shared
# cache. Each season file is saved as returned by hoopR::load_nba_pbp(); nothing
# is summarised here, so holdout files (2025) are downloaded and checksummed
# but not opened for results. A manifest (source, hoopR version, download time,
# md5, rows) is written to cache/q4/manifest.csv for the study's audit block.
#
# Usage: Rscript tools/fourth_quarter_download.R [season ...]
#   default seasons: 2002:2019, 2021:2025 (end years; 2020 bubble left out)
# ==============================================================================

if (!requireNamespace("hoopR", quietly = TRUE)) stop("tools/fourth_quarter_download.R needs the hoopR package (research tool, run by hand).")

OUT_DIR <- file.path("cache", "q4")
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)
args <- commandArgs(trailingOnly = TRUE)
SEASONS <- if (length(args)) as.integer(args) else c(2002:2019, 2021:2025)
MANIFEST <- file.path(OUT_DIR, "manifest.csv")

man <- if (file.exists(MANIFEST)) read.csv(MANIFEST, stringsAsFactors = FALSE) else NULL
for (s in SEASONS) {
  path <- file.path(OUT_DIR, sprintf("pbp_%d.rds", s))
  if (file.exists(path) && !is.null(man) && s %in% man$season) {
    message(sprintf("%d: already present, skipped", s)); next
  }
  t0 <- Sys.time()
  d <- tryCatch(hoopR::load_nba_pbp(seasons = s), error = function(e) {
    message(sprintf("%d: FAILED %s", s, conditionMessage(e))); NULL })
  if (is.null(d) || !nrow(d)) { message(sprintf("%d: no rows", s)); next }
  saveRDS(as.data.frame(d), path)
  row <- data.frame(season = s,
                    source = "hoopR::load_nba_pbp (sportsdataverse-data release espn_nba_pbp)",
                    hoopR_version = as.character(packageVersion("hoopR")),
                    downloaded_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                    file = basename(path), rows = nrow(d),
                    md5 = unname(tools::md5sum(path)), stringsAsFactors = FALSE)
  man <- rbind(man[!is.null(man) & man$season != s, , drop = FALSE], row)
  write.csv(man, MANIFEST, row.names = FALSE)
  message(sprintf("%d: %d rows, %.0fs", s, nrow(d), as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  rm(d); gc(verbose = FALSE)
}
