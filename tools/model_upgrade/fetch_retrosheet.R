# ==============================================================================
# tools/model_upgrade/fetch_retrosheet.R -- SB-8c (MLB-Analytics#226) history
#
# One-time research backfill, not a daily feed. Downloads Retrosheet's parsed
# per-season CSV archives (game info, team stats with lineups, batting and
# pitching by player by game) and its biographical file into the git-ignored
# cache/model_upgrade/retrosheet/. Nothing is executed from the downloads; they
# are read as data only.
#
#   The information used here was obtained free of charge from and is
#   copyrighted by Retrosheet. Interested parties may contact Retrosheet at
#   "www.retrosheet.org".
#
# Usage: Rscript --vanilla tools/model_upgrade/fetch_retrosheet.R 2012 2025
# ==============================================================================
args <- as.integer(commandArgs(trailingOnly = TRUE))
first <- if (length(args) >= 1) args[1] else 2012L
last  <- if (length(args) >= 2) args[2] else 2025L
dir <- file.path("cache", "model_upgrade", "retrosheet")
dir.create(dir, recursive = TRUE, showWarnings = FALSE)

get <- function(url, dest) {
  if (file.exists(dest) && file.size(dest) > 0) return(invisible(TRUE))
  for (i in 1:3) {
    ok <- tryCatch({ utils::download.file(url, dest, mode = "wb", quiet = TRUE); TRUE }, error = function(e) FALSE)
    if (ok && file.size(dest) > 0) return(invisible(TRUE))
    Sys.sleep(5 * i)
  }
  stop("download failed: ", url)
}
unz_to <- function(zip, sub) {
  out <- file.path(dir, sub); dir.create(out, showWarnings = FALSE)
  utils::unzip(zip, exdir = out, junkpaths = TRUE)
  out
}

get("https://www.retrosheet.org/downloads/biodata.zip", file.path(dir, "biodata.zip"))
unz_to(file.path(dir, "biodata.zip"), "bio")
for (y in first:last) {
  z <- file.path(dir, sprintf("%dcsvs.zip", y))
  get(sprintf("https://www.retrosheet.org/downloads/%d/%dcsvs.zip", y, y), z)
  files <- unz_to(z, as.character(y))
  cat(sprintf("[INFO] retrosheet %d: %s\n", y, paste(list.files(files), collapse = ", ")))
  Sys.sleep(2)   # be gentle with a volunteer-run site
}

# Chadwick Bureau register (Retrosheet id <-> MLBAM id, birth dates). Open Data
# Commons Attribution License; credited in docs/research/model_upgrade_sb8c.md.
reg_dir <- file.path("cache", "model_upgrade", "chadwick")
dir.create(reg_dir, recursive = TRUE, showWarnings = FALSE)
for (h in c(0:9, letters[1:6])) {
  get(sprintf("https://raw.githubusercontent.com/chadwickbureau/register/master/data/people-%s.csv", h),
      file.path(reg_dir, sprintf("people-%s.csv", h)))
}
cat("[INFO] chadwick register:", length(list.files(reg_dir)), "files\n")
