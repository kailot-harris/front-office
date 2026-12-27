# ==============================================================================
# Change board stats (NBA_analytics#620): rate-stat hand-check rows, added after the independent
# review (study fix round 1). A separate seeded draw (rules seed) of 10 listed real-order rows,
# stratified: 5 ft_pct and 5 ts_pct, one row per player-view-night (the smallest candidate it was
# listed at). Each row is recomputed from the raw box rows with arithmetic typed here (no cb_*,
# cbs_* or hp_* call): the last <window> played regular-season games through the night are recent,
# the season's earlier played games are earlier; both stretches must meet the row's minimum
# (ft_pct: FTA; ts_pct: FGA + 0.44 FTA); rates FTM / FTA and PTS / (2 x (FGA + 0.44 FTA)).
# Light work: reads two columns' worth of raw rows, no shuffle, no lock needed.
# Usage: CB_RULES_JSON=<rules> HP_BOX_DIR=<box folder> Rscript tools/change_board_stats_handcheck_rate.R
#        (writes docs/research/<name>_handcheck_rate.csv)
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("tools/change_board_study_lib.R"); cbs_lock_script("tools/change_board_stats_handcheck_rate.R", "change_board_stats_handcheck_rate")   # owner 2026-12-24: runs only under the compute lock
rules <- fromJSON(Sys.getenv("CB_RULES_JSON"), simplifyVector = FALSE); NAME <- rules$name
L <- read.csv(file.path("docs/research", paste0(NAME, "_listed_real.csv")), colClasses = c(id = "character", night = "character"))
L <- L[L$run == "real" & L$listed & L$stat %in% c("ft_pct", "ts_pct"), ]
L <- L[order(L$season, L$night, L$stat, L$window, L$id, L$min_attempts), ]
L <- L[!duplicated(L[c("season", "night", "stat", "window", "id")]), ]
set.seed(as.integer(rules$seed) + 1L)          # a separate draw from the main hand-check (which uses the seed itself)
pick <- unlist(lapply(c("ft_pct", "ts_pct"), function(s) { i <- which(L$stat == s); i[sort(sample.int(length(i), min(5L, length(i))))] }))
S <- L[pick, ]
files <- vapply(rules$data_files, `[[`, "", "file"); md5 <- vapply(rules$data_files, `[[`, "", "md5")
p <- file.path(Sys.getenv("HP_BOX_DIR"), files)
if (!identical(unname(tools::md5sum(p)), unname(md5))) stop("a box file differs from the rules' copy")
nba <- c("ATL", "BKN", "BOS", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GS", "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN",
         "NO", "NY", "OKC", "ORL", "PHI", "PHX", "POR", "SA", "SAC", "TOR", "UTAH", "WSH")
cols <- c("season", "season_type", "game_id", "game_date", "athlete_id", "team_abbreviation", "opponent_team_abbreviation", "minutes",
          "did_not_play", "points", "field_goals_attempted", "free_throws_made", "free_throws_attempted")
raw <- do.call(rbind, lapply(p, function(f) { r <- as.data.frame(readRDS(f)); r[r$season %in% unique(S$season), cols] }))
rows <- list()
for (i in seq_len(nrow(S))) {
  x <- S[i, ]
  r <- raw[which(raw$season == x$season & as.character(raw$athlete_id) == x$id & as.Date(raw$game_date) <= as.Date(x$night)), ]
  r <- r[r$season_type %in% 2L & r$team_abbreviation %in% nba & r$opponent_team_abbreviation %in% nba &
           !(r$did_not_play %in% TRUE) & !is.na(r$minutes) & r$minutes > 0, ]
  r <- r[order(as.Date(r$game_date), r$game_id), ]; r <- r[!duplicated(r$game_id), ]
  n <- nrow(r); rec <- seq_len(n) > n - x$window; ea <- !rec
  att <- function(z) if (x$stat == "ft_pct") sum(z$free_throws_attempted) else sum(z$field_goals_attempted + 0.44 * z$free_throws_attempted)
  val <- function(z) if (x$stat == "ft_pct") 100 * sum(z$free_throws_made) / sum(z$free_throws_attempted) else
    100 * sum(z$points) / (2 * sum(z$field_goals_attempted + 0.44 * z$free_throws_attempted))
  e <- val(r[ea, ]); k <- val(r[rec, ]); ae <- att(r[ea, ]); ak <- att(r[rec, ])
  scale <- if (abs(x$earlier) <= 1.5) 0.01 else 1                    # the CSV may hold shares or percent
  ok_val <- abs(e * scale - x$earlier) < 0.005 * max(1, abs(x$earlier)) && abs(k * scale - x$recent) < 0.005 * max(1, abs(x$recent))
  ok_min <- ae >= x$min_attempts && ak >= x$min_attempts
  ok_dir <- sign(k - e) == sign(x$change)
  rows[[i]] <- data.frame(
    row_id = paste(x$season, x$night, x$stat, x$window, x$min_attempts, x$id, sep = "|"),
    reader = "Task 3 implementer (agent session, not the owner); added after the independent review",
    source = "raw player_box rows (ESPN via hoopR), recomputed by tools/change_board_stats_handcheck_rate.R with arithmetic typed there",
    seen = sprintf("%d played games through the night, recent %d; attempts earlier %.1f, recent %.1f (minimum %d); rate earlier %.2f, recent %.2f against listed %.2f, %.2f; %s",
                   n, sum(rec), ae, ak, x$min_attempts, e * scale, k * scale, x$earlier, x$recent, if (x$change > 0) "rise" else "drop"),
    verdict = if (ok_val && ok_min && ok_dir) "correct" else "wrong", stringsAsFactors = FALSE)
}
H <- do.call(rbind, rows)
write.csv(H, file.path("docs/research", paste0(NAME, "_handcheck_rate.csv")), row.names = FALSE)
cat(sprintf("drawn %d (ft_pct %d, ts_pct %d) from %d distinct listed rate rows; correct %d, wrong %d\n", nrow(H),
            sum(S$stat == "ft_pct"), sum(S$stat == "ts_pct"), nrow(L), sum(H$verdict == "correct"), sum(H$verdict == "wrong")))
print(H[c("row_id", "seen", "verdict")], right = FALSE)
