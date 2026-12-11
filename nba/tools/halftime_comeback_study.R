# ==============================================================================
# tools/halftime_comeback_study.R - which teams come back when trailing at
# halftime, and is it a team trait beyond strength? (front-office#380)
#
# Research script. Reads the inputs built by tools/halftime_comeback_data.R
# (cache/halftime/) and writes
#   docs/research/halftime_comeback_study_results.json   every number below
#   docs/research/halftime_comeback_study.md              the write-up
#
# Seasons: the leader reliability study's seasons (NBA_analytics#253): hoopR
# end years 2017-2019 and 2021-2026 (2020 left out, halted season). 2016 and
# 2020 results are used only to carry Elo into the next season. 2027 (2026-27,
# in progress) is the season displayed; it is never used to fit anything.
#
# Method, in order:
#   1. Team-game table (R/halftime_comebacks.R): halftime margin, second-half
#      margin, final margin, venue, pre-game Elo margin, opponent.
#   2. Expectation fit on past seasons: logistic chance to win and least-squares
#      second-half margin on halftime margin (plus a cubic term), pre-game Elo
#      margin and venue. Calibration is checked leave-one-season-out on past
#      seasons and out of sample on 2026-27.
#   3. Measures per team-season, trailing and leading: wins minus expected and
#      second-half margin minus expected.
#   4. Reliability, #253 / #335 method: odd/even split of each team-season's
#      trailing (leading) games in date order, Pearson across team-seasons at
#      each n, Spearman-Brown 2r/(1+r) at 2n, 1,000 team-season bootstrap
#      resamples (seed 380), points with fewer than 30 team-seasons dropped.
#      Within season; across two consecutive seasons pooled; and season to
#      season. A strength control (every game not tied at the half) shows how
#      much of any agreement is general second-half play rather than trailing.
#
# Usage: Rscript tools/halftime_comeback_study.R
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("R/elo.R")
source("R/halftime_comebacks.R")

t0 <- Sys.time()
DATA_DIR <- file.path("cache", "halftime")
OUT_JSON <- file.path("docs", "research", "halftime_comeback_study_results.json")
OUT_MD   <- file.path("docs", "research", "halftime_comeback_study.md")
PAST     <- c(2017:2019, 2021:2026)
CURRENT  <- 2027L
BOOT     <- as.integer(Sys.getenv("HC_BOOT", "1000"))
GRID_IN  <- 1:30
GRID_X   <- 1:60

rd <- function(f) readRDS(file.path(DATA_DIR, f))
results <- do.call(rbind, lapply(c(2016:2026, CURRENT), function(s) rd(sprintf("results_%d.rds", s))))
states  <- do.call(rbind, lapply(c(PAST, CURRENT), function(s) rd(sprintf("states_%d.rds", s))))

# ---- 1. Team-game table ---------------------------------------------------------
elo <- hc_elo_pregame(results)
# Final-score check: play-by-play finals against the schedule's finals.
chk <- merge(states, results[, c("game_id", "home_pts", "away_pts")], by = "game_id", all.x = TRUE)
chk$mismatch <- is.na(chk$home_pts) | chk$home_pts != chk$final_home | chk$away_pts != chk$final_away
bad_ids <- chk$game_id[chk$mismatch & chk$season != CURRENT]
states_ok <- states[!states$game_id %in% bad_ids, , drop = FALSE]
tg <- hc_team_games(states_ok, elo, neutral_ids = results$game_id[results$neutral])
past <- tg[tg$season %in% PAST, , drop = FALSE]
cur  <- tg[tg$season == CURRENT, , drop = FALSE]

coverage <- do.call(rbind, lapply(c(PAST, CURRENT), function(s) {
  data.frame(season = s,
             schedule_games = sum(results$season == s),
             pbp_games = sum(states$season == s),
             finals_mismatch_dropped = sum(chk$season == s & chk$mismatch & s != CURRENT),
             games_used = sum(tg$season == s) / 2,
             tied_at_half = sum(tg$season == s & tg$state == "tied") / 2,
             through = format(max(tg$game_date[tg$season == s])))
}))

# ---- 2. Expectation and calibration ---------------------------------------------
loso <- hc_predict_loso(past)
fit  <- hc_fit(past)
cur  <- hc_predict(fit, cur)
cal_past <- hc_calibration(loso)
cal_cur  <- hc_calibration(cur)
line_past <- hc_calibration_line(loso)
line_cur  <- hc_calibration_line(cur)

# The first look's rule (front-office#380): second half as half a game, chance
# to win from the halftime margin plus half the pre-game margin, game-level
# standard deviation scaled by sqrt(1/2). Reproduced to show why it ran low.
quick_sd_game <- stats::sd(past$final_margin - past$pre_margin)
quick <- function(d) stats::pnorm((d$ht_margin + d$pre_margin / 2) / (quick_sd_game * sqrt(0.5)))
quick_past <- mean(quick(loso[loso$state == "trailing", ]))
quick_cur  <- mean(quick(cur[cur$state == "trailing", ]))
# Second half against the halftime margin: how much of a lead is given back.
sh_by_bin <- do.call(rbind, lapply(c("trailing", "leading"), function(st) {
  d <- past[past$state == st, ]
  data.frame(state = st, mean_sh_margin = mean(d$sh_margin), mean_half_pre_margin = mean(d$pre_margin / 2))
}))

# ---- 3. Measures ---------------------------------------------------------------------
meas_past <- rbind(hc_team_measures(loso, "trailing"), hc_team_measures(loso, "leading"))
meas_cur  <- rbind(hc_team_measures(cur, "trailing"), hc_team_measures(cur, "leading"))

# ---- 4. Reliability ---------------------------------------------------------------------
MEASURES <- c("wins_over_expected", "sh_margin_over_expected")
STATES   <- c("trailing", "leading", "any")
next_of  <- c("2017" = 2018, "2018" = 2019, "2021" = 2022, "2022" = 2023, "2023" = 2024,
              "2024" = 2025, "2025" = 2026)
curves <- list()
for (st in STATES) for (m in MEASURES) {
  gv <- hc_game_values(loso, st, m)
  within <- hc_split_half(gv, if (st == "any") 1:45 else GRID_IN, boot = BOOT)
  # Two consecutive seasons pooled per team (keys team x first season).
  pooled <- do.call(rbind, lapply(names(next_of), function(s1) {
    s2 <- next_of[[s1]]
    x <- gv[sub("\\|.*", "", gv$key) %in% c(s1, as.character(s2)), , drop = FALSE]
    x$key <- paste(s1, sub(".*\\|", "", x$key), sep = "|")
    x
  }))
  across <- hc_split_half(pooled, if (st == "any") 1:90 else GRID_X, boot = BOOT)
  curves[[paste(st, m, sep = ".")]] <- list(state = st, measure = m, within = within, across = across)
}
summ <- do.call(rbind, lapply(curves, function(cv) {
  w <- cv$within; a <- cv$across
  lastw <- w[!is.na(w$r), ][sum(!is.na(w$r)), ]
  lasta <- a[!is.na(a$r), ][sum(!is.na(a$r)), ]
  data.frame(state = cv$state, measure = cv$measure,
             within_cross_0.5 = hc_crossing(w, 0.5), within_cross_0.7 = hc_crossing(w, 0.7),
             within_max_n = lastw$n, within_r_at_max = lastw$r, within_r_at_max_lo = lastw$r_lo,
             within_r_at_max_hi = lastw$r_hi, within_sb_at_max = lastw$r_sb,
             across_cross_0.5 = hc_crossing(a, 0.5), across_cross_0.7 = hc_crossing(a, 0.7),
             across_max_n = lasta$n, across_r_at_max = lasta$r, across_r_at_max_lo = lasta$r_lo,
             across_r_at_max_hi = lasta$r_hi, across_sb_at_max = lasta$r_sb,
             stringsAsFactors = FALSE)
}))
rownames(summ) <- NULL
yty <- do.call(rbind, lapply(c("trailing", "leading"), function(st) do.call(rbind, lapply(MEASURES, function(m) {
  mm <- meas_past[meas_past$state == st, ]
  # Season totals are per game so seasons with different counts compare.
  if (m == "wins_over_expected") mm$v <- mm$wins_over_expected / mm$games else mm$v <- mm$sh_margin_over_expected
  y <- hc_year_to_year(mm, "v", next_of)
  set.seed(380L)
  bs <- replicate(BOOT, { i <- sample(nrow(y$data), replace = TRUE); stats::cor(y$data$v[i], y$data$next_value[i]) })
  data.frame(state = st, measure = m, pairs = y$pairs, r = y$r,
             r_lo = stats::quantile(bs, 0.025, names = FALSE), r_hi = stats::quantile(bs, 0.975, names = FALSE))
}))))

# Does a team's trailing measure line up with its overall strength? Correlation
# with the team-season's mean pre-game Elo margin.
strength <- aggregate(pre_margin ~ season + team, data = past, FUN = mean)
st_join <- merge(meas_past, strength, by = c("season", "team"))
strength_r <- do.call(rbind, lapply(c("trailing", "leading"), function(st) {
  d <- st_join[st_join$state == st, ]
  data.frame(state = st,
             r_wins_over_expected_per_game = stats::cor(d$wins_over_expected / d$games, d$pre_margin),
             r_sh_margin_over_expected = stats::cor(d$sh_margin_over_expected, d$pre_margin))
}))

# Chance alone: the spread of team wins-over-expected a pure-chance league would
# show, from simulating every trailing game as a draw with its p_win.
set.seed(380L)
trail_cur <- cur[cur$state == "trailing", ]
sim_range <- replicate(BOOT, {
  w <- stats::rbinom(nrow(trail_cur), 1, trail_cur$p_win)
  s <- tapply(w - trail_cur$p_win, trail_cur$team, sum)
  max(s) - min(s)
})
obs_cur_trail <- meas_cur[meas_cur$state == "trailing", ]
obs_range <- max(obs_cur_trail$wins_over_expected) - min(obs_cur_trail$wins_over_expected)

# Tier rule (owner, 2026-12-09) applied to each measure: the within-season
# crossing in trailing (leading) games decides the tier.
qualifies <- summ[summ$state %in% c("trailing", "leading"), ]
qualifies$best_r_any_n <- vapply(seq_len(nrow(qualifies)), function(i) {
  w <- curves[[paste(qualifies$state[i], qualifies$measure[i], sep = ".")]]$within
  max(w$r, na.rm = TRUE)
}, numeric(1))
qualifies$tier_possible <- ifelse(!is.na(qualifies$within_cross_0.7), "ranked",
                            ifelse(!is.na(qualifies$within_cross_0.5), "early_read", "hidden"))

# ---- Elo seed for the season in progress ----------------------------------------
seed_2027 <- attr(elo, "seeds")[[as.character(CURRENT)]]

# ---- Write ------------------------------------------------------------------------------
r4 <- function(x) if (is.numeric(x)) round(x, 4) else x
df_rows <- function(d) { d[] <- lapply(d, r4); d }
res <- list(
  study = "halftime_comebacks", issue = "front-office#380",
  generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
  source_commit = tryCatch(system("git rev-parse HEAD", intern = TRUE), error = function(e) NA),
  runtime_minutes = NA,
  seasons = list(fit = PAST, displayed = CURRENT, elo_carry_only = c(2016L, 2020L),
                 note = "hoopR end-year numbering: 2027 is 2026-27."),
  bootstrap = list(resamples = BOOT, seed = 380L, unit = "team-season", min_keys = HC_MIN_KEYS),
  coverage = df_rows(coverage),
  model = list(terms = HC_TERMS, win = as.list(r4(fit$win)), margin = as.list(r4(fit$margin)), margin_sd = r4(fit$margin_sd),
               games = fit$n_games, elo_seed_current = as.list(r4(seed_2027)),
               elo_rules = list(k = ELO_K, home_advantage = ELO_HOME_ADV, carry = ELO_CARRY,
                                points_per_margin_point = ELO_POINTS_PER_MARGIN_POINT)),
  calibration = list(
    past_loso = df_rows(cal_past), current = df_rows(cal_cur),
    line_past = as.list(r4(line_past)), line_current = as.list(r4(line_cur)),
    quick_rule = list(sd_game = r4(quick_sd_game), trailing_predicted_past = r4(quick_past),
                      trailing_predicted_current = r4(quick_cur)),
    second_half_by_state = df_rows(sh_by_bin)),
  reliability = list(summary = df_rows(summ), year_to_year = df_rows(yty), strength_correlation = df_rows(strength_r),
                     qualifies = df_rows(qualifies[, c("state", "measure", "within_cross_0.5", "within_cross_0.7",
                                                       "best_r_any_n", "tier_possible")]),
                     curves = lapply(curves, function(cv) list(state = cv$state, measure = cv$measure,
                                                                within = df_rows(cv$within), across = df_rows(cv$across)))),
  chance = list(current_trailing_range_observed = r4(obs_range),
                current_trailing_range_chance_median = r4(stats::median(sim_range)),
                current_trailing_range_chance_p90 = r4(stats::quantile(sim_range, 0.9, names = FALSE)),
                share_of_chance_ranges_at_or_above_observed = r4(mean(sim_range >= obs_range))),
  current_teams = df_rows(meas_cur),
  past_team_seasons = df_rows(meas_past)
)
res$runtime_minutes <- round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1)
dir.create(dirname(OUT_JSON), recursive = TRUE, showWarnings = FALSE)
writeLines(jsonlite::toJSON(res, auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null", dataframe = "rows"), OUT_JSON)
saveRDS(list(res = res, tg = tg, loso = loso, cur = cur), file.path(DATA_DIR, "study_objects.rds"))
message("wrote ", OUT_JSON, " in ", res$runtime_minutes, " min")
print(coverage); print(cal_past); print(cal_cur); print(line_past); print(line_cur)
print(summ); print(yty); print(strength_r); print(qualifies[, c("state", "measure", "best_r_any_n", "tier_possible")])
cat("quick rule trailing predicted past/current:", quick_past, quick_cur, "\n")
cat("chance range observed", obs_range, "median", stats::median(sim_range), "p(>=obs)", mean(sim_range >= obs_range), "\n")
