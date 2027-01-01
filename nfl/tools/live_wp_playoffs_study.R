# ==============================================================================
# tools/live_wp_playoffs_study.R - does the live win chance work on playoff games in regulation?
# (NFL_analytics#516). Rules: docs/research/live_wp_playoffs_rules.md/.json. Research only.
#
# Run from the repo root on a clean tree, with the listed play files in NFL_LIVE_WP_DATA_DIR and a
# folder outside the repo in NFL_LWP_WORK_DIR:
#   NFL_LIVE_WP_DATA_DIR=<folder> NFL_LWP_WORK_DIR=<folder> Rscript tools/live_wp_playoffs_study.R
# Never downloads: it stops when a listed file is missing or its md5 differs.
# NFL_LWP_MATCH_ONLY=1 stops after the bake-off's regular-season scores have been matched, before any
# playoff score. The work folder keeps each fit, reused only by the same commit, and receives the raw
# play states for tools/live_wp_playoffs_check.py (named columns only, no play descriptions).
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
if (!file.exists("config.R")) stop("run from the repo root")
source("R/live_wp_playoffs.R"); lwp_source()
source("R/atomic_write.R")
at <- function(f) file.path("docs/research", paste0("live_wp_playoffs_", f))
rules <- fromJSON(at("rules.json"))
git <- function(...) system2("git", c(...), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files; commit first")
own <- c("R/live_wp_playoffs.R", "tools/live_wp_playoffs_study.R")
if (!setequal(git("ls-files", own), own)) stop("the study's own code is not committed")
head_sha <- git("rev-parse", "HEAD")

data_dir <- Sys.getenv(rules$data_dir_env); work <- Sys.getenv("NFL_LWP_WORK_DIR")
if (!nzchar(work)) stop("NFL_LWP_WORK_DIR is not set")
dir.create(work, showWarnings = FALSE, recursive = TRUE)
in_repo <- grepl("/", rules$data_files$file, fixed = TRUE)
paths <- file.path(data_dir, rules$data_files$file[!in_repo])
if (!all(file.exists(paths))) stop("missing data files: ", paste(basename(paths)[!file.exists(paths)], collapse = ", "))
if (!identical(unname(tools::md5sum(paths)), rules$data_files$md5[!in_repo])) stop("a play file's md5 differs from the rules")
for (i in which(in_repo)) {   # committed bytes: a Windows checkout changes line endings
  blob <- tempfile(); system2("git", c("cat-file", "blob", paste0("HEAD:", rules$data_files$file[i])), stdout = blob)
  if (unname(tools::md5sum(blob)) != rules$data_files$md5[i]) stop(rules$data_files$file[i], " differs from the rules")
}
n_boot <- as.integer(Sys.getenv("NFL_LWP_N_BOOT", rules$n_boot))
if (n_boot < rules$n_boot) stop("a run with fewer resamples than the rules is not a result")
first <- rules$seasons$train_first; scored <- rules$seasons$scored[1]:rules$seasons$scored[2]

# ---- 1. plays and counts, before any fit ---------------------------------------------------------
cat("plays\n")
games <- read.csv(rules$pregame_input$file, stringsAsFactors = FALSE)
raw_cols <- c("game_id", "play_id", "season", "season_type", "home_team", "posteam", "qtr", "quarter_seconds_remaining", "down", "ydstogo", "yardline_100",
              "score_differential", "home_timeouts_remaining", "away_timeouts_remaining", "result", "ep")
dropped <- 0L; ties <- 0L; parts <- list()
for (s in first:max(scored)) {
  pbp <- as.data.frame(lw_read_pbp(s, data_dir))
  parts[[as.character(s)]] <- p <- lwp_plays(pbp, games)
  if (s >= min(scored)) {
    dropped <- dropped + sum(!is.na(pbp$posteam) & !is.na(pbp$down) & !pbp$result %in% 0) - nrow(p)
    ties <- ties + length(unique(pbp$game_id[pbp$result %in% 0]))
  }
  if (!nzchar(Sys.getenv("NFL_LWP_MATCH_ONLY"))) write_csv_atomic(pbp[raw_cols], file.path(work, sprintf("raw_%d.csv", s)), row.names = FALSE)
}
plays <- do.call(rbind, parts); rm(parts, pbp, p)
d <- plays[plays$season >= min(scored) & plays$period <= 4, ]; row.names(d) <- NULL
zero <- d$period == 4 & d$clockSec == 0
one <- d[!duplicated(d$game_id), ]
overtime_games <- unique(plays$game_id[plays$post & plays$season >= min(scored) & plays$period > 4])
counts <- list(games_regular = sum(!one$post), games_postseason = sum(one$post), plays_regular = sum(!d$post), plays_postseason = sum(d$post),
  postseason_by_round = as.list(table(one$game_type[one$post])[c("WC", "DIV", "CON", "SB")]), postseason_neutral = sum(one$post & one$neutral), regular_neutral = sum(!one$post & one$neutral),
  postseason_games_that_reached_overtime = length(overtime_games), ties_left_out_2008_2025 = ties, plays_at_zero_clock_both_groups = sum(zero),
  duplicate_plays = sum(duplicated(plays[c("game_id", "play_id")])), plays_dropped_for_missing_fields = dropped,
  postseason_games_with_backup_qb_shift = sum(one$post & one$qb_shift != 0),
  train_plays_first_fold = length(lwp_train_rows(plays, min(scored), first)), train_plays_last_fold = length(lwp_train_rows(plays, max(scored), first)),
  blocks_home_team_season = length(unique(one$home_team_season)), blocks_home_team_season_with_a_playoff_game = length(unique(one$home_team_season[one$post])),
  blocks_season = length(unique(one$season)), blocks_game = nrow(one))
differs <- unlist(counts) != unlist(rules$expected_counts)[names(unlist(counts))]
if (!setequal(names(counts), names(rules$expected_counts)) || !isFALSE(any(differs))) stop("counts differ from the rules: ", paste(names(which(differs)), unlist(counts)[which(differs)], collapse = ", "))

# ---- 2. fits, and the match with the bake-off, before any playoff score --------------------------
fit_for <- function(s) {
  f <- file.path(work, sprintf("fit_%d.rds", s))
  if (file.exists(f)) { x <- readRDS(f); if (identical(x$commit, head_sha)) return(x$fit) }
  fit <- lwp_fit(plays, s, first)
  write_rds_atomic(list(commit = head_sha, fit = fit), f)
  cat("fit", s, "on", fit$train_plays, "plays\n")
  fit
}
published <- unlist(rules$must_match_first$published); match_seasons <- as.integer(names(published))
match_fits <- lapply(match_seasons, fit_for)
z <- lwp_score(match_fits, plays[!plays$post & plays$season %in% match_seasons, ])
match <- data.frame(season = match_seasons, here = as.vector(tapply(lw_logloss_vec(z$p, z$y), z$season, mean)[names(published)]), published = as.vector(published))
match$gap <- match$here - match$published
print(match, digits = 5)
if (max(abs(match$gap)) > rules$must_match_first$tolerance) stop("the bake-off's scores are not matched; no playoff play was scored")
rm(z)
if (nzchar(Sys.getenv("NFL_LWP_MATCH_ONLY"))) { cat("counts and bake-off match; stopping before any playoff score\n"); quit(status = 0) }
fits <- c(lapply(setdiff(scored, match_seasons), fit_for), match_fits)

# ---- 3. comparisons ------------------------------------------------------------------------------
cat("scores\n")
d <- lwp_score(fits, d)
g <- lwp_game_sums(d)
comparisons <- lwp_comparisons(g, rules, n_boot)
if (!identical(names(comparisons), c(rules$primary$name, names(rules$secondary)))) stop("comparisons differ from the rules")
po <- d[d$post, ]
answer <- lwp_answer(comparisons, g, po)
planted <- lwp_plant_wrong_club(d, round(sum(g$post) / 5), rules$seed)
planted_games <- lwp_game_sums(planted); planted_cmp <- lwp_comparisons(planted_games, rules, n_boot)
planted_answer <- lwp_answer(planted_cmp, planted_games, planted[planted$post, ])
if (planted_answer$answer == "yes") stop("the pass mark says yes with the chance given to the wrong club in one playoff game in five")

# ---- 4. shown without a verdict ------------------------------------------------------------------
shipped <- fromJSON("web/public/data/live_wp_model.json", simplifyVector = FALSE)
gap <- abs(lw_sigmoid(lw_eval_spec(shipped$variants$full, lw_features(po, lw_ep_table_from_json(shipped$ep_table)))) - po$p)
in_ot <- po$game_id %in% overtime_games
no_shift <- po; no_shift$pregameMargin <- po$pregameMargin - po$qb_shift; no_shift <- lwp_score(fits, no_shift)
zero_share <- function(k, col) sum(lw_logloss_vec(d[[col]], d$y)[zero & k]) / sum(lw_logloss_vec(d[[col]], d$y)[k])
zero_row <- function(k) list(plays = sum(zero & k), share_model = zero_share(k, "p"), share_baseline = zero_share(k, "b"))
descriptive <- list(levels = list(postseason = lwp_level(po), regular = lwp_level(d[!d$post, ])),
  by_quarter = list(postseason = lwp_levels(po, "period"), regular = lwp_levels(d[!d$post, ], "period")),
  by_round = lwp_levels(po, "game_type"), by_season = lwp_levels(po, "season"),
  overtime = list(reached = lwp_level(po[in_ot, ]), rest = lwp_level(po[!in_ot, ])),
  calibration = list(model = lwp_bins(po$p, po), baseline = lwp_bins(po$b, po)),
  shipped_distance = list(mean = mean(gap), p95 = quantile(gap, 0.95, names = FALSE), largest = max(gap)),
  zero_clock = list(postseason = zero_row(d$post), regular = zero_row(!d$post)))

out <- list(
  settings = list(skill = rules$skill, issue = rules$issue, seed = rules$seed, n_boot = n_boot, base = rules$base, seasons = range(scored), interval_level = rules$interval_level),
  audit = list(source_commit = head_sha, rules_commit = git("log", "--diff-filter=A", "--format=%H", "--", at("rules.json")), counts = counts, bakeoff_match = match,
               train_plays = data.frame(season = scored, plays = vapply(fits[order(vapply(fits, `[[`, 0, "season"))], `[[`, 0L, "train_plays")),
               set_to_zero = lapply(setNames(fits, vapply(fits, function(f) as.character(f$season), "")), function(f) as.list(f$set_to_zero))),
  answer = answer, comparisons = comparisons, descriptive = descriptive,
  exploratory = list(without_qb_shift = lwp_level(no_shift)),
  planted_wrong_club = list(games = round(sum(g$post) / 5), answer = planted_answer$answer, playoff_advantage = planted_cmp$playoff_advantage$estimate, verdicts = lapply(planted_cmp, `[[`, "verdict")))
write_json_atomic(out, at("study_results.json"), auto_unbox = TRUE, digits = 8, na = "null", pretty = TRUE)
gx <- g[setdiff(names(g), "game")]; sums <- setdiff(LWP_SUMS, "plays"); gx[sums] <- lapply(gx[sums], round, 9)
gx$reached_overtime <- gx$game_id %in% plays$game_id[plays$period > 4]
write_csv_atomic(gx, at("study_games.csv"), row.names = FALSE)

# ---- 5. for the second derivation and the hand check, outside the repo ---------------------------
write_json_atomic(lapply(fits, function(f) list(season = f$season, ep = f$ep)), file.path(work, "ep_tables.json"), auto_unbox = TRUE, digits = NA)
set.seed(rules$seed)
hand <- d[c(sample(which(d$post), 30), sample(which(!d$post), 30)), ]
write_csv_atomic(hand, file.path(work, "handcheck_plays.csv"), row.names = FALSE)
for (k in names(comparisons)) with(comparisons[[k]], cat(sprintf("%-24s %.5f  %s%s  (detectable %.5f)\n", k, estimate, verdict, if (too_few_to_judge) "; too few to judge" else "", detectable)))
cat("answer:", answer$answer, "\n")
