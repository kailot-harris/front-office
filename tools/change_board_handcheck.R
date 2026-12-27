# ==============================================================================
# tools/change_board_handcheck.R - draw and print the hand-check sample (#613, #620; recipe 5)
#
# Which study: env CB_RULES_JSON (default docs/research/change_board_rules.json, #613); files
# are prefixed with the rules' `name`; the draw count and seed come from the rules' `handcheck`
# (default 30 rows, seed = the issue).
# Draws listed player-stats (seeded) from the committed real-order event list
# docs/research/<name>_listed_real.csv and prints, for each, the player's RAW box rows (not
# hp_clean_box()) for that season up to the night: every regular-season row with its minutes,
# the stat's raw counts and the did-not-play flag, marking the last n played games. A reader
# then checks by eye that the recent games are the player's last n played regular-season games,
# that no preseason, All-Star or did-not-play row was counted (rows whose team or opponent is
# not one of the 30 teams are marked "exhibition"), and that the per-game counts agree with the
# listed direction and rates. For usage, the team's plays are not printed (the reader checks the
# player's own counts and minutes; team totals are listed under "Not checked").
# The verdicts go into docs/research/<name>_handcheck.csv by hand.
# Usage: CB_RULES_JSON=<rules> HP_BOX_DIR=<box folder> Rscript tools/change_board_handcheck.R > <listing>
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("tools/change_board_study_lib.R"); cbs_lock_script("tools/change_board_handcheck.R", "change_board_handcheck")   # owner 2026-12-24: runs only under the compute lock
DIR <- "docs/research"
RULES_JSON <- { p <- Sys.getenv("CB_RULES_JSON"); if (nzchar(p)) p else file.path(DIR, "change_board_rules.json") }
rules <- fromJSON(RULES_JSON, simplifyVector = FALSE)
NAME <- rules$name
N_ROWS <- if (!is.null(rules$handcheck$rows)) as.integer(rules$handcheck$rows) else 30L
L <- read.csv(file.path(DIR, paste0(NAME, "_listed_real.csv")), stringsAsFactors = FALSE, colClasses = c(id = "character"))
if (!"earlier" %in% names(L)) { L$earlier <- L$earlier36; L$recent <- L$recent36; L$change <- L$change36 }   # #613 CSV column names
HAS_MIN <- "min_attempts" %in% names(L)                                   # #613 rows have no minimum
if (!HAS_MIN) L$min_attempts <- NA_real_
set.seed(if (!is.null(rules$handcheck$seed)) as.integer(rules$handcheck$seed) else as.integer(rules$issue))
S <- L[sort(sample.int(nrow(L), min(N_ROWS, nrow(L)))), ]
files <- vapply(rules$data_files, `[[`, "", "file"); md5 <- vapply(rules$data_files, `[[`, "", "md5")
p <- file.path(Sys.getenv("HP_BOX_DIR"), files)
if (!identical(unname(tools::md5sum(p)), unname(md5))) stop("a box file differs from the rules' copy")
# Raw columns per stat, typed here (not from R/), so the reading is independent.
RAW <- list(pra = c("points", "rebounds", "assists"), pts = "points", reb = "rebounds", oreb = "offensive_rebounds", dreb = "defensive_rebounds",
            ast = "assists", fg3m = "three_point_field_goals_made", stl = "steals", blk = "blocks", tov = "turnovers",
            ft_pct = c("free_throws_made", "free_throws_attempted"), ts_pct = c("points", "field_goals_attempted", "free_throws_attempted"),
            usg = c("field_goals_attempted", "free_throws_attempted", "turnovers"))
keep <- unique(c("season", "season_type", "game_id", "game_date", "athlete_id", "athlete_display_name", "team_abbreviation",
                 "opponent_team_abbreviation", "minutes", "did_not_play", unlist(RAW[unique(S$stat)])))
raw <- do.call(rbind, lapply(p, function(f) { r <- as.data.frame(readRDS(f)); r <- r[r$season %in% unique(S$season), ]; r[intersect(keep, names(r))] }))
nba <- c("ATL", "BKN", "BOS", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GS", "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN",
         "NO", "NY", "OKC", "ORL", "PHI", "PHX", "POR", "SA", "SAC", "TOR", "UTAH", "WSH")   # typed here, not HP_NBA_TEAMS, so the reading is independent
for (i in seq_len(nrow(S))) {
  x <- S[i, ]; cols <- RAW[[x$stat]]
  r <- raw[which(raw$season == x$season & as.character(raw$athlete_id) == x$id & as.Date(raw$game_date) <= as.Date(x$night)), ]   # which(): NA rows never match
  r <- r[order(as.Date(r$game_date), r$game_id), ]
  r$stat <- if (x$stat == "pra") r$points + r$rebounds + r$assists else if (length(cols) == 1L) r[[cols]] else NA_real_
  exhibition <- !(r$team_abbreviation %in% nba) | !(r$opponent_team_abbreviation %in% nba)
  played <- r$season_type %in% 2L & !exhibition & !(r$did_not_play %in% TRUE) & !is.na(r$minutes) & r$minutes > 0
  pos <- cumsum(played); G <- sum(played)
  r$mark <- ifelse(exhibition, "exhibition", ifelse(!played, "not counted", ifelse(pos > G - x$window, "RECENT", "earlier")))
  cat(sprintf("\n=== row %d | %s (%s) season %d night %s | %s window %d min %s | listed earlier %.2f recent %.2f change %+.2f p %.5f\n",
              i, r$athlete_display_name[nrow(r)], x$id, x$season, x$night, x$stat, x$window, if (is.na(x$min_attempts)) "none" else x$min_attempts,
              x$earlier, x$recent, x$change, x$p))
  e <- r[r$mark == "earlier", ]; k <- r[r$mark == "RECENT", ]
  sums <- function(z) paste(sprintf("%s %.0f", cols, colSums(z[, cols, drop = FALSE])), collapse = ", ")
  cat(sprintf("rows %d, played regular season %d, not counted %d (types: %s); earlier %d games %.0f min (%s); recent %d games %.0f min (%s)\n",
              nrow(r), G, sum(!played), paste(names(table(r$season_type[!played])), collapse = "/"), nrow(e), sum(e$minutes), sums(e),
              nrow(k), sum(k$minutes), sums(k)))
  show <- r[r$mark != "earlier" | seq_len(nrow(r)) > nrow(r) - x$window - 4L,
            c("game_date", "season_type", "team_abbreviation", "opponent_team_abbreviation", "minutes", "did_not_play", cols, "mark")]
  print(show, row.names = FALSE)
}
row_id <- if (HAS_MIN) paste(S$season, S$night, S$stat, S$window, ifelse(is.na(S$min_attempts), "none", S$min_attempts), S$id, sep = "|") else
  paste(S$season, S$night, S$stat, S$window, S$id, sep = "|")                # #613 row ids
write.csv(data.frame(row_id = row_id,
                     reader = "", source = "", seen = "", verdict = ""),
          file.path(tempdir(), "handcheck_blank.csv"), row.names = FALSE)
