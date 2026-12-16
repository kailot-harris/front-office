# ==============================================================================
# tools/check_stint_minutes.R
# One-off check for #296: in cache/stint_lineups.rds, every team's stint minutes
# in every game should add up to the game length (48 + 5 per overtime) and no
# team's stints should overlap. Prints a per-season summary and lists every
# failing game (game_id, team, total minutes, expected) rather than dropping it.
#
# Usage (from the repo root): Rscript tools/check_stint_minutes.R [path]
# Exit status is 0 even when games fail; this is a report, not a gate.
# ==============================================================================

args <- commandArgs(trailingOnly = TRUE)
path <- if (length(args) >= 1) args[[1]] else file.path("cache", "stint_lineups.rds")
if (!file.exists(path)) stop("No stint file at ", path, "; run build_stint_dataset.R first.")

source("pbp_cache_utils.R")
source("stint_clock_utils.R")

x <- readRDS(path)
need <- c("game_id", "team", "start_clock", "end_clock", "game_periods")
miss <- setdiff(need, names(x))
if (length(miss)) stop("stint file lacks column(s): ", paste(miss, collapse = ", "))

res <- check_stint_minutes(x)

cat(sprintf("Stint minutes check: %s\n", normalizePath(path, winslash = "/")))
for (sn in sort(unique(res$season))) {
  r <- res[res$season == sn, ]
  bad_games <- unique(r$game_id[!r$ok])
  cat(sprintf("  season %s: %d games checked, %d team-games, %d games failing (%d team-games)\n",
              sn, length(unique(r$game_id)), nrow(r), length(bad_games), sum(!r$ok)))
}
fail <- res[!res$ok, ]
if (nrow(fail) == 0) {
  cat("All games: every team's stint minutes equal 48 + 5 per OT.\n")
} else {
  cat("\nFailing games:\n")
  fail$minutes <- round(fail$minutes, 2)
  print(fail[, c("season", "game_id", "team", "minutes", "expected", "game_periods", "overlap")],
        row.names = FALSE)
}

# Periods build_stint_dataset.R dropped because their lineups could not be pinned
# to five a side (#299), with the reason for each.
unres <- attr(x, "unresolved")
if (!is.null(unres) && nrow(unres) > 0) {
  cat("\nUnresolved periods (dropped, so their games fall short):\n")
  print(unres[order(unres$game_id, unres$period), c("game_id", "period", "reason")], row.names = FALSE)
}
