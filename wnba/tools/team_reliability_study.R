# ==============================================================================
# tools/team_reliability_study.R - Split-half reliability of WNBA team measures
# (front-office#479, stat-study v1.2 section 5)
#
# Research only; writes docs/research/team_reliability_study_results.json.
# The companion write-up docs/research/team_reliability_study.md is maintained
# alongside it from those results.
# ==============================================================================

STUDY_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  start <- if (length(f)) dirname(normalizePath(f[1], winslash = "/", mustWork = FALSE)) else getwd()
  root <- start
  while (!file.exists(file.path(root, "config.R"))) {
    parent <- dirname(root)
    if (identical(parent, root)) stop("team_reliability_study.R: cannot find config.R")
    root <- parent
  }
  normalizePath(root, winslash = "/")
})
setwd(STUDY_ROOT)

suppressPackageStartupMessages({
  if (!requireNamespace("wehoop", quietly = TRUE)) stop("tools/team_reliability_study.R needs the wehoop package (research tool, run by hand).")
  library(jsonlite)
})

source(file.path(STUDY_ROOT, "config.R"))
source(file.path(STUDY_ROOT, "R", "standard_scores.R"))

SEED <- 479L
set.seed(SEED)
N_BOOT <- as.integer(Sys.getenv("TRS_N_BOOT", "1000"))
ALL_SEASONS <- 2019:2025
DROP_SEASONS <- 2020L
MAIN_SEASONS <- setdiff(ALL_SEASONS, DROP_SEASONS)
GRID_N <- c(2L, 4L, 6L, 8L, 10L, 12L, 15L, 18L, 20L)
MIN_UNITS <- 30L

load_regular_panel <- function(seasons) {
  tb <- wehoop::load_wnba_team_box(seasons = seasons)
  tb <- tb[tb$season_type == 2L, , drop = FALSE]
  # Keep standard WNBA teams (drop All-Star / exhibition teams if any)
  rows <- data.frame(
    game_id = as.character(tb$game_id),
    game_date = as.Date(tb$game_date),
    season = as.integer(tb$season),
    team = as.character(tb$team_abbreviation),
    opp = as.character(tb$opponent_team_abbreviation),
    pts = as.numeric(tb$team_score),
    opp_pts = as.numeric(tb$opponent_team_score),
    fga = as.numeric(tb$field_goals_attempted),
    oreb = as.numeric(tb$offensive_rebounds),
    tov = as.numeric(tb$total_turnovers),
    fta = as.numeric(tb$free_throws_attempted),
    stringsAsFactors = FALSE
  )
  rows <- rows[!is.na(rows$pts) & !is.na(rows$opp_pts) & !is.na(rows$fga), , drop = FALSE]
  # Drop exhibition/All-Star teams (teams with < 15 games in a season)
  counts <- table(paste(rows$season, rows$team))
  keep_keys <- names(counts[counts >= 15L])
  rows <- rows[paste(rows$season, rows$team) %in% keep_keys, , drop = FALSE]

  dup_n <- sum(duplicated(paste(rows$game_id, rows$team)))
  if (dup_n > 0L) rows <- rows[!duplicated(paste(rows$game_id, rows$team)), , drop = FALSE]

  both <- names(which(table(rows$game_id) == 2L))
  rows <- rows[rows$game_id %in% both, , drop = FALSE]
  rows$poss_team <- rows$fga - rows$oreb + rows$tov + 0.44 * rows$fta
  opp_df <- rows[, c("game_id", "team", "poss_team")]
  names(opp_df) <- c("game_id", "opp", "poss_opp")
  p <- merge(rows, opp_df, by = c("game_id", "opp"))
  p$poss <- (p$poss_team + p$poss_opp) / 2
  p <- p[!is.na(p$poss) & p$poss > 0, , drop = FALSE]
  list(panel = p, dup_dropped = dup_n)
}

compute_half_stat <- function(df, stat) {
  switch(stat,
    ortg = 100 * sum(df$pts) / sum(df$poss),
    drtg = 100 * sum(df$opp_pts) / sum(df$poss),
    net  = 100 * (sum(df$pts) - sum(df$opp_pts)) / sum(df$poss),
    pace = mean(df$poss)
  )
}

run_split_half <- function(panel, stats = c("ortg", "drtg", "net", "pace"),
                           grid_n = GRID_N, n_boot = N_BOOT) {
  panel <- panel[order(panel$season, panel$team, panel$game_date, panel$game_id), , drop = FALSE]
  panel$unit_id <- paste(panel$season, panel$team, sep = "_")
  units <- split(panel, panel$unit_id)

  halves <- lapply(units, function(u) {
    k <- seq_len(nrow(u))
    list(A = u[k %% 2L == 1L, , drop = FALSE],
         B = u[k %% 2L == 0L, , drop = FALSE],
         all = u)
  })

  out_curves <- list()
  out_summary <- list()

  for (st in stats) {
    rows <- list()
    mat_A <- matrix(NA_real_, nrow = length(halves), ncol = length(grid_n))
    mat_B <- matrix(NA_real_, nrow = length(halves), ncol = length(grid_n))
    for (i in seq_along(halves)) {
      h <- halves[[i]]
      for (j in seq_along(grid_n)) {
        n <- grid_n[j]
        if (nrow(h$A) >= n && nrow(h$B) >= n) {
          mat_A[i, j] <- compute_half_stat(h$A[1:n, , drop = FALSE], st)
          mat_B[i, j] <- compute_half_stat(h$B[1:n, , drop = FALSE], st)
        }
      }
    }

    for (j in seq_along(grid_n)) {
      n <- grid_n[j]
      ok <- !is.na(mat_A[, j]) & !is.na(mat_B[, j])
      nu <- sum(ok)
      if (nu < MIN_UNITS) next
      a <- mat_A[ok, j]; b <- mat_B[ok, j]
      r_obs <- suppressWarnings(cor(a, b))
      sb_obs <- if (is.na(r_obs) || (1 + r_obs) == 0) NA_real_ else 2 * r_obs / (1 + r_obs)

      ros_x <- numeric(0); ros_y <- numeric(0)
      for (h in halves) {
        if (nrow(h$all) > n + 3L) {
          ros_x <- c(ros_x, compute_half_stat(h$all[1:n, , drop = FALSE], st))
          ros_y <- c(ros_y, compute_half_stat(h$all[(n + 1L):nrow(h$all), , drop = FALSE], st))
        }
      }
      r_ros <- if (length(ros_x) >= MIN_UNITS) suppressWarnings(cor(ros_x, ros_y)) else NA_real_

      r_boot <- replicate(n_boot, {
        idx <- sample.int(nu, nu, replace = TRUE)
        suppressWarnings(cor(a[idx], b[idx]))
      })
      r_boot <- r_boot[is.finite(r_boot)]
      ci <- if (length(r_boot) >= 10L) as.numeric(quantile(r_boot, c(0.025, 0.975), names = FALSE)) else c(NA_real_, NA_real_)
      rows[[length(rows) + 1L]] <- list(
        n_per_half = n,
        n_units = nu,
        split_half_r = round(r_obs, 4),
        ci_low = round(ci[1], 4),
        ci_high = round(ci[2], 4),
        spearman_brown = round(sb_obs, 4),
        rest_of_season_r = round(r_ros, 4)
      )
    }

    curve_df <- do.call(rbind, lapply(rows, as.data.frame))
    first_cross <- function(bar) {
      idx <- which(curve_df$split_half_r >= bar)
      if (length(idx)) curve_df$n_per_half[idx[1]] else NA_integer_
    }
    n_rank <- first_cross(SS_BAR_RANKED)
    n_early <- first_cross(SS_BAR_EARLY_READ)
    max_r <- max(curve_df$split_half_r, na.rm = TRUE)
    verdict <- if (!is.na(n_rank)) "rank" else if (!is.na(n_early)) "early_read" else "do_not_rank"

    out_curves[[st]] <- rows
    out_summary[[st]] <- list(
      verdict = verdict,
      min_games_rank = n_rank,
      min_games_early_read = n_early,
      max_split_half_r = max_r,
      r_at_15 = { idx <- which(curve_df$n_per_half == 15L); if (length(idx)) curve_df$split_half_r[idx[1]] else NA_real_ }
    )
  }
  list(curves = out_curves, summary = out_summary, n_units_total = length(halves))
}

main_dat <- load_regular_panel(MAIN_SEASONS)
cat(sprintf("Loaded %d WNBA team-game rows (%d dup dropped) across %d seasons.\n",
            nrow(main_dat$panel), main_dat$dup_dropped, length(MAIN_SEASONS)))
res_main <- run_split_half(main_dat$panel)

sens_dat <- load_regular_panel(ALL_SEASONS)
res_sens <- run_split_half(sens_dat$panel)

for (st in names(res_main$summary)) {
  s <- res_main$summary[[st]]
  cat(sprintf("%-6s verdict=%-11s min_rank=%s min_early=%s r@15=%.4f max_r=%.4f\n",
              st, s$verdict,
              ifelse(is.na(s$min_games_rank), "NA", s$min_games_rank),
              ifelse(is.na(s$min_games_early_read), "NA", s$min_games_early_read),
              s$r_at_15, s$max_split_half_r))
}

dir.create(file.path(STUDY_ROOT, "docs", "research"), recursive = TRUE, showWarnings = FALSE)
out_json <- list(
  settings = list(
    skill = "stat-study v1.2",
    issue = 479L,
    seed = SEED,
    n_boot = N_BOOT,
    unit = "team-season",
    seasons_main = MAIN_SEASONS,
    seasons_dropped = DROP_SEASONS,
    seasons_sensitivity = ALL_SEASONS,
    bars = list(rank = SS_BAR_RANKED, early_read = SS_BAR_EARLY_READ)
  ),
  audit = list(
    main_team_games = nrow(main_dat$panel),
    main_team_seasons = res_main$n_units_total,
    dup_dropped = main_dat$dup_dropped,
    sens_team_seasons = res_sens$n_units_total
  ),
  results = res_main$summary,
  curves = res_main$curves,
  sensitivity_with_2020 = res_sens$summary
)
write_json(out_json, file.path(STUDY_ROOT, "docs", "research", "team_reliability_study_results.json"),
           pretty = TRUE, auto_unbox = TRUE, digits = 4, na = "null")
cat("Wrote docs/research/team_reliability_study_results.json\n")
