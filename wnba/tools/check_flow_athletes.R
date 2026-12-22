# ==============================================================================
# tools/check_flow_athletes.R - run the flow athlete id guard over every archive
# (WNBA_analytics#421, R/flow_athlete_check.R)
#
# Inputs: web/public/data/flow/*.json (athleteIds, athleteNames, text = the feed's
# play description); the player box score cache CACHE_PLAYER_BOX, or
# $WNBA_PLAYER_BOX_RDS (read only); data/flow_known_renames.csv and
# data/flow_known_play_exceptions.csv.
# Prints counts only (no descriptions). Exit 1 if any game fails a check.
# Usage: Rscript tools/check_flow_athletes.R [--csv out.csv]  (absent-name rows)
# ==============================================================================
local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (length(f)) setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
})
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("R/flow_athlete_check.R")

args <- commandArgs(trailingOnly = TRUE)
csv_out <- if ("--csv" %in% args) args[which(args == "--csv") + 1L] else NA_character_
box_path <- Sys.getenv("WNBA_PLAYER_BOX_RDS", CACHE_PLAYER_BOX)
box <- if (file.exists(box_path)) as.data.frame(readRDS(box_path)) else NULL
box_ids <- flow_box_ids_by_game(box)
renames <- flow_known_renames(); exceptions <- flow_known_play_exceptions()
files <- list.files(WEB_FLOW_DIR, pattern = "^[0-9]+\\.json$", full.names = TRUE)
on_disk <- flow_names_on_disk(WEB_FLOW_DIR)

fails <- list(); absent <- list()
for (f in files) {
  a <- jsonlite::fromJSON(f, simplifyVector = FALSE)
  r <- flow_check_game(a, box_ids[[as.character(a$gameId)]], on_disk, renames, exceptions)
  if (!r$ok) fails[[a$gameId]] <- r$failures
  if (nrow(r$absent)) absent[[a$gameId]] <- r$absent
}
ab <- do.call(rbind, absent); fl <- do.call(rbind, fails)
cat(sprintf("archives: %d; box score: %s (%d games)\n", length(files), if (is.null(box)) "missing" else "read", length(box_ids)))
cat(sprintf("games failing: %d\n", length(fails)))
if (!is.null(fl)) print(table(fl$check))
cat(sprintf("absent-name entries: %d in %d games\n", if (is.null(ab)) 0L else nrow(ab), length(absent)))
if (!is.null(ab)) print(table(ab$status))
if (!is.na(csv_out) && !is.null(ab)) utils::write.csv(ab, csv_out, row.names = FALSE)
if (length(fails)) quit(status = 1L)
