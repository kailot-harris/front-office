# ==============================================================================
# tools/team_reliability_study.R - Split-half reliability of NFL team measures
# (front-office#479, stat-study v1.2 section 5)
#
# Research only; writes docs/research/team_reliability_study_results.json.
# The companion write-up docs/research/team_reliability_study.md is maintained
# alongside it from those results.
#
# Usage:
#   Rscript tools/team_reliability_study.R
#   TRS_N_BOOT=200 Rscript tools/team_reliability_study.R   # smoke run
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
  if (!requireNamespace("nflreadr", quietly = TRUE)) stop("tools/team_reliability_study.R needs the nflreadr package (research tool, run by hand).")
  library(jsonlite)
})

source(file.path(STUDY_ROOT, "config.R"))
source(file.path(STUDY_ROOT, "R", "standard_scores.R"))

SEED <- 479L
set.seed(SEED)
N_BOOT <- as.integer(Sys.getenv("TRS_N_BOOT", "1000"))
SEASONS <- 2016:2025
GRID_N <- 2L:8L
MIN_UNITS <- 30L

dir.create("cache", showWarnings = FALSE, recursive = TRUE)
PBP_COLS <- c("season", "season_type", "week", "game_id", "posteam", "defteam",
              "play_type", "epa", "success", "home_team", "away_team",
              "home_score", "away_score")

load_team_game_panel <- function(seasons) {
  rows_list <- list()
  for (s in seasons) {
    cpath <- file.path("cache", sprintf("trs_pbp_%d.rds", s))
    p <- if (file.exists(cpath)) {
      readRDS(cpath)
    } else {
      cat(sprintf("Loading %d PBP...\n", s))
      raw <- as.data.frame(nflreadr::load_pbp(seasons = s))
      sub <- raw[raw$season_type == "REG", intersect(PBP_COLS, names(raw)), drop = FALSE]
      saveRDS(sub, cpath)
      sub
    }
    p <- p[p$season_type == "REG" & p$play_type %in% c("pass", "run") & !is.na(p$epa) & !is.na(p$posteam) & !is.na(p$defteam), , drop = FALSE]

    # Offense per team-game
    off <- aggregate(cbind(epa_sum = epa, succ_sum = success, plays = rep(1, nrow(p))) ~ season + week + game_id + posteam,
                     data = p, FUN = sum)
    names(off)[names(off) == "posteam"] <- "team"
    names(off)[names(off) %in% c("epa_sum", "succ_sum", "plays")] <- c("off_epa_sum", "off_succ_sum", "off_plays")

    # Defense per team-game
    def <- aggregate(cbind(epa_sum = epa, succ_sum = success, plays = rep(1, nrow(p))) ~ season + week + game_id + defteam,
                     data = p, FUN = sum)
    names(def)[names(def) == "defteam"] <- "team"
    names(def)[names(def) %in% c("epa_sum", "succ_sum", "plays")] <- c("def_epa_sum", "def_succ_sum", "def_plays")

    # Points per team-game from game scores
    gm <- unique(p[, c("season", "week", "game_id", "home_team", "away_team", "home_score", "away_score")])
    pts_h <- data.frame(season = gm$season, week = gm$week, game_id = gm$game_id,
                        team = gm$home_team, pf = gm$home_score, pa = gm$away_score, stringsAsFactors = FALSE)
    pts_a <- data.frame(season = gm$season, week = gm$week, game_id = gm$game_id,
                        team = gm$away_team, pf = gm$away_score, pa = gm$home_score, stringsAsFactors = FALSE)
    pts_df <- rbind(pts_h, pts_a)

    m <- merge(off, def, by = c("season", "week", "game_id", "team"))
    m <- merge(m, pts_df, by = c("season", "week", "game_id", "team"))
    rows_list[[as.character(s)]] <- m
  }
  panel <- do.call(rbind, rows_list)
  rownames(panel) <- NULL
  panel
}

compute_half_stat <- function(df, stat) {
  switch(stat,
    off_epa_per_play = sum(df$off_epa_sum) / sum(df$off_plays),
    def_epa_per_play = sum(df$def_epa_sum) / sum(df$def_plays),
    net_epa_per_play = (sum(df$off_epa_sum) / sum(df$off_plays)) - (sum(df$def_epa_sum) / sum(df$def_plays)),
    off_success_rate = 100 * sum(df$off_succ_sum) / sum(df$off_plays),
    def_success_rate = 100 * sum(df$def_succ_sum) / sum(df$def_plays),
    points_for       = mean(df$pf),
    points_against   = mean(df$pa),
    point_diff       = mean(df$pf - df$pa)
  )
}

run_split_half <- function(panel, stats, grid_n = GRID_N, n_boot = N_BOOT) {
  panel <- panel[order(panel$season, panel$team, panel$week, panel$game_id), , drop = FALSE]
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
        if (nrow(h$all) > n + 2L) {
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
      r_at_4 = { idx <- which(curve_df$n_per_half == 4L); if (length(idx)) curve_df$split_half_r[idx[1]] else NA_real_ },
      r_at_8 = { idx <- which(curve_df$n_per_half == 8L); if (length(idx)) curve_df$split_half_r[idx[1]] else NA_real_ }
    )
  }
  list(curves = out_curves, summary = out_summary, n_units_total = length(halves))
}

panel <- load_team_game_panel(SEASONS)
cat(sprintf("Loaded %d NFL regular-season team-game rows across %d seasons.\n", nrow(panel), length(SEASONS)))

stats <- c("off_epa_per_play", "def_epa_per_play", "net_epa_per_play",
           "off_success_rate", "def_success_rate",
           "points_for", "points_against", "point_diff")
res <- run_split_half(panel, stats)

for (st in names(res$summary)) {
  s <- res$summary[[st]]
  cat(sprintf("%-18s verdict=%-11s min_rank=%s min_early=%s r@4=%.4f r@8=%.4f\n",
              st, s$verdict,
              ifelse(is.na(s$min_games_rank), "NA", s$min_games_rank),
              ifelse(is.na(s$min_games_early_read), "NA", s$min_games_early_read),
              s$r_at_4, s$r_at_8))
}

dir.create(file.path(STUDY_ROOT, "docs", "research"), recursive = TRUE, showWarnings = FALSE)
out_json <- list(
  settings = list(
    skill = "stat-study v1.2",
    issue = 479L,
    seed = SEED,
    n_boot = N_BOOT,
    unit = "team-season",
    seasons = SEASONS,
    bars = list(rank = SS_BAR_RANKED, early_read = SS_BAR_EARLY_READ)
  ),
  audit = list(
    team_games = nrow(panel),
    team_seasons = res$n_units_total
  ),
  results = res$summary,
  curves = res$curves
)
write_json(out_json, file.path(STUDY_ROOT, "docs", "research", "team_reliability_study_results.json"),
           pretty = TRUE, auto_unbox = TRUE, digits = 4, na = "null")
cat("Wrote docs/research/team_reliability_study_results.json\n")
