# ==============================================================================
# tools/team_reliability_study.R - Split-half reliability of MLB team measures
# (front-office#479, stat-study v1.2 section 5)
#
# Research only; writes docs/research/team_reliability_study_results.json.
# The companion write-up docs/research/team_reliability_study.md is maintained
# alongside it from those results.
#
# Usage: Rscript --no-init-file tools/team_reliability_study.R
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
  if (!requireNamespace("baseballr", quietly = TRUE)) stop("tools/team_reliability_study.R needs the baseballr package (research tool, run by hand).")
  library(jsonlite)
})

source(file.path(STUDY_ROOT, "R", "standard_scores.R"))

SEED <- 479L
set.seed(SEED)
N_BOOT <- as.integer(Sys.getenv("TRS_N_BOOT", "1000"))
ALL_SEASONS <- 2017:2026
DROP_SEASONS <- 2020L
MAIN_SEASONS <- setdiff(ALL_SEASONS, DROP_SEASONS)
GRID_N <- c(10L, 15L, 20L, 30L, 40L, 50L, 60L, 70L, 80L)
MIN_UNITS <- 30L
PYTHAG_EXP <- 1.83

dir.create("cache", showWarnings = FALSE, recursive = TRUE)

load_regular_panel <- function(seasons) {
  rows_list <- list()
  for (s in seasons) {
    cpath <- file.path("cache", sprintf("trs_sched_%d.rds", s))
    sch <- if (file.exists(cpath)) {
      readRDS(cpath)
    } else {
      cat(sprintf("Fetching %d MLB schedule...\n", s))
      raw <- as.data.frame(baseballr::mlb_schedule(season = s, level_ids = 1))
      sub <- raw[raw$game_type == "R" & !is.na(raw$teams_home_score) & !is.na(raw$teams_away_score), , drop = FALSE]
      keep <- intersect(c("game_pk", "game_date", "season",
                          "teams_home_team_id", "teams_home_score",
                          "teams_away_team_id", "teams_away_score"), names(sub))
      sub <- sub[, keep, drop = FALSE]
      saveRDS(sub, cpath)
      sub
    }
    h <- data.frame(
      season = as.integer(s),
      game_id = as.character(sch$game_pk),
      game_date = as.Date(substr(as.character(sch$game_date), 1, 10)),
      team_id = as.character(sch$teams_home_team_id),
      rs = as.numeric(sch$teams_home_score),
      ra = as.numeric(sch$teams_away_score),
      stringsAsFactors = FALSE
    )
    a <- data.frame(
      season = as.integer(s),
      game_id = as.character(sch$game_pk),
      game_date = as.Date(substr(as.character(sch$game_date), 1, 10)),
      team_id = as.character(sch$teams_away_team_id),
      rs = as.numeric(sch$teams_away_score),
      ra = as.numeric(sch$teams_home_score),
      stringsAsFactors = FALSE
    )
    g <- rbind(h, a)
    g <- g[!duplicated(paste(g$game_id, g$team_id)), , drop = FALSE]
    rows_list[[as.character(s)]] <- g
  }
  panel <- do.call(rbind, rows_list)
  rownames(panel) <- NULL
  panel
}

compute_half_stat <- function(df, stat) {
  rs <- sum(df$rs); ra <- sum(df$ra)
  w <- mean(df$rs > df$ra)
  pyth <- if ((rs + ra) > 0) rs^PYTHAG_EXP / (rs^PYTHAG_EXP + ra^PYTHAG_EXP) else NA_real_
  switch(stat,
    run_differential = rs - ra,
    pythag_win_pct   = pyth,
    win_pct          = w,
    luck_wins        = (w - pyth) * nrow(df)
  )
}

run_split_half <- function(panel, stats = c("run_differential", "pythag_win_pct", "win_pct", "luck_wins"),
                           grid_n = GRID_N, n_boot = N_BOOT) {
  panel <- panel[order(panel$season, panel$team_id, panel$game_date, panel$game_id), , drop = FALSE]
  panel$unit_id <- paste(panel$season, panel$team_id, sep = "_")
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
        if (nrow(h$all) > n + 10L) {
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
      r_at_80 = { idx <- which(curve_df$n_per_half == 80L); if (length(idx)) curve_df$split_half_r[idx[1]] else NA_real_ }
    )
  }
  list(curves = out_curves, summary = out_summary, n_units_total = length(halves))
}

main_panel <- load_regular_panel(MAIN_SEASONS)
cat(sprintf("Loaded %d MLB team-game rows across %d seasons.\n", nrow(main_panel), length(MAIN_SEASONS)))
res_main <- run_split_half(main_panel)

sens_panel <- load_regular_panel(ALL_SEASONS)
res_sens <- run_split_half(sens_panel)

for (st in names(res_main$summary)) {
  s <- res_main$summary[[st]]
  cat(sprintf("%-18s verdict=%-11s min_rank=%s min_early=%s r@80=%.4f max_r=%.4f\n",
              st, s$verdict,
              ifelse(is.na(s$min_games_rank), "NA", s$min_games_rank),
              ifelse(is.na(s$min_games_early_read), "NA", s$min_games_early_read),
              s$r_at_80, s$max_split_half_r))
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
    main_team_games = nrow(main_panel),
    main_team_seasons = res_main$n_units_total,
    sens_team_seasons = res_sens$n_units_total
  ),
  results = res_main$summary,
  curves = res_main$curves,
  sensitivity_with_2020 = res_sens$summary
)
write_json(out_json, file.path(STUDY_ROOT, "docs", "research", "team_reliability_study_results.json"),
           pretty = TRUE, auto_unbox = TRUE, digits = 4, na = "null")
cat("Wrote docs/research/team_reliability_study_results.json\n")
