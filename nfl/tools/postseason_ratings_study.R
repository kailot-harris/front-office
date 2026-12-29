# ==============================================================================
# tools/postseason_ratings_study.R - forecasts with and without playoff games in the ratings
# (NFL_analytics#517). Rules: docs/research/postseason_ratings_rules.md/.json. Research only.
#
# Run from the repo root on a clean tree, with the listed data files in PSR_DATA_DIR:
#   PSR_DATA_DIR=<folder> Rscript tools/postseason_ratings_study.R
# Never downloads: it stops when a listed file is missing or its md5 differs.
# PSR_N_BOOT may lower the resamples for a smoke run. PSR_BASELINE_ONLY=1 stops after the
# baseline check, before any score.
# PSR_EXPORT_DIR (optional) receives the inputs and B's ratings for tools/postseason_ratings_check.py.
# ==============================================================================
suppressPackageStartupMessages({library(dplyr); library(jsonlite)})
if (!file.exists("config.R")) stop("run from the repo root")
root <- normalizePath(".", winslash = "/")
source("R/neutral_home_term.R")
source("R/postseason_ratings.R")
source("R/atomic_write.R")
at <- function(f) file.path("docs/research", paste0("postseason_ratings_", f))
rules <- fromJSON(at("rules.json"), simplifyVector = TRUE)
git <- function(...) system2("git", c(...), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files; commit first")
own <- c("R/postseason_ratings.R", "tools/postseason_ratings_study.R")
if (!setequal(git("ls-files", own), own)) stop("the study's own code is not committed")
source_commit <- git("rev-parse", "HEAD")

data_dir <- Sys.getenv("PSR_DATA_DIR")
paths <- file.path(data_dir, rules$data_files$file)
if (!all(file.exists(paths))) stop("missing data files: ", paste(basename(paths)[!file.exists(paths)], collapse = ", "))
if (!identical(unname(tools::md5sum(paths)), rules$data_files$md5)) stop("a data file's md5 differs from the rules")
rd <- function(f) as.data.frame(readRDS(file.path(data_dir, f)))
epa <- rd("team_epa_metrics.rds"); epa$game_date <- as.Date(epa$game_date)
sch <- rd("schedules_cache.rds"); sch$gameday <- as.Date(sch$gameday)
fatigue <- rd("fatigue_metrics.rds")
n_boot <- as.integer(Sys.getenv("PSR_N_BOOT", rules$n_boot))
seed <- rules$seed
seasons <- 2003:2025
m <- nht_model_env(root)
if (seasons[1] != m$MODERN_ERA_START_SEASON + 1L) stop("the first scored season is not the one in the rules")

completed <- sch[!is.na(sch$home_score) & !is.na(sch$away_score) & sch$season %in% c(m$MODERN_ERA_START_SEASON, seasons), ]
starters <- m$get_qb_starter_table(c(m$MODERN_ERA_START_SEASON, seasons), completed, load_fn = function(season) rd(sprintf("depth_charts_%d.rds", season)))

# ---- 1. baseline check, before any score --------------------------------------------------------
cat("baseline\n")
A <- psr_forecasts(m, epa, sch, starters, seasons, PSR_VARIANTS["A"])$A
production <- nht_forecasts(m, epa, sch, fatigue, starters, seasons)
published <- read.csv("docs/research/neutral_home_term_study_games.csv")
published <- published[published$season <= max(seasons), ]
names(published)[names(published) == "p_new"] <- "p"
e <- arrange(epa, team, game_date, week)
roll_gap <- max(vapply(c("off_epa_per_play", "def_epa_per_play_allowed"), function(x) {
  again <- unsplit(lapply(split(e[[x]], e$team), function(v) psr_trailing_mean(v, rep(TRUE, length(v)), m$ROLLING_WINDOW_SIZE)), e$team)
  max(abs(again - e[[paste0(x, "_roll")]])) }, 0))
to_2024 <- function(x) x[x$season <= 2024, ]
baseline <- list(
  games = nrow(A),
  production_max_gap_p = psr_max_gap(A, production, "p"),
  production_max_gap_elo_margin = psr_max_gap(A, production, "elo_margin"),
  production_max_gap_ridge_margin = psr_max_gap(A, production, "ridge_margin"),
  rolling_window_max_gap = roll_gap,
  published_games_to_2024 = nrow(to_2024(published)),
  published_max_gap_p_to_2024 = psr_max_gap(to_2024(A), to_2024(published), "p"),
  published_max_gap_p_2025 = psr_max_gap(A[A$season == 2025, ], published[published$season == 2025, ], "p"))
print(unlist(baseline))
off <- abs(A$p - published$p[match(A$game_id, published$game_id)])
print(tapply(off, A$season, max))
if (baseline$production_max_gap_p > 1e-9 || roll_gap > 1e-9) stop("A does not reproduce production's own functions")
if (!isTRUE(baseline$published_max_gap_p_to_2024 <= 1e-6)) stop("A does not match the issue 498 forecasts for 2003 to 2024; nothing was scored")
if (nzchar(Sys.getenv("PSR_BASELINE_ONLY"))) { cat("baseline passed; stopping before any score\n"); quit(status = 0) }

# ---- 2. forecasts of every variant ----------------------------------------------------------------
cat("variants\n")
f <- psr_forecasts(m, epa, sch, starters, seasons)
if (!identical(f$A$p, A$p)) stop("A changed between the baseline check and the run")
if (!all(vapply(f, function(x) identical(x$game_id, f$A$game_id), TRUE))) stop("the variants cover different games")
g <- f$A[c("game_id", "season", "week", "game_type", "home_team", "away_team", "neutral", "home_margin", "qb_shift")]
g$home_team_season <- paste(g$season, m$current_team_code(g$home_team))
g$carry_year <- psr_carry_year(g$season, g$week, g$game_type)
g$y <- ifelse(g$home_margin == 0, NA, as.integer(g$home_margin > 0))
for (v in names(f)) g[[paste0("p_", v)]] <- f[[v]]$p
for (v in c("A", "B")) for (x in c("elo_margin", "ridge_margin", "margin_forecast")) g[[paste(x, v, sep = "_")]] <- f[[v]][[x]]
group_of <- list(all = function(x) rep(TRUE, nrow(x)), regular = function(x) x$game_type == "REG",
                 postseason = function(x) x$game_type != "REG", weeks_1_4 = function(x) x$game_type == "REG" & x$week <= PSR_CARRY_WEEKS)
d <- g[!is.na(g$y), ]
counts <- c(rated = nrow(g), ties = sum(is.na(g$y)), scored = nrow(d), vapply(group_of[-1], function(h) sum(h(d)), 0L),
            blocks_home_team_season = n_distinct(d$home_team_season), blocks_season = n_distinct(d$season), blocks_carry_year = n_distinct(d$carry_year))
if (!isTRUE(all.equal(as.list(counts), lapply(rules$expected_counts, as.integer)))) stop("game counts differ from the rules: ", paste(names(counts), counts, collapse = ", "))

# ---- 3. scores ------------------------------------------------------------------------------------
score_of <- list(brier = nht_brier, logloss = nht_logloss)
checks <- c(list("all games in the set" = function(x) rep(TRUE, nrow(x)), "without 2020" = function(x) x$season != 2020),
            setNames(lapply(seasons, function(s) { force(s); function(x) x$season != s }), paste("without season", seasons)))
compare <- function(group, score, to, from, level, which_checks = names(checks)) {
  x <- d[group_of[[group]](d), ]
  s_to <- score_of[[score]](x[[to]], x$y); s_from <- score_of[[score]](x[[from]], x$y)
  tab <- bind_rows(lapply(which_checks, function(ck) {
    keep <- checks[[ck]](x)
    bind_rows(lapply(rules$blocks, function(b) data.frame(check = ck, block = b, psr_interval((s_to - s_from)[keep], x[[b]][keep], n_boot, seed, level))))
  }))
  main <- tab[tab$check == "all games in the set", ]
  list(n_games = nrow(x), from = mean(s_from), to = mean(s_to), estimate = mean(s_to - s_from),
       smallest_difference = rules$smallest_difference[[score]][[group]], detectable = max((main$hi - main$lo) / 2), intervals = tab)
}
keys <- c(outer(names(group_of), names(score_of), paste, sep = "_"))
parts <- lapply(setNames(keys, keys), function(k) list(group = sub("_[^_]*$", "", k), score = sub("^.*_", "", k)))
main <- lapply(parts, function(k) {
  x <- compare(k$group, k$score, "p_B", "p_A", rules$interval_level$primary_and_secondary)
  x$verdict <- psr_verdict(x$intervals$lo, x$intervals$hi, x$smallest_difference)
  x$too_few_to_judge <- x$detectable > x$smallest_difference
  x
})
if (!setequal(names(main)[-1], sub(":.*", "", rules$secondary)) || rules$primary$name != names(main)[1]) stop("comparisons differ from the rules")
explore <- list()
for (v in c("C1", "C2", "C3", "D1", "D2")) explore[[v]] <- lapply(parts, function(k) c(
  compare(k$group, k$score, paste0("p_", v), "p_A", rules$interval_level$exploratory, "all games in the set"), verdict = "exploratory"))
cat("fold seeds\n")
fold <- lapply(setNames(518:522, 518:522), function(s) {
  z <- psr_forecasts(m, epa, sch, starters, seasons, PSR_VARIANTS[c("A", "B")], seed = s)
  i <- match(d$game_id, z$A$game_id)
  lapply(score_of, function(h) mean(h(z$B$p[i], d$y) - h(z$A$p[i], d$y)))
})

levels <- lapply(group_of, function(h) { x <- d[h(d), ]; lapply(setNames(names(f), names(f)), function(v) {
  p <- x[[paste0("p_", v)]]; list(games = nrow(x), brier = mean(nht_brier(p, x$y)), logloss = mean(nht_logloss(p, x$y)), correct = sum((p > 0.5) == (x$y == 1))) }) })
calibration <- lapply(group_of, function(h) { x <- d[h(d), ]; lapply(list(A = x$p_A, B = x$p_B), psr_calibration, y = x$y) })
moved <- lapply(group_of, function(h) { x <- d[h(d), ]; z <- abs(x$p_B - x$p_A); list(mean = mean(z), max = max(z), pick_changed = sum((x$p_B > 0.5) != (x$p_A > 0.5))) })

# ---- 4. data quality --------------------------------------------------------------------------------
flags <- m$compute_qb_backup_flags(starters)
recorded <- function(team) paste(g$season, g$week, team) %in% paste(flags$season, flags$week, flags$team)
rec_h <- recorded(g$home_team); rec_a <- recorded(g$away_team); reg <- g$game_type == "REG"
last_flag <- flags |> arrange(season, week) |> group_by(season, team) |> slice_tail(n = 1) |> ungroup()
ended_on_backup <- function(team) last_flag$qb_backup_started[match(paste(g$season, team), paste(last_flag$season, last_flag$team))] %in% TRUE
epa_in <- epa[epa$season <= max(seasons), ]
primary <- main[[1]]; second <- vapply(main[-1], `[[`, "", "verdict")
out <- list(
  settings = list(skill = rules$skill, issue = rules$issue, seed = seed, n_boot = n_boot, base = rules$base, seasons = range(seasons),
                  weights = lapply(PSR_VARIANTS, as.list), digits_for_zero = PSR_DIGITS),
  audit = list(source_commit = source_commit, rules_commit = git("log", "-1", "--format=%H", "--", at("rules.json")), counts = as.list(counts), baseline = baseline,
    missing_scores = sum(is.na(d$p_A) | is.na(d$p_B)), duplicate_game_ids = sum(duplicated(sch$game_id)),
    missing_game_type = sum(is.na(completed$game_type)), missing_gameday = sum(is.na(completed$gameday)),
    epa_rows = nrow(epa_in), epa_duplicate_rows = sum(duplicated(epa_in[c("game_id", "team")])),
    epa_missing_per_play = sum(is.na(epa_in$off_epa_per_play) | is.na(epa_in$def_epa_per_play_allowed)),
    completed_games_without_two_epa_rows = sum(tabulate(match(epa_in$game_id, completed$game_id), nrow(completed)) != 2),
    playoff_games_in_ratings = sum(completed$game_type != "REG"),
    qb = list(regular_home_recorded = sum(rec_h & reg), regular_away_recorded = sum(rec_a & reg), regular_games = sum(reg),
      playoff_games = sum(!reg), playoff_games_with_record = sum((rec_h | rec_a) & !reg), playoff_games_adjusted = sum(g$qb_shift[!reg] != 0),
      regular_games_adjusted = sum(g$qb_shift[reg] != 0),
      playoff_games_team_ended_season_on_backup = sum((ended_on_backup(g$home_team) | ended_on_backup(g$away_team)) & !reg))),
  comparisons = main, decision = psr_decision(primary$verdict, second),
  primary_within_smallest = all(abs(c(primary$intervals$lo, primary$intervals$hi)) <= primary$smallest_difference),
  exploratory = explore, fold_seeds = fold, levels = levels, calibration = calibration, moved = moved,
  ridge_fits = lapply(f[c("A", "B")], attr, "fits"))
write_json_atomic(out, at("study_results.json"), auto_unbox = TRUE, digits = 8, na = "null", pretty = TRUE)
num <- vapply(g, is.double, logical(1)); gx <- g; gx[num] <- lapply(gx[num], round, 6)
write_csv_atomic(gx, at("study_games.csv"), row.names = FALSE)

export <- Sys.getenv("PSR_EXPORT_DIR")
if (nzchar(export)) {
  dir.create(export, showWarnings = FALSE, recursive = TRUE)
  full <- function(x) { i <- vapply(x, is.double, TRUE) & !vapply(x, inherits, TRUE, "Date"); x[i] <- lapply(x[i], function(v) sprintf("%.15g", v)); x }
  write_csv_atomic(full(epa[c("season", "week", "game_id", "game_date", "team", "off_epa_per_play", "def_epa_per_play_allowed", "n_off_plays")]), file.path(export, "epa.csv"), row.names = FALSE)
  write_csv_atomic(completed[c("game_id", "season", "week", "game_type", "gameday", "home_team", "away_team", "home_score", "away_score", "location")], file.path(export, "schedule.csv"), row.names = FALSE)
  write_csv_atomic(full(f$B[c("game_id", "home_raw", "away_raw", "home_prior", "away_prior", "home_gp", "away_gp", "home_elo", "away_elo", "elo_margin", "ridge_margin", "qb_shift", "p")]), file.path(export, "b_inputs.csv"), row.names = FALSE)
  write_csv_atomic(full(attr(f$B, "fits")), file.path(export, "b_fits.csv"), row.names = FALSE)
}
for (k in names(main)) with(main[[k]], cat(sprintf("%-19s n=%d %.5f -> %.5f  diff %.5f  %s  (detectable %.5f)\n", k, n_games, from, to, estimate, verdict, detectable)))
cat("decision:", out$decision, "\n")
