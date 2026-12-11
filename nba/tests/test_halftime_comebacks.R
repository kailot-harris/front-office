# ==============================================================================
# tests/test_halftime_comebacks.R - R/halftime_comebacks.R (front-office#380)
#
# Synthetic inputs only; no network, no cache. Checks the halftime state read
# from play-by-play, the two-row team-game table, the mirror symmetry and
# calibration of the expectation, the team measures, the deficit bins, the
# split-half reliability method (#253 / #335) and the published file's shape.
#
# Usage: Rscript tests/test_halftime_comebacks.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "R", "elo.R"))
source(file.path(REPO_ROOT, "R", "halftime_comebacks.R"))

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

# ---- hc_game_states ---------------------------------------------------------------
mk_play <- function(gid, per, seq, hs, as, st = 2L, date = "2025-01-01")
  data.frame(game_id = gid, season_type = st, period_number = per, home_score = hs, away_score = as,
             sequence_number = as.character(seq), game_date = date, home_team_abbrev = "BOS",
             away_team_abbrev = "NY", stringsAsFactors = FALSE)
pbp <- rbind(
  mk_play("1", 1, 1, 0, 0), mk_play("1", 2, 9, 50, 55), mk_play("1", 2, 10, 52, 55),
  mk_play("1", 3, 11, 60, 60), mk_play("1", 4, 20, 101, 99),
  # sequence numbers as text must sort numerically ("100" after "99")
  mk_play("2", 2, 99, 40, 48), mk_play("2", 2, 100, 40, 50), mk_play("2", 4, 200, 90, 95),
  # only two periods: dropped
  mk_play("3", 1, 1, 10, 12), mk_play("3", 2, 2, 30, 28),
  # tied final: dropped
  mk_play("4", 2, 1, 50, 50), mk_play("4", 4, 2, 100, 100),
  # playoffs: ignored
  mk_play("5", 2, 1, 50, 40, st = 3L), mk_play("5", 4, 2, 100, 90, st = 3L))
gs <- hc_game_states(pbp)
ok("game states keep two regular-season games", identical(sort(gs$game_id), c("1", "2")))
ok("halftime score is the last play of period 2", gs$ht_home[gs$game_id == "1"] == 52 && gs$ht_away[gs$game_id == "1"] == 55)
ok("sequence numbers sort as numbers", gs$ht_away[gs$game_id == "2"] == 50)
ok("final score is the last play", gs$final_home[gs$game_id == "1"] == 101)
ok("dropped counts are reported", attr(gs, "dropped")$no_second_half == 1 && attr(gs, "dropped")$tied_final == 1)
# Late-appended rows with stale scores after the marker plays (ESPN feed quirk).
mk_typed <- function(gid, per, seq, hs, as, type) { x <- mk_play(gid, per, seq, hs, as); x$type_text <- type; x }
late <- rbind(mk_typed("9", 1, 1, 0, 0, "Jump Ball"), mk_typed("9", 2, 50, 55, 50, "End Period"),
              mk_typed("9", 2, 51, 40, 38, "Substitution"), mk_typed("9", 4, 100, 110, 105, "End Game"),
              mk_typed("9", 4, 101, 94, 88, "Substitution"))
gl <- hc_game_states(late)
ok("marker rows win over late rows with stale scores",
   gl$ht_home == 55 && gl$ht_away == 50 && gl$final_home == 110 && gl$final_away == 105)
ok("missing columns stop", inherits(try(hc_game_states(pbp[, -1]), silent = TRUE), "try-error"))

# ---- hc_team_games ----------------------------------------------------------------
gs$season <- 2025L
elo <- data.frame(game_id = c("1", "2"), home_elo_pre = c(1600, 1500), away_elo_pre = c(1544, 1500))
tg <- hc_team_games(gs, elo, neutral_ids = "2")
ok("two rows per game", nrow(tg) == 4)
b1 <- tg[tg$game_id == "1" & tg$team == "BOS", ]; n1 <- tg[tg$game_id == "1" & tg$team == "NY", ]
ok("halftime margin from each side", b1$ht_margin == -3 && n1$ht_margin == 3)
ok("second-half margin = final - halftime", b1$sh_margin == 5 && b1$final_margin == 2)
ok("trailing team that won is a comeback win", b1$state == "trailing" && b1$win == 1 && n1$state == "leading" && n1$win == 0)
ok("pre-game margin includes home court", abs(b1$pre_margin - (1600 - 1544 + 100) / 28) < 1e-9 &&
     abs(n1$pre_margin + b1$pre_margin) < 1e-9)
ok("neutral site has no home court", all(tg$venue_sign[tg$game_id == "2"] == 0) &&
     all(tg$pre_margin[tg$game_id == "2"] == 0) && all(tg$venue[tg$game_id == "2"] == "neutral"))

# ---- Elo chain --------------------------------------------------------------------
res <- data.frame(season = c(2024, 2024, 2025), game_id = c("a", "b", "c"),
                  game_date = as.Date(c("2024-01-01", "2024-01-02", "2025-01-01")),
                  home = c("BOS", "NY", "BOS"), away = c("NY", "BOS", "NY"),
                  home_pts = c(110, 100, 100), away_pts = c(100, 90, 99), neutral = FALSE)
ep <- hc_elo_pregame(res)
ok("first season starts flat", all(ep$home_elo_pre[1] == 1500, ep$seed_method[1] == "flat_1500"))
ok("next season starts at the carry-over", ep$seed_method[3] == "prior_season_carry_0.75" &&
     abs(ep$home_elo_pre[3] - attr(ep, "seeds")[["2025"]][["BOS"]]) < 1e-9)

# ---- Expectation: symmetry and calibration ---------------------------------------------
set.seed(1)
n <- 6000
teams <- sprintf("T%02d", 1:30)
h <- sample(teams, n, TRUE); a <- vapply(h, function(x) sample(setdiff(teams, x), 1), "")
pre <- rnorm(n, 0, 4); ht <- round(rnorm(n, pre / 2, 8)); ht[ht == 0] <- 1
sh <- round(0.5 * (pre + 2.5) - 0.1 * ht + rnorm(n, 0, 9)); fin <- ht + sh; fin[fin == 0] <- 1
sim_states <- data.frame(game_id = as.character(seq_len(n)), game_date = as.Date("2024-10-20") + seq_len(n) %/% 15,
                         home = h, away = a, ht_home = 50 + ht, ht_away = 50, final_home = 100 + fin, final_away = 100,
                         periods = 4L, season = rep(c(2023L, 2024L), each = n / 2), stringsAsFactors = FALSE)
sim_elo <- data.frame(game_id = sim_states$game_id, home_elo_pre = 1500 + 28 * pre - 100, away_elo_pre = 1500)
stg <- hc_team_games(sim_states, sim_elo)
fit <- hc_fit(stg)
pr <- hc_predict(fit, stg)
pairs <- split(pr, pr$game_id)
ok("the two chances to win add to 1", max(vapply(pairs, function(p) abs(sum(p$p_win) - 1), 0)) < 1e-9)
ok("the two expected second-half margins add to 0", max(vapply(pairs, function(p) abs(sum(p$exp_sh)), 0)) < 1e-9)
ok("fit uses one row per game", fit$n_games == n)
cal <- hc_calibration(pr)
ok("calibration table has all + four bins", identical(cal$bin, c("all", HC_BIN_LABELS)))
ok("in-sample trailing win rate matches prediction within 1 point",
   abs(cal$actual_win_rate[1] - cal$predicted_win_rate[1]) < 0.01)
lo <- hc_predict_loso(stg)
ok("leave-one-season-out predicts every row", nrow(lo) == nrow(stg) && !anyNA(lo$p_win))
cl <- hc_calibration_line(lo)
ok("calibration slope near 1 out of sample", abs(cl[["slope"]] - 1) < 0.15)

# ---- Deficit bins and measures -----------------------------------------------------------
ok("deficit bins", identical(hc_deficit_bin(c(-1, -5, -6, -10, -11, -15, -16, -40, 0, 3)),
                             c("1-5", "1-5", "6-10", "6-10", "11-15", "11-15", "16+", "16+", NA, NA)))
m <- hc_team_measures(pr, "trailing")
tr <- pr[pr$state == "trailing", ]
ok("trailing games counted once per team-season", sum(m$games) == nrow(tr))
ok("wins over expected = wins - sum of chances",
   abs(sum(m$wins_over_expected) - (sum(tr$win) - sum(tr$p_win))) < 1e-8)
ml <- hc_team_measures(pr, "leading")
ok("leading measures cover leading games", sum(ml$games) == sum(pr$state == "leading") && all(ml$state == "leading"))

# ---- Split-half (#253 / #335 method) -------------------------------------------------------
mk_gv <- function(trait_sd, noise_sd, keys = 60, games = 20, seed = 2) {
  set.seed(seed)
  do.call(rbind, lapply(seq_len(keys), function(k) {
    data.frame(key = sprintf("k%03d", k), game_date = as.Date("2025-01-01") + sample(games),
               game_id = sprintf("g%03d_%02d", k, seq_len(games)),
               value = rnorm(1, 0, trait_sd) + rnorm(games, 0, noise_sd))
  }))
}
hv <- hc_halves(data.frame(key = "x", game_date = as.Date("2025-01-01") + c(3, 1, 2, 4),
                           game_id = c("c", "a", "b", "d"), value = c(30, 10, 20, 40)))
ok("odd games (date order) form half A", identical(hv$x$A, c(10, 20)) && identical(hv$x$B, c(20, 30)))
strong <- hc_split_half(mk_gv(1, 0.1), 1:10)
noise  <- hc_split_half(mk_gv(0, 1), 1:10)
ok("a stable trait agrees across halves", all(strong$r > 0.9, na.rm = TRUE) && !anyNA(strong$r))
ok("pure noise does not", abs(mean(noise$r)) < 0.2)
ok("Spearman-Brown is 2r/(1+r)", all(abs(strong$r_sb - 2 * strong$r / (1 + strong$r)) < 1e-12))
short <- hc_split_half(mk_gv(1, 1, keys = 20), 1:5)
ok("points with fewer than 30 keys are dropped", all(is.na(short$r)) && all(short$keys == 20))
over <- hc_split_half(mk_gv(1, 1), c(5, 11))
ok("keys must reach n games in both halves", over$keys[1] == 60 && over$keys[2] == 0)
b <- hc_split_half(mk_gv(1, 1), 1:3, boot = 50)
ok("bootstrap limits bracket the estimate", all(b$r_lo <= b$r & b$r <= b$r_hi))
ok("crossing is the first n at the bar", hc_crossing(data.frame(n = 1:4, r = c(0.3, 0.55, 0.45, 0.72)), 0.5) == 2 &&
     hc_crossing(data.frame(n = 1:4, r = c(0.3, 0.55, 0.45, 0.72)), 0.7) == 4 &&
     is.na(hc_crossing(data.frame(n = 1:2, r = c(0.1, NA)), 0.5)))
gv_any <- hc_game_values(pr, "any", "sh_margin_over_expected")
ok("strength control uses every game not tied at the half", nrow(gv_any) == sum(pr$state != "tied"))

# ---- Year to year ------------------------------------------------------------------------
mm <- data.frame(season = rep(c(2024, 2025), each = 3), team = rep(c("A", "B", "C"), 2), v = c(1, 2, 3, 2, 4, 6))
yy <- hc_year_to_year(mm, "v", c("2024" = 2025))
ok("season-to-season pairs a team with itself", yy$pairs == 3 && abs(yy$r - 1) < 1e-12)

# ---- Published file (when present) ------------------------------------------------------
pub <- file.path(REPO_ROOT, "web", "public", "data", "halftime_comebacks.json")
if (file.exists(pub)) {
  txt <- paste(readLines(pub, warn = FALSE), collapse = "\n")
  j <- jsonlite::fromJSON(txt, simplifyVector = FALSE)
  ok("published file names its season and fit seasons", !is.null(j$season) && length(j$model$fit_seasons) >= 5)
  ok("published deficit table has four bins", length(j$deficit_table$current) == 5)
  ok("published reliability verdict is one of the tiers",
     all(vapply(j$reliability$measures, function(x) x$tier %in% c("ranked", "early_read", "hidden"), TRUE)))
  hidden <- all(vapply(j$reliability$measures, function(x) x$tier == "hidden", TRUE))
  ok("team figures only at the tier they earn", !hidden || length(j$teams) == 0)
  ok("no betting words in the published file",
     !grepl("\\b(bets?|betting|wagers?|moneyline|parlay|sportsbook|bookmaker|spreads?|over/under|vig)\\b", txt, ignore.case = TRUE))
}

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L) quit(status = 1L)
