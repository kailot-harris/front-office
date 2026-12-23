# ==============================================================================
# R/rapm_blend.R
#
# Study helpers for NBA_analytics#261:
#   Walk-forward prior-informed ridge RAPM vs season-share mix vs prior-only.
# Research-only: nothing here is wired into rapm_engine.R, pipelines, or site.
# ==============================================================================

RAPM_BLEND_SEED      <- 261L    # rapm_blend_rules.json: seed
RAPM_BLEND_LAMBDA    <- 3000    # rapm_engine.R:145 RAPM_LAMBDA
RAPM_BLEND_GAUGE_TOL <- 1e-3    # rapm_engine.R:517 RAPM_GAUGE_TOL
RAPM_BLEND_W0        <- 0.25    # tools/study_rapm_prior_weight.R:46 W0["rapm"]
RAPM_BLEND_EPS_P     <- 1e-15   # tools/study_rapm_prior_weight.R:55 EPS_P
RAPM_BLEND_ROT_W     <- c(36, 34, 32, 28, 26, 24, 22, 18, 10, 10) / 240 * 5 # season_simulator.R:337-343

normalize_nba_team_abbr <- function(x) {
  map <- c(
    "GS"   = "GSW",
    "NO"   = "NOP",
    "NY"   = "NYK",
    "SA"   = "SAS",
    "UTAH" = "UTA",
    "WSH"  = "WAS"
  )
  out <- as.character(x)
  hit <- out %in% names(map)
  out[hit] <- unname(map[out[hit]])
  out
}

map_possessions_to_dates <- function(possessions, team_map, schedule_df) {
  off_abbr <- normalize_nba_team_abbr(unname(team_map[as.character(possessions$offense_team_id)]))
  pts <- as.numeric(possessions$points)
  gid <- as.character(possessions$game_id)

  agg <- stats::aggregate(pts, by = list(game_id = gid, team = off_abbr), FUN = sum)
  by_g <- split(agg, agg$game_id)
  p_rows <- do.call(rbind, lapply(names(by_g), function(g) {
    df <- by_g[[g]]
    if (nrow(df) != 2L) stop(sprintf("Game %s has %d teams in possessions.", g, nrow(df)))
    df <- df[order(df$team), ]
    data.frame(
      game_id = g,
      teamA = df$team[1],
      ptsA = as.integer(round(df$x[1])),
      teamB = df$team[2],
      ptsB = as.integer(round(df$x[2])),
      stringsAsFactors = FALSE
    )
  }))

  sp_comp <- schedule_df[schedule_df$status_type_completed == TRUE, , drop = FALSE]
  sp_comp$game_date <- as.Date(sp_comp$game_date)
  h_abbr <- normalize_nba_team_abbr(sp_comp$home_abbreviation)
  a_abbr <- normalize_nba_team_abbr(sp_comp$away_abbreviation)
  h_pts  <- as.integer(round(as.numeric(sp_comp$home_score)))
  a_pts  <- as.integer(round(as.numeric(sp_comp$away_score)))

  swap <- a_abbr < h_abbr
  sp_key <- data.frame(
    espn_game_id = as.character(sp_comp$game_id),
    game_date = sp_comp$game_date,
    teamA = ifelse(swap, a_abbr, h_abbr),
    ptsA  = ifelse(swap, a_pts, h_pts),
    teamB = ifelse(swap, h_abbr, a_abbr),
    ptsB  = ifelse(swap, h_pts, a_pts),
    stringsAsFactors = FALSE
  )

  m <- merge(p_rows, sp_key, by = c("teamA", "ptsA", "teamB", "ptsB"), all.x = TRUE)
  if (nrow(m) != nrow(p_rows) || any(is.na(m$game_date)) || any(duplicated(m$espn_game_id))) {
    stop(sprintf("Failed 1-to-1 box-score date mapping: %d of %d mapped.",
                 sum(!is.na(m$game_date)), nrow(p_rows)))
  }
  setNames(m$game_date, m$game_id)
}

filter_possessions_before_date <- function(possessions, game_dates, cutoff_date, allowed_seasons = NULL) {
  if (any(is.na(game_dates))) {
    stop("Look-ahead guard: missing game_date in possessions.")
  }
  if (!is.null(allowed_seasons) && "season" %in% names(possessions)) {
    bad_seasons <- setdiff(unique(possessions$season), allowed_seasons)
    if (length(bad_seasons) > 0) {
      stop(sprintf("Look-ahead guard: disallowed season(s) present: %s",
                   paste(bad_seasons, collapse = ", ")))
    }
  }
  keep <- game_dates < as.Date(cutoff_date)
  possessions[keep, , drop = FALSE]
}

check_rapm_blend_gauge <- function(orapm, drapm, tol = RAPM_BLEND_GAUGE_TOL) {
  offenders <- c(
    ORAPM = abs(mean(orapm)),
    DRAPM = abs(mean(drapm)),
    total = abs(mean(orapm + drapm))
  )
  bad <- offenders[offenders > tol]
  if (length(bad) > 0) {
    stop(sprintf("RAPM gauge constraint violated: %s",
                 paste(sprintf("mean(%s)=%.4g", names(bad), bad), collapse = "; ")))
  }
  invisible(TRUE)
}

build_rapm_matrices <- function(poss_df, all_players) {
  n_obs <- nrow(poss_df)
  n_p   <- length(all_players)
  p_idx <- setNames(seq_len(n_p), all_players)

  off_cols <- c("off_player_1", "off_player_2", "off_player_3", "off_player_4", "off_player_5")
  def_cols <- c("def_player_1", "def_player_2", "def_player_3", "def_player_4", "def_player_5")

  i_list <- vector("list", 10L)
  j_list <- vector("list", 10L)
  x_list <- vector("list", 10L)

  for (k in seq_len(5L)) {
    oid <- as.character(poss_df[[off_cols[k]]])
    oj  <- unname(p_idx[oid])
    ok_o <- !is.na(oj)
    i_list[[k]] <- which(ok_o)
    j_list[[k]] <- oj[ok_o]
    x_list[[k]] <- rep(1, sum(ok_o))

    did <- as.character(poss_df[[def_cols[k]]])
    dj  <- unname(p_idx[did])
    ok_d <- !is.na(dj)
    i_list[[5L + k]] <- which(ok_d)
    j_list[[5L + k]] <- n_p + dj[ok_d]
    x_list[[5L + k]] <- rep(1, sum(ok_d))
  }

  X <- Matrix::sparseMatrix(
    i = unlist(i_list),
    j = unlist(j_list),
    x = unlist(x_list),
    dims = c(n_obs, 2L * n_p)
  )
  y <- as.numeric(poss_df$points)
  list(X = X, y = y, n_players = n_p, all_players = all_players)
}

fit_prior_informed_rapm <- function(poss_df, prior_df, lambda = RAPM_BLEND_LAMBDA) {
  prior_pids <- as.character(prior_df$player_id)
  if (nrow(poss_df) == 0L) {
    out <- data.frame(
      player_id = prior_pids,
      orapm = as.numeric(prior_df$orapm),
      drapm = as.numeric(prior_df$drapm),
      stringsAsFactors = FALSE
    )
    out$orapm <- out$orapm - mean(out$orapm)
    out$drapm <- out$drapm - mean(out$drapm)
    out$total_rapm <- out$orapm + out$drapm
    check_rapm_blend_gauge(out$orapm, out$drapm)
    return(out)
  }

  p_cols <- c("off_player_1", "off_player_2", "off_player_3", "off_player_4", "off_player_5",
              "def_player_1", "def_player_2", "def_player_3", "def_player_4", "def_player_5")
  curr_pids <- unique(unlist(lapply(p_cols, function(c) as.character(poss_df[[c]]))))
  curr_pids <- curr_pids[!is.na(curr_pids) & curr_pids != ""]
  all_pids <- sort(unique(c(prior_pids, curr_pids)))

  mat <- build_rapm_matrices(poss_df, all_pids)
  n_p <- mat$n_players

  beta0 <- numeric(2L * n_p)
  m_idx <- match(all_pids, prior_pids)
  has_prior <- !is.na(m_idx)
  beta0[has_prior] <- as.numeric(prior_df$orapm[m_idx[has_prior]]) / 100
  beta0[n_p + which(has_prior)] <- -as.numeric(prior_df$drapm[m_idx[has_prior]]) / 100

  league_ppp <- mean(mat$y)
  y_centered <- mat$y - league_ppp
  y_adj <- y_centered - as.numeric(mat$X %*% beta0)

  XtX <- Matrix::crossprod(mat$X)
  Matrix::diag(XtX) <- Matrix::diag(XtX) + lambda
  Xty <- Matrix::crossprod(mat$X, y_adj)
  delta <- as.numeric(Matrix::solve(XtX, Xty))
  beta <- beta0 + delta

  orapm <- beta[seq_len(n_p)] * 100
  drapm <- -beta[(n_p + 1L):(2L * n_p)] * 100
  orapm <- orapm - mean(orapm)
  drapm <- drapm - mean(drapm)
  check_rapm_blend_gauge(orapm, drapm)

  data.frame(
    player_id = all_pids,
    orapm = orapm,
    drapm = drapm,
    total_rapm = orapm + drapm,
    stringsAsFactors = FALSE
  )
}

fit_season_share_rapm <- function(poss_df, prior_df, lambda = RAPM_BLEND_LAMBDA, total_season_games = 1230L) {
  prior_pids <- as.character(prior_df$player_id)
  if (nrow(poss_df) == 0L) {
    out <- data.frame(
      player_id = prior_pids,
      orapm = as.numeric(prior_df$orapm),
      drapm = as.numeric(prior_df$drapm),
      stringsAsFactors = FALSE
    )
    out$orapm <- out$orapm - mean(out$orapm)
    out$drapm <- out$drapm - mean(out$drapm)
    out$total_rapm <- out$orapm + out$drapm
    check_rapm_blend_gauge(out$orapm, out$drapm)
    return(out)
  }

  p_cols <- c("off_player_1", "off_player_2", "off_player_3", "off_player_4", "off_player_5",
              "def_player_1", "def_player_2", "def_player_3", "def_player_4", "def_player_5")
  curr_pids <- unique(unlist(lapply(p_cols, function(c) as.character(poss_df[[c]]))))
  curr_pids <- curr_pids[!is.na(curr_pids) & curr_pids != ""]
  all_pids <- sort(unique(c(prior_pids, curr_pids)))

  mat <- build_rapm_matrices(poss_df, all_pids)
  n_p <- mat$n_players

  league_ppp <- mean(mat$y)
  y_centered <- mat$y - league_ppp

  XtX <- Matrix::crossprod(mat$X)
  Matrix::diag(XtX) <- Matrix::diag(XtX) + lambda
  Xty <- Matrix::crossprod(mat$X, y_centered)
  beta <- as.numeric(Matrix::solve(XtX, Xty))

  curr_o <- beta[seq_len(n_p)] * 100
  curr_d <- -beta[(n_p + 1L):(2L * n_p)] * 100
  curr_o <- curr_o - mean(curr_o)
  curr_d <- curr_d - mean(curr_d)

  n_games <- length(unique(poss_df$game_id))
  s <- min(1, n_games / total_season_games)

  m_idx <- match(all_pids, prior_pids)
  prior_o <- numeric(n_p)
  prior_d <- numeric(n_p)
  has_prior <- !is.na(m_idx)
  prior_o[has_prior] <- as.numeric(prior_df$orapm[m_idx[has_prior]])
  prior_d[has_prior] <- as.numeric(prior_df$drapm[m_idx[has_prior]])

  orapm <- s * curr_o + (1 - s) * prior_o
  drapm <- s * curr_d + (1 - s) * prior_d
  orapm <- orapm - mean(orapm)
  drapm <- drapm - mean(drapm)
  check_rapm_blend_gauge(orapm, drapm)

  data.frame(
    player_id = all_pids,
    orapm = orapm,
    drapm = drapm,
    total_rapm = orapm + drapm,
    stringsAsFactors = FALSE
  )
}

score_predictions <- function(p, y, eps = RAPM_BLEND_EPS_P) {
  p_clip <- pmin(pmax(p, eps), 1 - eps)
  ll <- -mean(y * log(p_clip) + (1 - y) * log(1 - p_clip))
  br <- mean((p - y)^2)
  acc <- mean((p >= 0.5) == (y == 1))
  list(log_loss = ll, brier = br, accuracy = acc, n = length(y), correct = sum((p >= 0.5) == (y == 1)))
}

block_bootstrap_diff <- function(diff_vec, block_ids, n_boot = 2000L, seed = RAPM_BLEND_SEED) {
  set.seed(seed)
  u_blocks <- unique(block_ids)
  n_b <- length(u_blocks)
  idx_by_b <- split(seq_along(diff_vec), block_ids)
  boots <- numeric(n_boot)
  for (b in seq_len(n_boot)) {
    samp_b <- sample(u_blocks, size = n_b, replace = TRUE)
    rows <- unlist(idx_by_b[samp_b], use.names = FALSE)
    boots[b] <- mean(diff_vec[rows])
  }
  list(
    mean = mean(diff_vec),
    lo = unname(stats::quantile(boots, 0.025)),
    hi = unname(stats::quantile(boots, 0.975)),
    n_blocks = n_b
  )
}
