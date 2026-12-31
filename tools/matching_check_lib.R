# Helpers for the matching check (NBA_analytics#637, step 2). Research only; no result is ever read.
MC_HOME_COURT <- 2.4    # points; config/projector value in every batch
MC_SLATE_SIGMA <- 11.8  # points; MARGIN_SIGMA used by the October slate formula
MC_OUTCOMES <- c("target_home_win", "actual_winner", "correct", "brier_component", "log_loss_component",
                 "status", "resolved_timestamp")

mc_implied_gap <- function(p) qnorm(p) * MC_SLATE_SIGMA - MC_HOME_COURT

# live, reb: data frames with p (home win chance) and gap (points), same row order
mc_compare <- function(live, reb, limits = list(abs = 3, signed = 1, lo = 0.90, hi = 1.10)) {
  stopifnot(nrow(live) == nrow(reb), nrow(live) > 0, !anyNA(live$p), !anyNA(reb$p), !anyNA(live$gap), !anyNA(reb$gap))
  d <- 100 * (reb$p - live$p)
  s_live <- ifelse(live$p >= 0.5, 1, -1); s_reb <- ifelse(reb$p >= 0.5, 1, -1)
  o <- data.frame(n = nrow(live), abs_pp = mean(abs(d)), home_pp = mean(d), fav_pp = mean(d * s_live),
                  fav_pp_rebuilt_favorite = mean(d * s_reb),
                  gap_live = mean(abs(live$gap)), gap_rebuilt = mean(abs(reb$gap)))
  o$gap_ratio <- o$gap_rebuilt / o$gap_live
  o$gap_sd_ratio <- if (nrow(live) > 1) sd(reb$gap) / sd(live$gap) else NA_real_
  o$pass_abs <- o$abs_pp <= limits$abs
  o$pass_home <- abs(o$home_pp) <= limits$signed
  o$pass_fav <- abs(o$fav_pp) <= limits$signed
  o$pass_gap <- o$gap_ratio >= limits$lo & o$gap_ratio <= limits$hi
  o$pass <- o$pass_abs & o$pass_home & o$pass_fav & o$pass_gap
  o
}

# Each player's team from games before D only; last season's team only before cold_until, and after that
# only for last season's regulars (regular_minutes or more, regular season and playoffs) with no game yet.
mc_games_only_roster <- function(box, prev, D, cold_until, last_season = NULL, regular_minutes = Inf) {
  if (!is.null(last_season)) prev <- prev[prev$season == last_season, , drop = FALSE]
  last_row <- function(x) {
    x <- x[as.Date(x$game_date) < D & x$team_id %in% 1:30, , drop = FALSE]
    x <- x[order(as.Date(x$game_date)), , drop = FALSE]
    x <- x[!duplicated(x$athlete_id, fromLast = TRUE), , drop = FALSE]
    data.frame(team_name = as.character(x$team_name), team_id = as.integer(x$team_id),
               player_id = as.integer(x$athlete_id), player_name = as.character(x$athlete_display_name),
               position = as.character(x$athlete_position_abbreviation), stringsAsFactors = FALSE)
  }
  cur <- last_row(box)
  p <- last_row(prev)
  if (D >= cold_until) {
    m <- if (is.finite(regular_minutes)) tapply(as.numeric(prev$minutes), as.integer(prev$athlete_id), sum, na.rm = TRUE) else numeric()
    p <- p[as.character(p$player_id) %in% names(m)[m >= regular_minutes], ]
  }
  r <- rbind(cur, p[!p$player_id %in% cur$player_id, ])
  r$jersey <- rep(NA_character_, nrow(r))
  r <- r[order(r$team_id, r$player_id), ]; rownames(r) <- NULL
  r
}

mc_rewrite_paths <- function(lines, sandbox)
  gsub("[cC]:/Users/[^/]+/kayceeslices/(front-office/)?NBA Analytics", sandbox, lines, perl = TRUE)

# A folder named by an environment variable; stops when it is not set or not there.
mc_folder <- function(var) {
  p <- Sys.getenv(var)
  if (!nzchar(p) || !dir.exists(p)) stop("set ", var, " to an existing folder")
  p
}
