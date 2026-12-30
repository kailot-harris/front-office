# ==============================================================================
# tools/turnover_luck_study.R - how much of a team's turnover margin carries over, and does a rating with
# turnovers set to the league rate forecast better? (NFL_analytics#527)
# Rules: docs/research/turnover_luck_rules.md/.json. Research only.
#
# Run from the repo root on a clean tree, with the listed data files in TLS_DATA_DIR:
#   TLS_DATA_DIR=<folder> Rscript tools/turnover_luck_study.R
# Never downloads: it stops when a listed file is missing or its md5 differs.
# TLS_N_BOOT may lower the resamples for a smoke run. TLS_STOP_AFTER=checks stops once the inputs and
# production's forecasts have been matched, before any figure of the study.
# TLS_EXPORT_DIR (optional) receives CSVs for tools/turnover_luck_check.py and the hand-check sample.
# ==============================================================================
suppressPackageStartupMessages({library(dplyr); library(jsonlite)})
if (!file.exists("config.R")) stop("run from the repo root")
root <- normalizePath(".", winslash = "/")
source("R/neutral_home_term.R")
source("R/postseason_ratings.R")   # psr_interval(), psr_verdict(), psr_max_gap(), psr_calibration()
source("R/turnover_luck.R")
source("R/atomic_write.R")
at <- function(f) file.path("docs/research", paste0("turnover_luck_", f))
rules <- fromJSON(at("rules.json"))
git <- function(...) system2("git", c(...), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files; commit first")
own <- c("R/turnover_luck.R", "tools/turnover_luck_study.R")
if (!setequal(git("ls-files", own), own)) stop("the study's own code is not committed")
data_dir <- Sys.getenv("TLS_DATA_DIR")
paths <- file.path(data_dir, rules$data_files$file)
if (!all(file.exists(paths))) stop("missing data files: ", paste(basename(paths)[!file.exists(paths)], collapse = ", "))
if (!identical(unname(tools::md5sum(paths)), rules$data_files$md5)) stop("a data file's md5 differs from the rules")
rd <- function(f) as.data.frame(readRDS(file.path(data_dir, f)))
seed <- rules$seed; level <- rules$interval_level
boot <- function(n) as.integer(Sys.getenv("TLS_N_BOOT", n))
n_rel <- boot(rules$n_boot_reliability); n_fc <- boot(rules$n_boot_forecast)
m <- nht_model_env(root); now <- m$current_team_code
grid <- rules$reliability$grid; last_n <- max(grid)

# ---- 1. plays ------------------------------------------------------------------------------------------
cat("plays\n")
seasons <- 1999:2025; shown <- rules$current_list$season
fields <- c("game_id", "play_id", "season", "season_type", "play_type", "posteam", "defteam", "interception", "fumble", "fumble_forced", "fumble_out_of_bounds",
            "fumble_lost", "fumbled_1_team", "fumbled_2_team", "pass_attempt", "sack", "epa")
keep <- function(d) { if (length(setdiff(fields, names(d)))) stop("a play file lacks a field"); d <- d[fields]; d$season <- as.integer(d$season); d }
raw <- bind_rows(lapply(seasons, function(s) { d <- keep(rd(sprintf("pbp/play_by_play_%d.rds", s))); if (!identical(unique(d$season), as.integer(s))) stop("a season file holds another season"); d }))
raw26 <- keep(rd("nfl_pbp_2026.rds"))
q <- tl_plays(raw, now); q26 <- tl_plays(raw26, now)
reg <- raw$season_type == "REG"
quality <- bind_rows(lapply(split(which(reg), raw$season[reg]), function(i) { d <- raw[i, ]; e <- q[i, ]
  data.frame(season = d$season[1], games = n_distinct(d$game_id), plays = nrow(d), no_flag = sum(is.na(d$interception) | is.na(d$fumble)), interceptions = sum(e$int), fumbles = sum(e$fumble),
             forced = sum(e$forced), lost = sum(e$lost), out_of_bounds = sum(d$fumble_out_of_bounds %in% 1), lost_out_of_bounds = sum(e$lost & !e$loose),
             two_fumbles = sum(e$fumble & !is.na(d$fumbled_2_team)), no_play_type = sum(e$fumble & is.na(d$play_type)), loose = sum(e$loose), loose_lost = sum(e$loose & e$lost)) }))
sched_all <- rd("nfl_schedules_coaching_1999_2026.rds")
sched_all$home_team <- now(sched_all$home_team); sched_all$away_team <- now(sched_all$away_team); sched_all$gameday <- as.Date(sched_all$gameday)
done <- sched_all[sched_all$game_type == "REG" & !is.na(sched_all$home_score), ]
missing_games <- setdiff(done$game_id[done$season <= max(seasons)], q$game_id)
want <- rules$expected_counts
t <- tl_team_games(q, done)
got <- list(games = n_distinct(t$game_id), team_seasons = n_distinct(t$unit), interceptions = sum(quality$interceptions), fumble_plays = sum(quality$fumbles), fumbles_lost = sum(quality$lost),
            fumbles_forced = sum(quality$forced), out_of_bounds = sum(quality$out_of_bounds), two_fumble_plays = sum(quality$two_fumbles))
if (!isTRUE(all.equal(got, lapply(want[names(got)], as.integer))) || !setequal(missing_games, want$missing_games)) stop("play counts differ from the rules")
stopifnot(sum(t$int_thrown) == got$interceptions, sum(t$int_caught) == got$interceptions, sum(t$fumbles_lost) == got$fumbles_lost, sum(t$fumbles_taken) == got$fumbles_lost)

# ---- 2. production's forecasts must come back ---------------------------------------------------------------
cat("production\n")
fc_seasons <- 2003:2025
epa <- rd("prod/team_epa_metrics.rds"); epa$game_date <- as.Date(epa$game_date)
sch <- rd("prod/schedules_cache.rds"); sch$gameday <- as.Date(sch$gameday)
fatigue <- rd("prod/fatigue_metrics.rds")
sch <- sch[sch$season >= m$MODERN_ERA_START_SEASON & sch$season <= max(fc_seasons), ]
if (anyDuplicated(sch$game_id) || anyNA(sch$game_type) || anyNA(sch$gameday) || anyNA(sch$home_score) || anyNA(sch$away_score)) stop("the schedule has a repeated game or a gap")
cache <- rd("prod/pbp_cache.rds"); cache <- cache[cache$season >= m$MODERN_ERA_START_SEASON & cache$season <= max(fc_seasons), ]
if (anyDuplicated(cache[c("game_id", "play_id")])) stop("a cached play is listed twice")
i <- match(paste(cache$game_id, cache$play_id), paste(q$game_id, q$play_id))
agree <- list(cached_plays = nrow(cache), not_in_fetched = sum(is.na(i)), interception_differs = sum((cache$interception %in% 1) != q$int[i], na.rm = TRUE), fumble_lost_differs = sum((cache$fumble_lost %in% 1) != q$lost[i], na.rm = TRUE),
              unmatched_turnovers = sum((cache$interception %in% 1 | cache$fumble_lost %in% 1)[is.na(i)]), fetched_missing_from_cache = sum(q$season >= m$MODERN_ERA_START_SEASON) - sum(!is.na(i)))
if (agree$interception_differs + agree$fumble_lost_differs + agree$unmatched_turnovers + agree$fetched_missing_from_cache > 0) stop("the fetched files and the cache disagree on a turnover")
use <- !is.na(cache$posteam) & !is.na(cache$defteam) & !is.na(cache$epa)
flags <- c("int", "thrown", "fumble", "forced", "lost", "loose", "fumbler", "other", "kind")
rated <- data.frame(cache[use, c("game_id", "play_id", "season", "epa")], pos = now(cache$posteam[use]), def = now(cache$defteam[use]), q[i[use], flags], cached = TRUE, row.names = NULL)
absent <- is.na(rated$int); rated[absent, c("int", "thrown", "fumble", "forced", "lost", "loose")] <- FALSE
side_differs <- sum((rated$fumble | rated$int) & (rated$pos != q$pos[i[use]] | rated$def != q$def[i[use]]), na.rm = TRUE)
if (side_differs) stop("the two sources name different sides on a turnover play")
early <- q[q$season < m$MODERN_ERA_START_SEASON & !is.na(q$pos) & !is.na(q$def) & !is.na(q$epa), c("game_id", "play_id", "season", "epa", "pos", "def", flags)]; early$cached <- FALSE
rated <- bind_rows(early, rated)
scale_plays <- mean(epa$n_off_plays, na.rm = TRUE); epa <- epa[epa$season <= max(fc_seasons), ]
built <- tl_tables(rated, epa, m$MODERN_ERA_START_SEASON, m$ROLLING_WINDOW_SIZE)
sorted <- arrange(epa, team, game_date, week)
ratings_gap <- max(abs(built$tables$production$off_epa_per_play_roll - sorted$off_epa_per_play_roll), abs(built$tables$production$def_epa_per_play_allowed_roll - sorted$def_epa_per_play_allowed_roll))
if (ratings_gap > rules$forecast$ratings_tolerance) stop("the plays do not give the ratings table back")
tables <- lapply(built$tables, function(x) { x$n_off_plays <- scale_plays; x })
starters <- m$get_qb_starter_table(c(m$MODERN_ERA_START_SEASON, fc_seasons), sch, load_fn = function(season) rd(sprintf("prod/depth_charts_%d.rds", season)))
fc <- tl_forecasts(m, tables, sch, fatigue, starters, fc_seasons)
g <- tl_games(m, sch, fc, starters)
match_to <- rules$forecast$must_match
blob <- tempfile(); system2("git", c("cat-file", "blob", paste0("HEAD:", match_to$file)), stdout = blob)
published <- read.csv(match_to$file)
match_gap <- psr_max_gap(data.frame(game_id = g$game_id, p = g$p_production), data.frame(game_id = published$game_id, p = published[[match_to$column]]), "p")
cat("largest gap to the published forecasts:", format(match_gap), "over", nrow(g), "games\n")
if (match_gap > match_to$tolerance) stop("the rebuilt forecasts differ from the published ones; nothing was scored")
d <- g[!is.na(g$y), ]
counts <- list(rated = nrow(g), ties = sum(is.na(g$y)), scored = nrow(d), regular = sum(!d$postseason), postseason = sum(d$postseason),
               blocks_home_team_season = n_distinct(d$home_team_season), blocks_season = n_distinct(d$season))
if (!isTRUE(all.equal(counts, lapply(rules$forecast_counts, as.integer)))) stop("game counts differ from the rules")
if (Sys.getenv("TLS_STOP_AFTER") == "checks") { cat("inputs, forecasts and counts match; stopping before any figure\n"); quit(status = 0) }

# ---- 3. reliability -------------------------------------------------------------------------------------------
cat("reliability\n")
ms <- tl_measures(t); units <- sort(unique(t$unit)); u_season <- as.integer(sub(" .*", "", units))
if (!setequal(names(ms), names(rules$measures))) stop("the measures differ from the rules")
bars <- rules$reliability$bars; sb <- function(r) 2 * r / (1 + r)
W <- list(team_season = tl_weights(units, n_rel, seed), season = tl_weights(u_season, n_rel, seed))
all_w <- matrix(1, length(units), 1)
sets <- list(`all seasons` = rep(TRUE, length(units)), `without 2020` = u_season != 2020, `2002 on` = u_season >= 2002)
within <- function(h, k) { h$a[!k] <- NA; h }
halves <- lapply(ms, function(x) lapply(grid, function(n) tl_halves(x, t, units, n)))
plain <- lapply(ms, function(x) lapply(grid, function(n) tl_halves(x, t, units, n, adjusted = FALSE)))
curve <- bind_rows(lapply(names(ms), function(v) bind_rows(lapply(names(sets), function(s) bind_rows(lapply(grid, function(n) {
  h <- within(halves[[v]][[n]], sets[[s]]); size <- sum(!is.na(h$a) & !is.na(h$b)); if (size < rules$reliability$min_units) stop("too few team-seasons at a grid point")
  r <- tl_cor(h$a, h$b); ci <- lapply(W, function(w) tl_q95(tl_cor(h$a, h$b, w), level))
  data.frame(measure = v, check = s, n = n, units = size, r = r, lo = ci$team_season[1], hi = ci$team_season[2], season_lo = ci$season[1], season_hi = ci$season[2], spearman_brown = sb(r),
             plain_r = tl_cor(within(plain[[v]][[n]], sets[[s]])$a, plain[[v]][[n]]$b))
}))))))
crossing <- bind_rows(lapply(names(ms), function(v) bind_rows(lapply(names(bars), function(b) {
  h <- halves[[v]]; point <- tl_cross(t(vapply(h, function(x) tl_cor(x$a, x$b), 0)), grid, bars[[b]])
  draws <- tl_cross(vapply(h, function(x) tl_cor(x$a, x$b, W$team_season), numeric(n_rel)), grid, bars[[b]])
  ci <- quantile(draws, c((1 - level) / 2, (1 + level) / 2), type = 1)
  data.frame(measure = v, bar = b, r = bars[[b]], first_n = if (is.finite(point)) point else NA, lo = if (is.finite(ci[1])) ci[1] else NA, hi = if (is.finite(ci[2])) ci[2] else NA, share_not_reached = mean(!is.finite(draws)), row.names = NULL)
}))))
leave_out <- bind_rows(lapply(seasons, function(s) { h <- within(halves$margin[[last_n]], u_season != s); ci <- lapply(W, function(w) tl_q95(tl_cor(h$a, h$b, w), level))
  data.frame(without = s, r = tl_cor(h$a, h$b), lo = ci$team_season[1], hi = ci$team_season[2], season_lo = ci$season[1], season_hi = ci$season[2]) }))
rest <- bind_rows(lapply(names(ms), function(v) { a <- tl_value(ms[[v]], t$unit, units, t$k <= last_n); b <- tl_value(ms[[v]], t$unit, units, t$k > last_n)
  ci <- lapply(W, function(w) tl_q95(tl_cor(a, b, w), level))
  data.frame(measure = v, units = sum(!is.na(a) & !is.na(b)), r = tl_cor(a, b), lo = ci$team_season[1], hi = ci$team_season[2], season_lo = ci$season[1], season_hi = ci$season[2]) }))
year <- bind_rows(lapply(names(ms), function(v) { p <- tl_pairs(tl_value(ms[[v]], t$unit, units), units); z <- tl_pairs(tl_value(ms[[v]], t$unit, units, adjusted = FALSE), units)
  wf <- tl_weights(p$team, n_rel, seed); ws <- tl_weights(p$season, n_rel, seed); f <- tl_q95(tl_cor(p$now, p$after, wf), level); s <- tl_q95(tl_cor(p$now, p$after, ws), level)
  data.frame(measure = v, pairs = nrow(p), franchises = n_distinct(p$team), season_pairs = n_distinct(p$season), r = tl_cor(p$now, p$after), lo = f[1], hi = f[2], season_lo = s[1], season_hi = s[2], plain_r = tl_cor(z$now, z$after), slope = unname(coef(lm(after ~ now, p))[2])) }))
split_of <- function(v, k, name) { tk <- t[t$unit %in% units[k], ]; x <- tl_measures(tk)[[v]]; w <- W$team_season[k, , drop = FALSE]
  ws <- W$season[k, , drop = FALSE]; ci <- tl_q95(tl_chance(x, tk, units[k], w), level); cs <- tl_q95(tl_chance(x, tk, units[k], ws), level)
  data.frame(measure = v, seasons = name, units = sum(k), chance = tl_chance(x, tk, units[k]), lo = ci[1], hi = ci[2], season_lo = cs[1], season_hi = cs[2], word = tl_split_word(ci[1], ci[2])) }
chance <- bind_rows(c(lapply(names(ms), split_of, rep(TRUE, length(units)), "1999-2025"), lapply(names(ms), split_of, u_season != 2020, "without 2020"), lapply(names(ms), split_of, u_season >= 2002, "2002 on"),
                      list(split_of("margin", u_season %in% 2002:2013, "2002-2013"))))
main <- curve[curve$check == "all seasons", ]
verdicts <- bind_rows(lapply(names(ms), function(v) { x <- main[main$measure == v, ]; w <- chance[chance$measure == v & chance$seasons == "1999-2025", ]
  data.frame(measure = v, label = rules$measures[[v]], verdict = if (any(x$r >= bars$rank)) "rank" else if (any(x$r >= bars$early_read)) "early read" else "do not rank", highest_r = max(x$r), split = w$word,
             low_repeat = !any(x$r >= bars$early_read) && w$word == "mostly chance") }))
low <- setNames(verdicts$low_repeat, verdicts$measure)
loose <- q[q$loose & q$season_type == "REG", ]
recoveries <- bind_rows(lapply(c("all", TL_CLASSES), function(k) { x <- loose[k == "all" | loose$kind == k, ]; w <- tl_weights(paste(x$season, x$fumbler), n_rel, seed)
  # block: the fumbling team's season
  b <- tl_q95(colSums(w * x$lost) / colSums(w), level); data.frame(kind = k, loose = nrow(x), lost = sum(x$lost), lo = b[1], hi = b[2], blocks = n_distinct(paste(x$season, x$fumbler))) }))

# ---- 4. forecasts ------------------------------------------------------------------------------------------------
cat("forecasts\n")
score_of <- list(brier = nht_brier, logloss = nht_logloss); groups <- list(regular = !d$postseason, postseason = d$postseason)
check_names <- rules$checks$forecast
checks <- c(setNames(list(rep(TRUE, nrow(d)), d$season != 2020, !d$neutral), check_names[1:3]), setNames(lapply(fc_seasons, function(s) d$season != s), paste("without season", fc_seasons)))
compare <- function(what) {
  k0 <- groups[[what$games]]; new <- score_of[[what$score]](d[[what$new]], d$y); old <- score_of[[what$score]](d[[what$old]], d$y)
  smallest <- rules$smallest_difference[[what$games]][[what$score]]
  iv <- bind_rows(lapply(names(checks), function(ck) bind_rows(lapply(rules$blocks$forecast, function(b) { k <- k0 & checks[[ck]]
    data.frame(check = ck, block = b, psr_interval((new - old)[k], d[[b]][k], n_fc, seed, level)) }))))
  main <- iv[iv$check == check_names[1], ]; verdict <- psr_verdict(iv$lo, iv$hi, smallest); detectable <- max((main$hi - main$lo) / 2)
  list(games = sum(k0), new = mean(new[k0]), old = mean(old[k0]), estimate = main$estimate[1], smallest_difference = smallest, detectable = detectable,
       verdict = verdict, too_few_to_judge = startsWith(verdict, "cannot be told apart") && detectable > smallest, intervals = iv)
}
comparisons <- lapply(rules$secondary, compare)
levels <- lapply(groups, function(k) bind_rows(lapply(names(fc), function(v) { p <- d[[paste0("p_", v)]][k]; h <- d[[paste0("half_", v)]][k]; y <- d$y[k]; cal <- psr_calibration(p, y); p0 <- d$p_production[k]
  data.frame(version = v, games = sum(k), brier = mean(nht_brier(p, y)), logloss = mean(nht_logloss(p, y)), correct = sum((p > .5) == (y == 1)), slope = cal$slope, intercept = cal$intercept,
             ratings_brier = mean(nht_brier(h, y)), mean_move = mean(abs(p - p0)), largest_move = max(abs(p - p0)), other_side = sum((p > .5) != (p0 > .5))) })))
calibration <- lapply(setNames(names(fc), names(fc)), function(v) psr_calibration(d[[paste0("p_", v)]][!d$postseason], d$y[!d$postseason])$groups)

# ---- 5. this season's teams -------------------------------------------------------------------------------------------
cat("this season\n")
t26 <- tl_team_games(q26, done[done$season == shown, ])
recent <- q[q$season_type == "REG" & q$season >= shown - TL_LOOKBACK & !is.na(q$pos) & !is.na(q$def) & !is.na(q$epa), ]; recent$cached <- FALSE
conv <- tl_constants(recent, shown)
r26 <- q26[q26$season_type == "REG" & !is.na(q26$pos) & !is.na(q26$def), ]
own_rate <- conv; own_rate$loss_rate <- tl_loss_rate(r26)
swing <- tl_take_off(r26, own_rate, "recovery")   # points to the team with the ball from who recovered
slope <- tl_win_slope(t)
by_season <- lapply(split(t, t$season), function(x) { s <- rowsum(cbind(points = x$points, w = (x$points > 0) - (x$points < 0)), x$unit); c(sum(s[, 1] * s[, 2] / 2), sum(s[, 1]^2)) })
ps <- do.call(rbind, by_season); wp <- tl_weights(rownames(ps), n_rel, seed); boots <- colSums(wp * ps[, 1]) / colSums(wp * ps[, 2])
sums <- rowsum(as.matrix(t26[c("int_thrown", "int_caught", "own_fumbles", "fumbles_lost", "fumbles_taken", "loose_own", "loose_opp", "kept", "won", "kept_expected", "won_expected", "points")]), t26$team)
teams <- data.frame(team = rownames(sums), games = as.vector(table(t26$team)[rownames(sums)]), wins = as.vector(tapply(t26$points > 0, t26$team, sum)), ties = as.vector(tapply(t26$points == 0, t26$team, sum)), sums, row.names = NULL)
teams$margin <- with(teams, int_caught + fumbles_taken - int_thrown - fumbles_lost)
gain <- function(team) { x <- rowsum(c(swing, -swing), c(r26$pos, r26$def)); x[match(team, rownames(x)), 1] }
teams$recovery_points <- gain(teams$team); teams$recovery_wins <- teams$recovery_points * slope
above <- function(x) x - teams$games * sum(x) / sum(teams$games)
part <- list(int_thrown = above(teams$int_thrown) * conv$int_points, int_caught = -above(teams$int_caught) * conv$int_points,
             fumbles_lost = above(teams$fumbles_lost) * conv$fumble_points, fumbles_taken = -above(teams$fumbles_taken) * conv$fumble_points)
teams$low_repeat_wins <- Reduce(`+`, lapply(names(part), function(v) part[[v]] * low[[v]])) * slope
teams <- teams[order(teams$team), ]
current <- list(season = shown, games = n_distinct(t26$game_id), through = max(as.character(t26$gameday)), low_repeat_parts = names(part)[low[names(part)]], teams = teams,
  conversion = list(seasons = conv$seasons, recovery_points = as.list(conv$recovery_points), fumble_points = conv$fumble_points, int_points = conv$int_points, wins_per_point = slope, points_per_win = 1 / slope,
                    points_per_win_ci = rev(1 / tl_q95(boots, level)), season_blocks = nrow(ps)),
  loss_rate = as.list(own_rate$loss_rate), quality = data.frame(plays = sum(q26$season_type == "REG"), interceptions = sum(t26$int_thrown), fumbles = sum(t26$own_fumbles), lost = sum(t26$fumbles_lost), loose = sum(t26$loose_own),
    duplicates = 0L, no_flag = sum(is.na(raw26$interception) & raw26$season_type == "REG")))

# ---- write ---------------------------------------------------------------------------------------------------------------
out <- list(settings = list(skill = rules$skill, issue = rules$issue, seed = seed, n_boot_reliability = n_rel, n_boot_forecast = n_fc, base = rules$base, seasons = range(seasons), interval_level = level),
  audit = list(source_commit = git("rev-parse", "HEAD"), rules_commit = git("log", "--diff-filter=A", "--format=%H", "--", at("rules.json")), counts = c(got, list(blocks_team_season = length(units), blocks_season = length(seasons), loose_balls = sum(quality$loose))), forecast_counts = counts, missing_games = missing_games,
    published_games_md5_matches = identical(unname(tools::md5sum(blob)), match_to$md5_committed_bytes), published_max_gap_p = match_gap, ratings_max_gap = ratings_gap, cache_agreement = agree, rated_plays = sum(rated$cached), rated_plays_not_in_fetched = sum(absent),
    fetch = list(source = "github.com/nflverse/nflverse-data, release pbp", format = "rds", files = 27L, bytes = sum(file.size(file.path(data_dir, sprintf("pbp/play_by_play_%d.rds", seasons)))), date = "2026-12-29", requests = "one listing and 27 files, curl with up to two retries each, no failure seen",
      script = "none committed: inline curl commands", terms = "CC BY 4.0", permission = "owner, 2026-12-29", sha256 = "26 of 27 match the published digest; 1999 has none published")),
  primary = list(name = rules$primary$name, verdict = verdicts$verdict[verdicts$measure == "margin"]),
  curve = curve, crossing = crossing, leave_season_out = leave_out, rest_of_season = rest, year_to_year = year, chance = chance, verdicts = verdicts, recoveries = recoveries,
  constants = lapply(built$constants, function(x) lapply(x, function(y) if (is.null(names(y))) y else as.list(y))), comparisons = comparisons, levels = levels, calibration = calibration, quality = quality, current = current)
write_json_atomic(out, at("study_results.json"), auto_unbox = TRUE, digits = 8, na = "null", pretty = TRUE)
gx <- g[setdiff(names(g), grep("^half_", names(g), value = TRUE))]; num <- c("elo_margin", grep("^(p|ridge)_", names(gx), value = TRUE)); gx[num] <- lapply(gx[num], round, 6)
write_csv_atomic(gx, at("study_games.csv"), row.names = FALSE)
tx <- t[setdiff(names(t), c("own_noise", "opp_noise"))]; tx[c("kept_expected", "won_expected")] <- lapply(tx[c("kept_expected", "won_expected")], round, 6)
write_csv_atomic(tx, at("study_team_games.csv"), row.names = FALSE)
export <- Sys.getenv("TLS_EXPORT_DIR")
if (nzchar(export)) {
  dir.create(export, showWarnings = FALSE, recursive = TRUE)
  put <- function(x, f) write_csv_atomic(x, file.path(export, f), row.names = FALSE)
  put(raw[setdiff(fields, "fumbled_2_team")], "plays.csv"); put(raw26[setdiff(fields, "fumbled_2_team")], "plays_2026.csv")
  put(cache[c("game_id", "play_id", "season", "posteam", "defteam", "epa")], "cached.csv")
  put(sched_all[c("game_id", "season", "game_type", "gameday", "home_team", "away_team", "home_score", "away_score")], "schedule_all.csv")
  put(sch[c("game_id", "season", "week", "game_type", "gameday", "home_team", "away_team", "home_score", "away_score", "location")], "schedule.csv")
  put(bind_rows(lapply(names(fc), function(v) cbind(version = v, fc[[v]][c("game_id", "season", "week", "neutral", "home_raw", "away_raw", "home_prior", "away_prior", "home_gp", "away_gp", "ridge_margin", "elo_margin")]))), "ratings.csv")
  writeLines(format(scale_plays, digits = 15), file.path(export, "scale.txt"))
  set.seed(seed)
  draw <- function(x) { e <- x[x$season_type == "REG" & (x$int | x$fumble), ]; e <- e[order(e$game_id, e$play_id), ]; e[sort(sample.int(nrow(e), 30)), c("game_id", "play_id", "season", "pos", "def", "int", "fumble", "forced", "loose", "lost", "fumbler", "kind")] }
  put(rbind(draw(q), draw(q26)), "handcheck_sample.csv")
}
print(verdicts[c("measure", "verdict", "highest_r", "split", "low_repeat")])
for (k in names(comparisons)) with(comparisons[[k]], cat(sprintf("%-34s %.5f  %s%s  (detectable %.5f)\n", k, estimate, verdict, if (too_few_to_judge) "; too few to judge" else "", detectable)))
