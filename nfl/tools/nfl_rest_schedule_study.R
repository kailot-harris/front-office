# Does a fitted rest, schedule and travel term improve the NFL forecast? (NFL_analytics#484)
# Research only. Reads the files listed in docs/research/nfl_rest_schedule_rules.json; downloads nothing.
# Run from the repo root: Rscript tools/nfl_rest_schedule_study.R <phase>
#   baseline  reproduce production's harness score
#   data      per-season schedule checks and the games the harness drops
#   fit       walk-forward weights and scores 2009-2025, Elo K refits, frozen 2026 weights
#   holdout   score 2026 once (refuses a second time)
suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})
phase <- commandArgs(trailingOnly = TRUE)
if (length(phase) != 1L || !phase %in% c("baseline", "data", "fit", "holdout")) stop("usage: Rscript tools/nfl_rest_schedule_study.R baseline|data|fit|holdout")

git <- function(...) system2("git", c(...), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("tracked files have uncommitted changes")
source_commit <- git("rev-parse", "HEAD")

source("config.R")
source("logging_utils.R")
.LOG_SCRIPT <- "tools/nfl_rest_schedule_study.R"
source("team_ratings_engine.R")
source("tools/backtest_common.R")
source("tools/ridge_massey_model.R")
source("tools/elo_model.R")
source("tools/forecast_engine.R")
source("R/nfl_rest_schedule.R")

rules <- read_json("docs/research/nfl_rest_schedule_rules.json")
nrs_check_data_files(rules)
if (NFL_MARGIN_SIGMA != rules$sigma || ELO_K_FACTOR != rules$elo_k) stop("config.R no longer matches the rules")

epa <- readRDS("cache/team_epa_metrics.rds") |> mutate(game_date = as.Date(game_date))
sch <- readRDS("cache/schedules_cache.rds") |> mutate(gameday = as.Date(gameday))
fatigue <- readRDS("cache/fatigue_metrics.rds")
harness <- readRDS("cache/model_comparison_pergame.rds")
summary_row <- readRDS("cache/model_comparison_backtest.rds")$comparison |>
  filter(candidate == rules$primary$reference)

DIR <- "docs/research"
NAME <- "nfl_rest_schedule"
path <- function(x) file.path(DIR, paste0(NAME, x))
save_json <- function(x, file) {
  write_json(x, file, auto_unbox = TRUE, digits = NA, pretty = TRUE, na = "null")
  cat("wrote", file, "\n")
}
n_boot <- as.integer(Sys.getenv("NRS_N_BOOT", rules$n_boot))   # smaller only for a timing run; recorded below
rules$n_boot <- n_boot
settings <- list(issue = rules$issue, seed = rules$seed, sigma = NFL_MARGIN_SIGMA, elo_k = ELO_K_FACTOR,
  n_boot = n_boot, level = 95, smallest_difference = rules$smallest_difference$brier)
audit <- list(source_commit = source_commit, skill_version = rules$skill_version, run_date = format(Sys.Date()),
  r_version = as.character(getRversion()))
stadiums <- nrs_stadiums()
features <- nrs_features(sch, stadiums)

if (phase == "baseline") {
  # Production first
  qb <- nrs_recover_qb_shift(harness, NFL_MARGIN_SIGMA, QB_INJURY_RATING_PENALTY_PTS)
  in_harness <- harness[harness$candidate == rules$primary$reference, ]
  games <- nrs_production_forecast(epa, sch[sch$season <= 2025, ], fatigue, qb, 2003:2025, ELO_K_FACTOR, NFL_MARGIN_SIGMA)

  same_games <- setequal(games$game_id, in_harness$game_id)
  theirs <- in_harness$home_win_prob[match(games$game_id, in_harness$game_id)]
  gap <- abs(games$prod_p - theirs)
  score <- function(d, p = d$prod_p) list(
    n = nrow(d), brier = mean(nrs_brier(p, d$home_win)), logloss = mean(nrs_logloss(p, d$home_win)),
    accuracy = mean((p > 0.5) == (d$home_win == 1))
  )
  ours <- score(games)
  pass <- same_games && nrow(games) == rules$baseline_pass$n_games &&
    abs(ours$brier - rules$baseline_pass$brier) <= rules$baseline_pass$tolerance &&
    abs(ours$logloss - rules$baseline_pass$logloss) <= rules$baseline_pass$tolerance

  games$game_type <- sch$game_type[match(games$game_id, sch$game_id)]
  no_tie <- games[games$home_margin != 0, ]
  main <- no_tie[no_tie$game_type == "REG" & no_tie$season %in% unlist(rules$test_seasons), ]
  out <- list(
    settings = list(issue = rules$issue, sigma = NFL_MARGIN_SIGMA, elo_k = ELO_K_FACTOR, qb_points = QB_INJURY_RATING_PENALTY_PTS),
    audit = list(source_commit = source_commit, skill_version = rules$skill_version),
    pass = pass, same_games = same_games,
    harness = as.list(summary_row[c("n_games", "brier", "logloss", "accuracy")]),
    reproduced = ours,
    per_game_gap = list(largest = max(gap), median = median(gap), over_one_point = sum(gap > 0.01)),
    qb_adjusted_games = sum(games$qb_shift != 0),
    ties = sum(games$home_margin == 0),
    without_ties = score(no_tie),
    main_population = score(main),
    main_population_seasons = length(unique(main$season)),
    postseason_2009_2025 = score(no_tie[no_tie$game_type != "REG" & no_tie$season >= 2009, ])
  )
  write_json(out, "docs/research/nfl_rest_schedule_baseline.json", auto_unbox = TRUE, digits = 8, pretty = TRUE)
  cat(toJSON(out, auto_unbox = TRUE, digits = 8, pretty = TRUE), "\n")
  if (!pass) stop("production's harness figure was not reproduced; the study stops here")
}

if (phase == "data") {
  in_harness <- harness$game_id[harness$candidate == rules$primary$reference]
  checks <- nrs_data_checks(sch, features, fatigue, in_harness)
  write.csv(checks, path("_data_checks.csv"), row.names = FALSE)
  done <- sch[!is.na(sch$home_score) & !is.na(sch$away_score) & sch$season %in% 2003:2025, ]
  gone <- done[!done$game_id %in% in_harness, ]
  rows <- rbind(data.frame(season = gone$season, club = gone$home_team), data.frame(season = gone$season, club = gone$away_team))
  tab <- as.data.frame.matrix(table(rows$season, factor(rows$club, names(NRS_FRANCHISE))))
  two <- gone$home_team %in% names(NRS_FRANCHISE) & gone$away_team %in% names(NRS_FRANCHISE)
  by_season <- data.frame(season = as.integer(rownames(tab)), tab, between_two_of_them = as.integer(tapply(two, gone$season, sum)),
    games = as.integer(table(gone$season)), regular = as.integer(tapply(gone$game_type == "REG", gone$season, sum)))
  write.csv(by_season, path("_dropped_games.csv"), row.names = FALSE)
  print(checks); print(by_season)
  cat("dropped", nrow(gone), "; without an old code", sum(!gone$home_team %in% names(NRS_FRANCHISE) & !gone$away_team %in% names(NRS_FRANCHISE)), "\n")
}

if (phase == "fit") {
  if (n_boot != 2000L) stop("the saved run needs 2,000 resamples")
  qb <- nrs_recover_qb_shift(harness, NFL_MARGIN_SIGMA, QB_INJURY_RATING_PENALTY_PTS)
  past <- sch[sch$season <= 2025, ]
  mapped <- nrs_map_codes(past)
  qb_all <- rbind(qb, data.frame(game_id = setdiff(past$game_id, qb$game_id), qb_shift = 0))
  forecast <- function(s, q) nrs_production_forecast(epa, s, fatigue, q, 2003:2025, ELO_K_FACTOR, NFL_MARGIN_SIGMA)
  d <- nrs_games_table(forecast(past, qb), features, fatigue)
  d_reloc <- nrs_games_table(forecast(mapped, qb_all), features, fatigue)

  scored <- function(g, type = "REG") g[g$home_margin != 0 & (g$game_type == "REG") == (type == "REG"), ]
  walk <- nrs_walk_forward(d, rules)
  walk_reloc <- nrs_walk_forward(d_reloc, rules)
  main <- scored(walk$games); reloc <- scored(walk_reloc$games)
  cands <- names(nrs_candidates(rules))
  production <- nrs_scores(main, main$prod_p)
  compare <- lapply(setNames(nm = cands), function(k) nrs_compare(main, reloc, paste0("p_", k), rules))
  primary <- compare[[rules$primary$candidate]]

  # Elo K without the old term: on 2003-2025 as production did, and on seasons before each test season.
  elo_games <- function(s) { s <- s[!is.na(s$home_score) & s$season >= MODERN_ERA_START_SEASON, ]; s[order(s$gameday, s$game_id), ] }
  eg <- elo_games(past); eg_reloc <- elo_games(mapped)
  quick <- nrs_elo_margin(eg, ELO_K_FACTOR)[match(d$game_id, eg$game_id)]
  if (max(abs(quick - d$elo_margin)) > 1e-9) stop("the quick Elo differs from run_elo_walkforward()")
  k_all <- nrs_fit_k(eg, NFL_MARGIN_SIGMA, 2026)
  k_before <- lapply(setNames(nm = unlist(rules$test_seasons)), function(s) nrs_fit_k(eg, NFL_MARGIN_SIGMA, s))
  with_k <- function(g, e, k) nrs_with_elo(g, nrs_elo_margin(e, k)[match(g$game_id, e$game_id)], NFL_MARGIN_SIGMA)
  by_season_k <- function(g, e) do.call(rbind, lapply(names(k_before), function(s) nrs_walk_forward(with_k(g, e, k_before[[s]]$k), rules, as.integer(s))$games))
  refit <- function(m, r) {
    m <- scored(m); r <- scored(r); stopifnot(identical(m$game_id, main$game_id))
    m$prod_p_k28 <- main$prod_p; r$prod_p_k28 <- reloc$prod_p[match(r$game_id, reloc$game_id)]
    list(production = nrs_scores(m, m$prod_p), primary = nrs_compare(m, r, paste0("p_", rules$primary$candidate), rules),
         production_against_k28 = nrs_compare(m, r, "prod_p", rules, reference = "prod_p_k28")[c("brier", "verdict", "detectable_brier")])
  }
  elo_k <- list(
    all_seasons = c(k_all, refit(nrs_walk_forward(with_k(d, eg, k_all$k), rules)$games, nrs_walk_forward(with_k(d_reloc, eg_reloc, k_all$k), rules)$games)),
    earlier_seasons = c(list(k = lapply(k_before, `[[`, "k")), refit(by_season_k(d, eg), by_season_k(d_reloc, eg_reloc)))
  )

  post <- scored(walk$games, "POST")
  short_rules <- rules; short_rules$checks <- list("all")
  postseason <- list(production = nrs_scores(post, post$prod_p),
    compare = lapply(setNames(nm = cands), function(k) nrs_compare(post, NULL, paste0("p_", k), short_rules)[c("brier", "logloss", "detectable_brier", "scores")]))

  weights <- do.call(rbind, lapply(names(walk$fits), function(s) do.call(rbind, lapply(names(walk$fits[[s]]), function(k) {
    f <- walk$fits[[s]][[k]]
    data.frame(test_season = as.integer(s), candidate = k, input = c("constant_not_applied", names(f$weights)), points = c(f$constant, unname(f$weights)),
      training_mean = c(NA, unname(f$center)), penalty = f$lambda)
  }))))
  write.csv(weights, path("_weights.csv"), row.names = FALSE)

  tenths <- function(p) nrs_tenths(p, main$home_win)
  by_season <- do.call(rbind, lapply(split(main, main$season), function(x) data.frame(season = x$season[1], games = nrow(x),
    production = mean(nrs_brier(x$prod_p, x$home_win)), primary = mean(nrs_brier(x$p_rest_schedule_travel, x$home_win)))))
  fit <- list(
    settings = settings, audit = audit,
    population = list(main = nrow(main), seasons = length(unique(main$season)), ties = sum(walk$games$home_margin == 0 & walk$games$game_type == "REG"),
      relocated = nrow(reloc), relocated_ties = sum(walk_reloc$games$home_margin == 0 & walk_reloc$games$game_type == "REG"),
      relocated_added = sum(!reloc$game_id %in% main$game_id), postseason = nrow(post),
      training_games = lapply(setNames(nm = c("2009", "2025")), function(s) sum(d$game_type == "REG" & d$season >= rules$train_start & d$season < as.integer(s)))),
    production = c(production, list(tenths = tenths(main$prod_p))),
    primary_tenths = tenths(main$p_rest_schedule_travel),
    primary_move = list(mean_points = mean(abs(main$adj_rest_schedule_travel)), largest_points = max(abs(main$adj_rest_schedule_travel)),
      rms_probability = sqrt(mean((main$p_rest_schedule_travel - main$prod_p)^2)), largest_probability = max(abs(main$p_rest_schedule_travel - main$prod_p))),
    decision = nrs_decision(primary, production$slope, rules),
    candidates_tried = length(cands), compare = compare, elo_k = elo_k, postseason = postseason, by_season = by_season
  )
  frozen <- nrs_freeze(d, rules)
  save_json(fit, path("_fit_results.json"))
  if (file.exists(path("_frozen.json"))) cat("frozen weights exist and are left alone\n") else save_json(frozen, path("_frozen.json"))
  num <- vapply(walk$games, is.double, TRUE) & names(walk$games) != "gameday"
  shown <- walk$games; shown[num] <- lapply(shown[num], signif, 12)
  write.csv(shown, path("_study_games.csv"), row.names = FALSE)
  inputs <- d; numd <- vapply(d, is.double, TRUE) & names(d) != "gameday"; inputs[numd] <- lapply(inputs[numd], signif, 12)
  write.csv(inputs[inputs$season >= rules$train_start, ], path("_games_all.csv"), row.names = FALSE)
  print(list(decision = fit$decision, production = production, verdicts = lapply(compare, function(x) x[c("verdict", "verdict_logloss")]),
    primary = primary$brier$all, primary_logloss = primary$logloss$all, detectable = primary$detectable_brier))
}

if (phase == "holdout") {
  log <- readRDS("cache/prediction_accuracy_log.rds")
  load_holdout <- function() {
    qb26 <- unique(as.data.frame(log[log$season == rules$holdout, c("game_id", "step_qb_adjustment")]))
    names(qb26)[2] <- "qb_shift"
    if (anyDuplicated(qb26$game_id) || anyNA(qb26$qb_shift)) stop("2026 log: no single quarterback adjustment per game")
    qb <- rbind(nrs_recover_qb_shift(harness, NFL_MARGIN_SIGMA, QB_INJURY_RATING_PENALTY_PTS), qb26)
    prod <- nrs_production_forecast(epa, sch, fatigue, qb, 2003:rules$holdout, ELO_K_FACTOR, NFL_MARGIN_SIGMA)
    h <- nrs_games_table(prod[prod$season == rules$holdout, ], features, fatigue)
    h[h$game_type == "REG", ]
  }
  score_holdout <- function(h) {
    ties <- sum(h$home_margin == 0)
    h <- nrs_score_frozen(h[h$home_margin != 0, ], read_json(path("_frozen.json")), rules)
    r <- rules; r$checks <- list("all")
    cands <- names(nrs_candidates(rules))
    out <- list(settings = settings, audit = audit, games = nrow(h), ties = ties, first = format(min(h$gameday)), last = format(max(h$gameday)),
      weeks = length(unique(h$week)), qb_adjusted = sum(h$qb_shift != 0), production = nrs_scores(h, h$prod_p),
      compare = lapply(setNames(nm = cands), function(k) nrs_compare(h, NULL, paste0("p_", k), r)))
    num <- vapply(h, is.double, TRUE) & names(h) != "gameday"; h[num] <- lapply(h[num], signif, 12)
    write.csv(h, path("_holdout_games.csv"), row.names = FALSE)
    save_json(out, path("_holdout_results.json"))
    cat("production brier", out$production$brier, " primary brier", out$compare$rest_schedule_travel$scores$brier, "\n")
    out
  }
  nrs_holdout_stage(NAME, DIR, load_holdout, score_holdout, trailer = "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>")
  cat("holdout stage finished; see", path("_holdout_run.log"), "\n")
}
