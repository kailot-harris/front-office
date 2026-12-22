# ==============================================================================
# tools/change_board_handcheck.R - draw and print the hand-check sample (#613, recipe 5)
#
# Draws 30 listed player-stats (seeded, 613) from the committed real-order event list
# docs/research/change_board_listed_real.csv and prints, for each, the player's RAW
# box rows (not hp_clean_box()) for that season up to the night: every regular-season
# row with its minutes, the stat and the did-not-play flag, marking the last n played
# games. A reader then checks by eye that the recent games are the player's last n
# played regular-season games, that no preseason, All-Star or did-not-play row was
# counted (rows whose team or opponent is not one of the 30 teams are marked "exhibition"),
# and that the per-game values agree with the listed direction and rates.
# The verdicts go into docs/research/change_board_handcheck.csv by hand.
# Usage: HP_BOX_DIR=<box folder> Rscript tools/change_board_handcheck.R > <listing>
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
DIR <- "docs/research"
rules <- fromJSON(file.path(DIR, "change_board_rules.json"), simplifyVector = FALSE)
L <- read.csv(file.path(DIR, "change_board_listed_real.csv"), stringsAsFactors = FALSE, colClasses = c(id = "character"))
set.seed(613L)
S <- L[sort(sample.int(nrow(L), 30L)), ]
files <- vapply(rules$data_files, `[[`, "", "file"); md5 <- vapply(rules$data_files, `[[`, "", "md5")
p <- file.path(Sys.getenv("HP_BOX_DIR"), files)
if (!identical(unname(tools::md5sum(p)), unname(md5))) stop("a box file differs from the rules' copy")
raw <- do.call(rbind, lapply(p, function(f) { r <- as.data.frame(readRDS(f)); r <- r[r$season %in% unique(S$season), ]
  r[c("season", "season_type", "game_id", "game_date", "athlete_id", "athlete_display_name", "team_abbreviation", "opponent_team_abbreviation",
      "minutes", "did_not_play", "points", "rebounds", "assists", "three_point_field_goals_made", "steals", "blocks")] }))
col <- c(pts = "points", reb = "rebounds", ast = "assists", fg3m = "three_point_field_goals_made", stl = "steals", blk = "blocks")
for (i in seq_len(nrow(S))) {
  x <- S[i, ]
  r <- raw[which(raw$season == x$season & as.character(raw$athlete_id) == x$id & as.Date(raw$game_date) <= as.Date(x$night)), ]   # which(): NA rows never match
  r <- r[order(as.Date(r$game_date), r$game_id), ]
  r$stat <- if (x$stat == "pra") r$points + r$rebounds + r$assists else r[[col[[x$stat]]]]
  nba <- c("ATL", "BKN", "BOS", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GS", "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN",
           "NO", "NY", "OKC", "ORL", "PHI", "PHX", "POR", "SA", "SAC", "TOR", "UTAH", "WSH")   # typed here, not HP_NBA_TEAMS, so the reading is independent
  exhibition <- !(r$team_abbreviation %in% nba) | !(r$opponent_team_abbreviation %in% nba)
  played <- r$season_type %in% 2L & !exhibition & !(r$did_not_play %in% TRUE) & !is.na(r$minutes) & r$minutes > 0
  pos <- cumsum(played); G <- sum(played)
  r$mark <- ifelse(exhibition, "exhibition", ifelse(!played, "not counted", ifelse(pos > G - x$window, "RECENT", "earlier")))
  cat(sprintf("\n=== row %d | %s (%s) season %d night %s | %s window %d | listed earlier36 %.2f recent36 %.2f change36 %+.2f p %.5f\n",
              i, r$athlete_display_name[nrow(r)], x$id, x$season, x$night, x$stat, x$window, x$earlier36, x$recent36, x$change36, x$p))
  e <- r[r$mark == "earlier", ]; k <- r[r$mark == "RECENT", ]
  cat(sprintf("rows %d, played regular season %d, not counted %d (types: %s); earlier %d games %.0f min %.0f stat; recent %d games %.0f min %.0f stat\n",
              nrow(r), G, sum(!played), paste(names(table(r$season_type[!played])), collapse = "/"), nrow(e), sum(e$minutes), sum(e$stat), nrow(k), sum(k$minutes), sum(k$stat)))
  show <- r[r$mark != "earlier" | seq_len(nrow(r)) > nrow(r) - x$window - 4L, c("game_date", "season_type", "team_abbreviation", "opponent_team_abbreviation", "minutes", "did_not_play", "stat", "mark")]
  print(show, row.names = FALSE)
}
write.csv(data.frame(row_id = paste(S$season, S$night, S$stat, S$window, S$id, sep = "|"), reader = "", source = "", seen = "", verdict = ""),
          file.path(tempdir(), "handcheck_blank.csv"), row.names = FALSE)
