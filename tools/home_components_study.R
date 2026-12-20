# ==============================================================================
# tools/home_components_study.R - which parts of the game make up the NBA home
# advantage, and did any of them change between older and later seasons? (NBA_analytics#568;
# skill stat-study v1.2)
#
# Research only: nothing feeds the pipeline or the site. Reads play-by-play and
# the team box-score cache read-only; writes cache/hc/ (gitignored) and
# docs/research/home_components_*.
#
# Seasons and game checks are those of #559 (qf_team_games(), R/q13_forecast.R):
# the 13 usable #556 fit seasons, 2024-25 and 2025-26, and 2026-27 shown but not
# fitted. 2020-21 (limited crowds) is reported apart and left out of the trend fits.
#
# Seed 568 (issue number).
# Usage: Rscript tools/home_components_study.R
#   HC_N_BOOT        bootstrap resamples (default 1000; smaller for a smoke run)
#   HC_PRIMARY       the primary NBA checkout, read-only (default ../../NBA Analytics, as seen
#                    from a worktree under the workspace's .nba-worktrees/)
#   HC_PBP_DIR       pbp_<season>.rds from #556 (default <primary>/.nba-worktrees/fourth-quarter-556/cache/q4)
#   HC_SHARED_CACHE  project cache for 2025-26 and 2026-27 (default <primary>/cache)
#   HC_BOX           team box-score cache (default <primary>/box_scores_cache.rds)
# Completed-season play-by-play files must match the md5s in
# docs/research/home_components_inputs.json; the script stops otherwise.
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/live_possession.R")
source("R/fourth_quarter.R")
source("R/q13_forecast.R")
source("R/home_components.R")

SEED <- 568L
N_BOOT <- as.integer(Sys.getenv("HC_N_BOOT", "1000"))
PRIMARY <- Sys.getenv("HC_PRIMARY", file.path("..", "..", "NBA Analytics"))
PBP_DIR <- Sys.getenv("HC_PBP_DIR", file.path(PRIMARY, ".nba-worktrees", "fourth-quarter-556", "cache", "q4"))
SHARED <- Sys.getenv("HC_SHARED_CACHE", file.path(PRIMARY, "cache"))
BOX_PATH <- Sys.getenv("HC_BOX", file.path(PRIMARY, "box_scores_cache.rds"))
OWN <- file.path("cache", "hc")
OUT <- file.path("docs", "research")
dir.create(OWN, recursive = TRUE, showWarnings = FALSE)
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
t_start <- Sys.time()
# tracked files clean when the run starts (outputs it rewrites are tracked, so checked here, not at the end)
TREE_CLEAN_AT_START <- length(system("git status --porcelain --untracked-files=no", intern = TRUE)) == 0
shown <- function(p) sub(PRIMARY, "<primary>", p, fixed = TRUE)   # no machine paths in outputs
INPUT_MD5 <- fromJSON(file.path(OUT, "home_components_inputs.json"), simplifyVector = TRUE)$pbp_md5

Q4_RULES <- fromJSON(file.path(OUT, "fourth_quarter_rules.json"), simplifyVector = TRUE)
OLD <- as.integer(Q4_RULES$seasons$usable_fit)          # the 13 older seasons of #559
RECENT <- c(2025L, 2026L)
CURRENT <- 2027L
CROWDS <- 2021L                                         # limited crowds, reported apart
COMPLETED <- c(OLD, RECENT)
TREND <- setdiff(COMPLETED, CROWDS)
if (length(OLD) != 13 || 2020L %in% COMPLETED) stop("unexpected season list from fourth_quarter_rules.json")
EARLY <- setdiff(OLD, CROWDS)                           # "before": older seasons less 2020-21
LATE <- RECENT                                          # "after": the two recent completed seasons
PARTS_S <- c("three_attempts", "three_accuracy", "two_attempts", "two_accuracy", "ft_attempts", "ft_accuracy", "scoring_residual")
PARTS_P <- c("pace", "turnovers", "offensive_rebounds", "shot_making", "possession_residual")
KS <- c("pts", "poss", HC_COUNTS)

pbp_path <- function(s) if (s %in% c(2026L, 2027L)) file.path(SHARED, sprintf("nba_pbp_%d.rds", s)) else
  file.path(PBP_DIR, sprintf("pbp_%d.rds", s))

# event types matched by each rule, per season (comparability check)
type_counts <- function(r, f) {
  out <- list()
  for (k in c("fg3a", "fta", "tov", "orb", "pf")) {
    tt <- table(r$type_text[f[[k]]])
    out[[k]] <- as.list(tt[order(-tt)])
  }
  out
}

season_data <- function(s) {
  f_cache <- file.path(OWN, sprintf("season_%d.rds", s))
  if (file.exists(f_cache) && s != CURRENT) return(readRDS(f_cache))
  p <- pbp_path(s)
  if (!file.exists(p)) stop("missing play-by-play file ", p, "; this script does not download")
  md5 <- unname(tools::md5sum(p))
  want <- INPUT_MD5[[as.character(s)]]
  if (s != CURRENT && (is.null(want) || !identical(want, md5)))
    stop(s, ": play-by-play md5 ", md5, " differs from the recorded ", if (is.null(want)) "(none)" else want)
  raw <- readRDS(p)
  miss <- setdiff(c("text", "athlete_id_1"), names(raw))
  if (length(miss)) stop(s, ": play-by-play lacks ", paste(miss, collapse = ", "))
  absent <- setdiff(c("shot_distance", "points_attempted"), names(raw))
  for (cl in absent) raw[[cl]] <- NA_real_
  q <- qf_team_games(raw, QF_GARBAGE_RULE, tag = sprintf("HC %d", s))
  tg <- q$tg[q$tg$season_type == 2L, ]
  keep <- unique(tg$game_id)
  # the same rows qf_team_games() used: play order, exact duplicates dropped, failed games out
  d <- as.data.frame(raw); rm(raw)
  d <- pbp_apply_play_order(d, tag = sprintf("HC %d", s))
  for (cl in c("game_id", "team_id", "home_team_id", "away_team_id")) d[[cl]] <- .pbp_as_character(d[[cl]])
  d$type_text <- as.character(d$type_text); d$type_text[is.na(d$type_text)] <- ""
  d <- d[!duplicated(d[, QF_NEED]), , drop = FALSE]
  d <- d[d$game_id %in% keep, , drop = FALSE]
  d$period_number <- as.integer(d$period_number)
  d$side <- ifelse(!is.na(d$team_id) & d$team_id == d$home_team_id, "home",
                   ifelse(!is.na(d$team_id) & d$team_id == d$away_team_id, "away", NA_character_))
  reg <- hc_game_counts(d, 4L)
  full <- hc_game_counts(d, Inf)
  h <- tg[tg$home, ]; a <- tg[!tg$home, ]
  a <- a[match(h$game_id, a$game_id), ]
  G <- data.frame(season = s, game_id = h$game_id, game_date = h$game_date, home = h$team, away = a$team,
                  final_home = h$final_for, final_away = h$final_against, periods = h$periods,
                  home_pts = h$off_pts_q13 + h$off_pts_q4_all, away_pts = a$off_pts_q13 + a$off_pts_q4_all,
                  home_poss = h$off_poss_q13 + h$off_poss_q4_all, away_poss = a$off_poss_q13 + a$off_poss_q4_all,
                  stringsAsFactors = FALSE)
  G <- merge(G, reg, by = "game_id")
  G <- G[order(G$game_date, G$game_id), ]
  r <- d[d$period_number <= 4, ]
  fl <- hc_classify(r$type_text, r$text, r$shooting_play, r$scoring_play, r$score_value, r$shot_distance, r$athlete_id_1, r$points_attempted)
  ng <- length(keep)
  made3 <- fl$fg3m; miss3 <- fl$fg3a & !fl$fg3m
  fga_rows <- r$shooting_play %in% TRUE & !startsWith(r$type_text, "Free Throw")
  comp <- list(
    games = ng, columns_absent = absent,
    fga_with_points_attempted = sprintf("%d of %d", sum(fga_rows & !is.na(suppressWarnings(as.numeric(r$points_attempted)))), sum(fga_rows)),
    per_game = as.list(round(colSums(as.matrix(fl[, HC_COUNTS]) * 1) / ng, 3)),
    rows_no_side_on_counted_events = sum(is.na(r$side) & rowSums(as.matrix(fl[, HC_COUNTS])) > 0),
    made_threes_text_says_three = sprintf("%d of %d", sum(made3 & fl$three_text), sum(made3)),
    missed_threes_by_text = sum(miss3 & fl$three_text), missed_threes_by_distance_only = sum(miss3 & !fl$three_text),
    na_shot_distance_on_missed_fga = sum(is.na(suppressWarnings(as.numeric(r$shot_distance))) & r$shooting_play %in% TRUE &
                                           !(r$scoring_play %in% TRUE) & !startsWith(r$type_text, "Free Throw")),
    types = type_counts(r, fl))
  out <- list(G = G, full = full, checks = q$counts, comparability = comp, md5 = md5, source = shown(p))
  out$checks$bad_games <- NULL
  if (s != CURRENT) saveRDS(out, f_cache)
  out
}

SEASONS <- c(COMPLETED, CURRENT)
SD <- setNames(lapply(SEASONS, function(s) { message("season ", s); season_data(s) }), SEASONS)
ALLG <- do.call(rbind, lapply(SD, `[[`, "G"))
if (any(ALLG$final_home == ALLG$final_away)) stop("tied final score")

# ---- per-season parts with two bootstraps ---------------------------------------------
set.seed(SEED)
q95 <- function(x) unname(quantile(x, c(.025, .975), na.rm = TRUE))
BOOTS <- list(game = list(), date = list(), team = list())
BLOCKS <- c("game", "date", "team")
season_rows <- lapply(SEASONS, function(s) {
  G <- SD[[as.character(s)]]$G
  pt <- hc_point(G)
  bg <- hc_boot(G, G$game_id, N_BOOT)
  bd <- hc_boot(G, G$game_date, N_BOOT)
  bt <- hc_boot(G, G$home, N_BOOT)            # home team-season: all of one team's home games
  BOOTS$game[[as.character(s)]] <<- bg; BOOTS$date[[as.character(s)]] <<- bd; BOOTS$team[[as.character(s)]] <<- bt
  fm <- G$final_home - G$final_away
  hw <- G$final_home > G$final_away
  wb <- replicate(N_BOOT, { i <- sample.int(nrow(G), replace = TRUE); c(mean(hw[i]), mean(fm[i])) })
  per <- lapply(names(pt), function(k) list(est = pt[[k]], game_ci = q95(bg[, k]), date_ci = q95(bd[, k]),
                                            team_ci = q95(bt[, k]), game_se = sd(bg[, k]), date_se = sd(bd[, k]),
                                            team_se = sd(bt[, k])))
  names(per) <- names(pt)
  lev <- lapply(KS, function(k) c(home = mean(G[[paste0("home_", k)]]), road = mean(G[[paste0("away_", k)]])))
  names(lev) <- KS
  list(season = s, games = nrow(G), blocks = list(game = nrow(G), date = length(unique(G$game_date)),
                                                  team = length(unique(G$home))), home_wins = sum(hw), home_win_share = mean(hw), home_win_ci = q95(wb[1, ]),
       full_game_margin = mean(fm), full_game_margin_ci = q95(wb[2, ]), overtime_games = sum(G$periods > 4),
       regulation_margin_minus_full = mean(G$home_pts - G$away_pts) - mean(fm),
       parts = per, per_game_levels = lev,
       totals = as.list(colSums(G[, c(paste0("home_", KS), paste0("away_", KS))])))
})
names(season_rows) <- SEASONS

# ---- fourth block, added after the first results (rules: home_components_rules_amendment1.md) ----
# Unit: one team-season holding that team's home AND road games, so each game sits in two blocks
# and team strength cancels. Drawn after every earlier draw, so earlier results are unchanged.
BOOTS$pair <- list()
for (s in SEASONS) {
  G <- SD[[as.character(s)]]$G
  bp <- hc_boot_pair(G, G$home, G$away, N_BOOT)
  BOOTS$pair[[as.character(s)]] <- bp
  for (k in names(season_rows[[as.character(s)]]$parts)) {
    season_rows[[as.character(s)]]$parts[[k]]$pair_ci <- q95(bp[, k])
    season_rows[[as.character(s)]]$parts[[k]]$pair_se <- sd(bp[, k])
  }
  season_rows[[as.character(s)]]$blocks$pair <- length(unique(c(G$home, G$away)))
}
BLOCKS <- c("game", "date", "team", "pair")
VERDICT_BLOCKS <- c("game", "date", "pair")   # home-only "team" block includes team-strength variation
get_est <- function(k) sapply(season_rows, function(r) r$parts[[k]]$est)
get_se <- function(k) sapply(season_rows, function(r) max(r$parts[[k]]$game_se, r$parts[[k]]$date_se))   # trend weights, as in the first run

# ---- before and after: which parts shrank --------------------------------------------
# season means of each part, early (older seasons less 2020-21) and late (2024-25, 2025-26);
# seasons are independent, so a resample draws one bootstrap replicate per season.
ALL_PARTS <- c("margin", PARTS_S, PARTS_P, "fouls_diff", "poss_mean")
chg <- lapply(ALL_PARTS, function(k) {
  e <- mean(sapply(as.character(EARLY), function(s) season_rows[[s]]$parts[[k]]$est))
  l <- mean(sapply(as.character(LATE), function(s) season_rows[[s]]$parts[[k]]$est))
  ci <- lapply(BLOCKS, function(b) {
    rep_e <- rowMeans(sapply(as.character(EARLY), function(s) BOOTS[[b]][[s]][, k]))
    rep_l <- rowMeans(sapply(as.character(LATE), function(s) BOOTS[[b]][[s]][, k]))
    list(early = q95(rep_e), late = q95(rep_l), change = q95(rep_l - rep_e))
  })
  names(ci) <- BLOCKS
  cc <- lapply(ci, `[[`, "change")
  v <- hc_verdict(cc[VERDICT_BLOCKS])
  c21 <- season_rows[["2021"]]$parts[[k]]; c27 <- season_rows[[as.character(CURRENT)]]$parts[[k]]
  list(part = k, early = e, early_ci = ci$game$early, late = l, late_ci = ci$game$late,
       change = l - e, change_ci = ci$game$change, change_ci_by_block = cc,
       verdict = v$words, detectable = v$detectable,
       season_2020_21 = c21$est, season_2020_21_ci = c21$game_ci,
       season_2026_27_so_far = c27$est, season_2026_27_ci = c27$game_ci)
})
names(chg) <- ALL_PARTS
sum_check <- c(scoring = sum(sapply(PARTS_S, function(k) chg[[k]]$change)) - chg$margin$change,
               possession = sum(sapply(PARTS_P, function(k) chg[[k]]$change)) - chg$margin$change)

# ---- second derivation of the before/after parts ----------------------------------------
# From season totals (G column sums) with the shot formulas written out here, not
# hc_components(); shares only the loader and the game checks.
second_parts <- local({
  one <- function(s) {
    t <- season_rows[[as.character(s)]]$totals; n <- season_rows[[as.character(s)]]$games
    f <- function(side, k) t[[paste0(side, "_", k)]] / n
    acc3 <- function(sd) f(sd, "fg3m") / f(sd, "fg3a"); acc2 <- function(sd) f(sd, "fg2m") / f(sd, "fg2a")
    accf <- function(sd) f(sd, "ftm") / f(sd, "fta")
    c(margin = f("home", "pts") - f("away", "pts"),
      three_attempts = 3 * (f("home", "fg3a") - f("away", "fg3a")) * (acc3("home") + acc3("away")) / 2,
      two_attempts = 2 * (f("home", "fg2a") - f("away", "fg2a")) * (acc2("home") + acc2("away")) / 2,
      two_accuracy = 2 * (acc2("home") - acc2("away")) * (f("home", "fg2a") + f("away", "fg2a")) / 2,
      ft_attempts = (f("home", "fta") - f("away", "fta")) * (accf("home") + accf("away")) / 2,
      offensive_rebounds = (f("home", "orb") - f("away", "orb")) *
        (f("home", "pts") / (f("home", "fg3a") + f("home", "fg2a") + 0.44 * f("home", "fta")) +
         f("away", "pts") / (f("away", "fg3a") + f("away", "fg2a") + 0.44 * f("away", "fta"))) / 2)
  }
  e <- rowMeans(sapply(EARLY, one)); l <- rowMeans(sapply(LATE, one))
  lapply(names(e), function(k) list(part = k, change_second = l[[k]] - e[[k]], change_first = chg[[k]]$change,
                                    gap = l[[k]] - e[[k]] - chg[[k]]$change))
})

# ---- trend against step ---------------------------------------------------------------
TS_PARTS <- c("margin", PARTS_S, PARTS_P, "fouls_diff")
tsx <- TREND
trend <- lapply(TS_PARTS, function(k) {
  y <- get_est(k)[as.character(tsx)]; se <- get_se(k)[as.character(tsx)]
  ts <- hc_trend_step(tsx, y, se)
  # sampling uncertainty: refit on one bootstrap replicate per season
  by <- lapply(BLOCKS, function(b) {
    R <- sapply(as.character(tsx), function(s) BOOTS[[b]][[s]][, k])
    fits <- t(apply(R, 1, function(yy) { f <- hc_trend_step(tsx, yy, se, loo = FALSE); c(f$slope_per_season, f$step_size, f$step_cut) }))
    list(slope_ci = q95(fits[, 1]), step_size_ci = q95(fits[, 2]), step_cut_choices = as.list(table(fits[, 3])))
  })
  names(by) <- BLOCKS
  sv <- hc_verdict(lapply(by, `[[`, "slope_ci")[VERDICT_BLOCKS], digits = 3)
  lm_ <- ts$loo_mean_sq
  list(part = k, slope_per_season = ts$slope_per_season, slope_ci = by$game$slope_ci,
       slope_ci_by_block = lapply(by, `[[`, "slope_ci"), slope_verdict = sv$words, slope_detectable = sv$detectable,
       step_cut_season = ts$step_cut, step_size = ts$step_size, step_size_ci = by$game$step_size_ci,
       step_size_ci_by_block = lapply(by, `[[`, "step_size_ci"),
       step_cut_choices = by$game$step_cut_choices,
       lower_loo_error = if (lm_[["linear"]] < lm_[["step"]]) "linear" else "step",
       wss = c(constant = ts$constant_wss, linear = ts$linear_wss, step = ts$step_wss),
       loo_mean_sq_std_error = as.list(ts$loo_mean_sq),
       seasons = length(tsx))
})
names(trend) <- TS_PARTS

# what each model says 2026-27 would look like (displayed only; 2026-27 is not fitted)
proj <- local({
  k <- "margin"
  y <- get_est(k)[as.character(tsx)]; se <- get_se(k)[as.character(tsx)]
  w <- 1 / se^2; xc <- tsx - mean(tsx)
  l <- lm.wfit(cbind(1, xc), y, w)$coefficients
  st <- trend$margin
  after <- tsx >= st$step_cut_season
  list(linear_2026_27 = l[[1]] + l[[2]] * (CURRENT - mean(tsx)),
       step_2026_27 = sum(w[after] * y[after]) / sum(w[after]),
       observed_2026_27_so_far = season_rows[[as.character(CURRENT)]]$parts$margin$est,
       observed_ci = season_rows[[as.character(CURRENT)]]$parts$margin$game_ci,
       games_so_far = season_rows[[as.character(CURRENT)]]$games)
})

# ---- box-score cross-checks -------------------------------------------------------------
box <- readRDS(BOX_PATH)
box <- box[as.integer(box$season_type) == 2L, ]
box$game_id <- as.character(box$game_id)
bmap <- c(fg3a = "three_point_field_goals_attempted", fg3m = "three_point_field_goals_made",
          fga = "field_goals_attempted", fgm = "field_goals_made", fta = "free_throws_attempted",
          ftm = "free_throws_made", tov = "total_turnovers", orb = "offensive_rebounds", pf = "fouls", pts = "team_score")
box_side <- function(sd) {
  b <- box[box$team_home_away == sd, c("game_id", "season", unname(bmap))]
  names(b) <- c("game_id", "season", paste0(sd, "_", names(bmap)))
  b
}
BX <- merge(box_side("home"), box_side("away"), by = c("game_id", "season"))
FULL <- do.call(rbind, lapply(SEASONS, function(s) { f <- SD[[as.character(s)]]$full; f$season <- s
  g <- SD[[as.character(s)]]$G; f$final_home <- g$final_home[match(f$game_id, g$game_id)]
  f$final_away <- g$final_away[match(f$game_id, g$game_id)]; f }))
for (sd in c("home", "away")) {
  FULL[[paste0(sd, "_fga")]] <- FULL[[paste0(sd, "_fg3a")]] + FULL[[paste0(sd, "_fg2a")]]
  FULL[[paste0(sd, "_fgm")]] <- FULL[[paste0(sd, "_fg3m")]] + FULL[[paste0(sd, "_fg2m")]]
  FULL[[paste0(sd, "_pts")]] <- FULL[[paste0("final_", sd)]]
}
J <- merge(FULL, BX, by = c("game_id", "season"), suffixes = c("_pbp", "_box"))
box_seasons <- sort(unique(J$season))
agree <- lapply(names(bmap), function(k) {
  dd <- c(J[[paste0("home_", k, "_pbp")]] - J[[paste0("home_", k, "_box")]], J[[paste0("away_", k, "_pbp")]] - J[[paste0("away_", k, "_box")]])
  dd <- dd[!is.na(dd)]
  list(count = k, team_games = length(dd), exact = sum(dd == 0), exact_share = mean(dd == 0),
       mean_pbp_minus_box = mean(dd), within_2 = sum(abs(dd) <= 2))
})
names(agree) <- names(bmap)
by_season_3pa <- lapply(box_seasons, function(s) {
  j <- J[J$season == s, ]
  dd <- c(j$home_fg3a_pbp - j$home_fg3a_box, j$away_fg3a_pbp - j$away_fg3a_box)
  list(season = s, team_games = sum(!is.na(dd)), mean_pbp_minus_box = mean(dd, na.rm = TRUE),
       home_minus_road_pbp = mean(j$home_fg3a_pbp - j$away_fg3a_pbp), home_minus_road_box = mean(j$home_fg3a_box - j$away_fg3a_box, na.rm = TRUE))
})

# second derivation: home-minus-road per game from the box cache, a different source and code path
box_second <- lapply(box_seasons, function(s) {
  j <- BX[BX$season == s & BX$game_id %in% ALLG$game_id[ALLG$season == s], ]
  p <- season_rows[[as.character(s)]]
  d <- function(k) mean(j[[paste0("home_", k)]] - j[[paste0("away_", k)]], na.rm = TRUE)
  list(season = s, games_in_box = nrow(j), games_in_study = p$games,
       margin_box = d("pts"), margin_pbp_full_game = p$full_game_margin,
       fta_diff_box = d("fta"), fg3a_diff_box = d("fg3a"), tov_diff_box = d("tov"), orb_diff_box = d("orb"), pf_diff_box = d("pf"))
})

# seeded 30-game check: games drawn after the event rules were fixed, from seasons in the box
# cache, leaving out the 20 games of 2018-19 used to set the rules
set.seed(SEED)
EXPLORE <- head(sort(unique(ALLG$game_id[ALLG$season == 2019L])), 20)
pool <- J$game_id[!J$game_id %in% EXPLORE & J$season %in% setdiff(box_seasons, CURRENT)]
pick <- sort(sample(unique(pool), 30))
pick_cur <- sort(sample(unique(J$game_id[J$season == CURRENT]), 30))
pick <- c(pick, pick_cur)
H30 <- J[J$game_id %in% pick, ]
h30cols <- unlist(lapply(c("home", "away"), function(sd) unlist(lapply(names(bmap), function(k)
  c(paste0(sd, "_", k, "_pbp"), paste0(sd, "_", k, "_box"))))))
H30 <- H30[, c("season", "game_id", h30cols)]
write.csv(H30, file.path(OUT, "home_components_check30.csv"), row.names = FALSE)
h30 <- lapply(names(bmap), function(k) {
  dd <- c(H30[[paste0("home_", k, "_pbp")]] - H30[[paste0("home_", k, "_box")]], H30[[paste0("away_", k, "_pbp")]] - H30[[paste0("away_", k, "_box")]])
  cur <- rep(H30$season == CURRENT, 2)
  list(count = k, earlier_team_games = sum(!is.na(dd[!cur])), earlier_exact = sum(dd[!cur] == 0, na.rm = TRUE),
       current_team_games = sum(!is.na(dd[cur])), current_exact = sum(dd[cur] == 0, na.rm = TRUE),
       max_abs_diff = max(abs(dd), na.rm = TRUE))
})
names(h30) <- names(bmap)

# ---- team-season table (descriptive only; not ranked) ----------------------------------
TS <- do.call(rbind, lapply(COMPLETED, function(s) {
  G <- SD[[as.character(s)]]$G
  teams <- sort(unique(c(G$home, G$away)))
  do.call(rbind, lapply(teams, function(tm) {
    hg <- G[G$home == tm, ]; rg <- G[G$away == tm, ]
    net <- function(g, me, op, k) mean(g[[paste0(me, "_", k)]] - g[[paste0(op, "_", k)]])
    row <- data.frame(season = s, team = tm, home_games = nrow(hg), road_games = nrow(rg))
    for (k in c("pts", "fg3a", "fg3m", "fg2a", "fg2m", "fta", "tov", "orb", "pf"))
      row[[paste0(k, "_net_home_minus_road")]] <- net(hg, "home", "away", k) - net(rg, "away", "home", k)
    row
  }))
}))
write.csv(TS, file.path(OUT, "home_components_team_seasons.csv"), row.names = FALSE)

# ---- season table CSV -------------------------------------------------------------------
ST <- do.call(rbind, lapply(season_rows, function(r) {
  x <- data.frame(season = r$season, games = r$games, home_wins = r$home_wins, home_win_share = r$home_win_share,
                  full_game_margin = r$full_game_margin)
  for (k in c("margin", PARTS_S, PARTS_P, "fouls_diff", "poss_mean")) {
    x[[k]] <- r$parts[[k]]$est; x[[paste0(k, "_lo")]] <- r$parts[[k]]$game_ci[1]; x[[paste0(k, "_hi")]] <- r$parts[[k]]$game_ci[2]
  }
  x
}))
write.csv(ST, file.path(OUT, "home_components_seasons.csv"), row.names = FALSE)

# ---- values the write-up renders --------------------------------------------------------
lab <- function(s) sprintf("%d-%02d", s - 1L, s %% 100L)
first_seen <- function(type) {
  hit <- vapply(SEASONS, function(s) {
    pf <- SD[[as.character(s)]]$comparability$types
    any(vapply(pf, function(tb) type %in% names(tb), TRUE)) }, TRUE)
  if (any(hit)) lab(SEASONS[which(hit)[1]]) else "never"
}
ot <- sapply(season_rows[as.character(COMPLETED)], function(r) -r$regulation_margin_minus_full)
render <- list(early_labels = paste(lab(EARLY), collapse = ", "), late_labels = paste(lab(LATE), collapse = ", "),
               trend_labels = paste(lab(TREND), collapse = ", "),
               first_seen = list(personal_take_foul = first_seen("Personal Take Foul"),
                                 transition_take_foul = first_seen("Transition Take Foul"),
                                 heave_jump_shot = first_seen("Heave Jump Shot")),
               overtime_adds_min = min(ot), overtime_adds_max = max(ot),
               box_seasons_early = paste(lab(intersect(box_seasons, EARLY)), collapse = ", "),
               box_seasons_early_n = length(intersect(box_seasons, EARLY)),
               box_margin_max_gap = max(vapply(box_second, function(b) abs(b$margin_box - b$margin_pbp_full_game), 0)),
               older_win_share = sum(sapply(season_rows[as.character(OLD)], `[[`, "home_wins")) /
                 sum(sapply(season_rows[as.character(OLD)], `[[`, "games")),
               late_win_share = sum(sapply(season_rows[as.character(LATE)], `[[`, "home_wins")) /
                 sum(sapply(season_rows[as.character(LATE)], `[[`, "games")),
               second_parts_max_gap = max(vapply(second_parts, function(x) abs(x$gap), 0)),
               parts_moved = paste(sprintf("%s (%s)", names(Filter(function(x) x$verdict %in% c("shrank", "grew"), chg[c(PARTS_S, PARTS_P)])),
                                           vapply(Filter(function(x) x$verdict %in% c("shrank", "grew"), chg[c(PARTS_S, PARTS_P)]), `[[`, "", "verdict")),
                                   collapse = ", "),
               step_lower_loo = paste(names(Filter(function(t) t$lower_loo_error == "step", trend)), collapse = ", "),
               linear_lower_loo = paste(names(Filter(function(t) t$lower_loo_error == "linear", trend)), collapse = ", "),
               n_old = length(OLD), n_early = length(EARLY),
               check30_earlier = length(pick) - length(pick_cur), check30_current = length(pick_cur),
               hca_points_config = as.numeric(sub(".*<-\\s*([0-9.]+).*", "\\1",
                                                  grep("^HCA_POINTS\\s*<-", readLines("config.R", warn = FALSE), value = TRUE)[1])),
               # recorded facts from earlier sessions, not computed here
               prior_views_564 = 4L, first_run_time = "about 15:20")

wj <- function(x, path) write(toJSON(x, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), path)
res <- list(
  settings = list(issue = 568, seed = SEED, n_boot = N_BOOT, skill = "stat-study v1.2",
                  source_commit = system("git rev-parse HEAD", intern = TRUE),
                  tracked_files_clean_at_start = TREE_CLEAN_AT_START,
                  q13_forecast_blob = system("git rev-parse HEAD:R/q13_forecast.R", intern = TRUE),
                  seasons_completed = COMPLETED, trend_seasons = TREND, crowds_apart = CROWDS, in_progress = CURRENT,
                  early_seasons = EARLY, late_seasons = LATE, garbage_rule_for_game_checks = QF_GARBAGE_RULE,
                  blocks = list(game = "one game", date = "all games on one date", team = "one home team-season (all its home games); includes team-strength variation, not used for the verdict",
                                pair = "one team-season (its home and road games; each game in two blocks); added after first results"),
                  verdict_blocks = VERDICT_BLOCKS,
                  pbp_dir = shown(PBP_DIR), shared_cache = shown(SHARED), box = shown(BOX_PATH),
                  box_md5 = unname(tools::md5sum(BOX_PATH)),
                  runtime_minutes = round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1)),
  audit = list(data_checks = lapply(SD, function(x) c(x$checks, md5 = x$md5)),
               comparability = lapply(SD, `[[`, "comparability"),
               box_agreement_full_game = agree, box_3pa_by_season = by_season_3pa, check30 = h30,
               check30_games = pick, check30_note = "30 earlier-season games and 30 games of 2026-27", explore_games_excluded = EXPLORE,
               change_parts_sum_minus_margin = as.list(sum_check)),
  seasons = season_rows, change = chg, trend = trend, projection_2026_27 = proj,
  second_derivation_box = box_second, second_derivation_parts = second_parts, render = render)
wj(res, file.path(OUT, "home_components_study_results.json"))
message("done in ", res$settings$runtime_minutes, " min")
