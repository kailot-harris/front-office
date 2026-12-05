# ==============================================================================
# tools/live_wp_model/plays.R  (NFL_analytics#281)
#
# Play-level table: one row per regular-season play with a valid situation (posteam, down,
# ydstogo, yardline_100 all present), carrying the live state of contract section 1 as it was
# at the snap (home perspective) plus the label.
#
# Choices (also in docs/live_wp_model_bakeoff.md):
#   * Regular season only: the client serves regular-season games, whose overtime is one
#     10-minute period that can end tied; postseason overtime differs.
#   * Score at the snap = posteam_score / defteam_score (nflfastR: score at the start of the
#     play), i.e. score_differential, turned to home perspective. total_home_score is the score
#     after the play and would leak the play's own outcome.
#   * Clock = quarter_seconds_remaining at the snap; period = qtr (5 = overtime).
#   * Timeouts = home_/away_timeouts_remaining at the snap, clamped to 0..3.
#   * Kneels, spikes and penalty no-plays are kept: each is a real live state a viewer sees.
#   * Label = home team won. Tied games (rare, regular-season OT) are excluded from training
#     and scoring: a tie is neither outcome and the client settles it at 0.5 outside the model.
# ==============================================================================

lw_data_dir <- function() {
  d <- Sys.getenv(LIVE_WP_DATA_DIR_ENV, "")
  if (!nzchar(d)) stop(sprintf("Set %s to the folder holding pbp_<season>.rds", LIVE_WP_DATA_DIR_ENV))
  d
}

lw_read_pbp <- function(seasons, data_dir = lw_data_dir()) {
  files <- file.path(data_dir, sprintf("pbp_%d.rds", seasons))
  miss <- files[!file.exists(files)]
  if (length(miss)) stop("missing shared pbp file(s): ", paste(basename(miss), collapse = ", "))
  dplyr::bind_rows(lapply(files, readRDS))
}

# pbp -> play table with live state columns + label + nflfastR ep (EP-table fitting target).
lw_build_plays <- function(pbp, margins) {
  p <- pbp[pbp$season_type == "REG" & !is.na(pbp$posteam) & !is.na(pbp$down) &
             !is.na(pbp$ydstogo) & pbp$ydstogo >= 1 & !is.na(pbp$yardline_100) &
             !is.na(pbp$score_differential) & !is.na(pbp$quarter_seconds_remaining) &
             !is.na(pbp$result), ]
  home_poss <- p$posteam == p$home_team
  clamp_to <- function(x) pmin(pmax(x, 0), 3)
  out <- data.frame(
    game_id = p$game_id, play_id = p$play_id, season = as.integer(p$season), week = as.integer(p$week),
    lead = ifelse(home_poss, p$score_differential, -p$score_differential),
    period = as.integer(p$qtr),
    clockSec = p$quarter_seconds_remaining,
    poss = ifelse(home_poss, "home", "away"),
    down = p$down, ydsToGo = p$ydstogo, yardline100 = p$yardline_100,
    homeTimeouts = clamp_to(p$home_timeouts_remaining),
    awayTimeouts = clamp_to(p$away_timeouts_remaining),
    result = p$result, ep = p$ep,
    stringsAsFactors = FALSE
  )
  out <- out[out$result != 0, ]
  out$y <- as.integer(out$result > 0)
  out$pregameMargin <- margins$projected_margin[match(out$game_id, margins$game_id)]
  out <- out[!is.na(out$pregameMargin) & !is.na(out$homeTimeouts) & !is.na(out$awayTimeouts), ]
  out$result <- NULL
  out
}
