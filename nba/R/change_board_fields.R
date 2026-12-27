# ==============================================================================
# R/change_board_fields.R - Change board: box-score fields for the extra stats
# cb_box_fields() adds the counts the rate stats need to hp_clean_box()'s rows.
# Needs R/hot_players.R first. Base R + stats only; fetches nothing.
# ==============================================================================

CB_RAW_FIELDS <- c(fgm = "field_goals_made", fga = "field_goals_attempted", ftm = "free_throws_made",
                   fta = "free_throws_attempted", oreb = "offensive_rebounds", dreb = "defensive_rebounds",
                   tov = "turnovers")
CB_TEAM_MIN_FLOOR <- 200   # a team's minutes in a game: 240 in regulation; under this the usage share is not trusted

# d: hp_clean_box(raw). Returns d with fgm, fga, ftm, fta, oreb, dreb, tov, ts_den,
# usg_num and usg_den added, matched to raw on (game_id, athlete_id).
#   ts_den  = 2 * (fga + 0.44 * fta)
#   usg_num = fga + 0.44 * fta + tov
#   usg_den = team usg_num * min / (team min / 5)
# A (game, team) whose minutes sum to under CB_TEAM_MIN_FLOOR gets NA usg_num and
# NA usg_den on every row, and one warning naming the count.
cb_box_fields <- function(raw, d) {
  miss <- setdiff(CB_RAW_FIELDS, names(raw))
  if (length(miss)) stop("box scores lack columns: ", paste(miss, collapse = ", "))
  if (!all(c("game_id", "athlete_id") %in% names(raw))) stop("box scores lack columns: game_id, athlete_id")
  raw <- as.data.frame(raw)
  rk <- paste(as.character(raw$game_id), as.character(raw$athlete_id))
  dk <- paste(d$game_id, d$id)
  # match() takes the first raw row, so a repeated game and player (say a did-not-play row ahead
  # of the played one) would supply the wrong counts; stop instead of guessing which is right.
  rep_k <- unique(rk[duplicated(rk)]); rep_k <- rep_k[rep_k %in% dk]
  if (length(rep_k)) stop("raw box rows repeat a game and player for ", length(rep_k), " played rows")
  at <- match(dk, rk)
  if (anyNA(at)) stop("cleaned rows with no raw box row: ", sum(is.na(at)))
  for (k in names(CB_RAW_FIELDS)) d[[k]] <- as.numeric(raw[[CB_RAW_FIELDS[[k]]]][at])
  bad <- colSums(is.na(d[names(CB_RAW_FIELDS)]))
  if (any(bad > 0)) stop("missing values among played rows: ", paste(names(bad)[bad > 0], bad[bad > 0], collapse = ", "))
  d$ts_den  <- 2 * (d$fga + 0.44 * d$fta)
  d$usg_num <- d$fga + 0.44 * d$fta + d$tov
  key <- paste(d$game_id, d$team)
  team_num <- stats::ave(d$usg_num, key, FUN = sum)
  team_min <- stats::ave(d$min, key, FUN = sum)
  d$usg_den <- team_num * d$min / (team_min / 5)
  short <- team_min < CB_TEAM_MIN_FLOOR
  if (any(short)) {
    d$usg_num[short] <- NA_real_; d$usg_den[short] <- NA_real_
    warning(sprintf("team minutes under %d for %d team-games; usage numerator and denominator left NA for them",
                    CB_TEAM_MIN_FLOOR, length(unique(key[short]))), call. = FALSE)
  }
  d
}
