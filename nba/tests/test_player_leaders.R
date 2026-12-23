# ==============================================================================
# tests/test_player_leaders.R - league leaders panel (NBA_analytics#254)
#
# Offline (no cache, no network):
#   1. config.R minimums match the owner's #253 decisions exactly
#   2. scaling: required = minimum x team games played / 82 (non-games cards);
#      per-game cards use the NBA 70% rule: games >= 0.70 x team games played
#   3. ranking: highest leads, lowest leads for turnovers / turnover rate, ties
#   4. qualifying uses the scaled bar of the player's CURRENT team (traded player)
#   5. rate formulas (Basketball Reference, as in the study) on a hand fixture
#   6. RAPM: a past-season fit is never shown; a current-season fit needs both sides
#   7. ESPN game summary parsing (saved fixture) gives the box-score rows
#   8. evening refresh: success adds the game; a failed fetch leaves the leaders
#      file byte-identical while final-score patching still happens; re-run no-op
#
# Usage: Rscript tests/test_player_leaders.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)

failures <- 0L; passes <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) { passes <<- passes + 1L; cat(sprintf("  PASS  %s\n", label)) }
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
near <- function(a, b, tol = 1e-6) isTRUE(all(abs(a - b) < tol))

Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
ple <- new.env(parent = globalenv())
suppressMessages(sys.source(file.path(REPO_ROOT, "build_player_leaders.R"), envir = ple))
Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN")

# ---------------------------------------------------------------------------
cat("1. config.R minimums (owner decisions, #253)\n")
expect <- c(LEADERS_MIN_GAMES_PTS = 10, LEADERS_MIN_GAMES_REB = 10, LEADERS_MIN_GAMES_AST = 10,
            LEADERS_MIN_GAMES_TOV = 20, LEADERS_MIN_GAMES_FG3M = 20, LEADERS_MIN_GAMES_OREB = 20,
            LEADERS_MIN_GAMES_BLK = 20, LEADERS_MIN_GAMES_STL = 30,
            LEADERS_MIN_FTA_FT_PCT = 250, LEADERS_MIN_FGA_FG_PCT = 250, LEADERS_MIN_FG3A_FG3_PCT = 150,
            LEADERS_MIN_MINUTES_USG_PCT = 250, LEADERS_MIN_MINUTES_AST_PCT = 250,
            LEADERS_MIN_MINUTES_ORB_PCT = 400, LEADERS_MIN_MINUTES_DRB_PCT = 400,
            LEADERS_MIN_MINUTES_TOV_PCT = 1000, LEADERS_MIN_MINUTES_EFG_PCT = 1000,
            LEADERS_MIN_MINUTES_TS_PCT = 1000, LEADERS_MIN_POSS_PER_SIDE_RAPM = 2000,
            LEADERS_FULL_SEASON_GAMES = 82, LEADERS_MIN_GAMES_SHARE_PCT = 70)
for (k in names(expect)) ok(sprintf("%s = %s", k, expect[[k]]), identical(as.numeric(get(k, envir = ple)), expect[[k]]))
ok("study source commit", identical(ple$LEADERS_STUDY_SOURCE_COMMIT, "d340cfdf247cb4876228d7a5f917cac0cba60de9"))
ok("21 cards, every stat names an existing config constant",
   length(ple$PL_STATS) == 21L && all(vapply(ple$PL_STATS, function(s) exists(s$min, envir = ple), logical(1))))
ok("noise notes on 3P%, eFG%, TS% and the three RAPM cards only",
   setequal(names(Filter(function(s) s$noise, ple$PL_STATS)),
            c("fg3_pct", "efg_pct", "ts_pct", "orapm", "drapm", "total_rapm")))
ok("lowest leads only for turnovers and turnover rate",
   setequal(names(Filter(function(s) s$lower_is_better, ple$PL_STATS)), c("tov", "tov_pct")))

# ---------------------------------------------------------------------------
cat("2. scaling\n")
ok("FT% bar after 41 team games is 125 attempts", near(ple$pl_required(250, 41), 125))
ok("17 team games: 10-game bar is 10*17/82", near(ple$pl_required(10, 17), 10 * 17 / 82))
ok("82 team games: full bar", near(ple$pl_required(1000, 82), 1000))
ok("70% rule: 24 team games -> 16.8 games required", near(ple$pl_required_share(24), 16.8))
ok("70% rule: full-season minimum is 58 of 82", identical(ple$pl_minimum(ple$PL_STATS$pts), 58))
games_cards <- Filter(function(s) s$unit == "games", ple$PL_STATS)
ok("70% rule covers the 8 per-game cards",
   setequal(vapply(games_cards, `[[`, "", "key"), c("pts", "fg3m", "ast", "tov", "reb", "oreb", "stl", "blk")) &&
     all(vapply(games_cards, function(s) identical(s$min, "LEADERS_MIN_GAMES_SHARE_PCT"), logical(1))))
ok("non-games cards keep the scaled bar", identical(ple$pl_minimum(ple$PL_STATS$ft_pct), 250) &&
   near(ple$pl_card_required(ple$PL_STATS$ft_pct, 250, 41), 125))
c70 <- data.frame(player_id = c("x", "y", "z"), player = c("X", "Y", "Z"), team = "BOS", position = "G",
                  value = c(30, 20, 10), sample = c(16, 17, 24), team_games_played = 24, stringsAsFactors = FALSE)
card70 <- ple$pl_card(ple$PL_STATS$pts, c70, "2026-12-06")
ok("70% rule at 24 team games: 16 games out, 17 and 24 in",
   identical(vapply(card70$leaders$all, `[[`, "", "player"), c("Y", "Z")) &&
     identical(card70$minimum_rule, "share_of_team_games") && identical(card70$minimum_share_pct, 70L) &&
     identical(card70$minimum_full_season, 58))
ok("exactly 70% qualifies (7 of 10 team games)",
   length(ple$pl_card(ple$PL_STATS$pts, transform(c70[1, ], sample = 7, team_games_played = 10), "x")$leaders$all) == 1L)

# ---------------------------------------------------------------------------
cat("3-4. ranking and qualifying\n")
st_pts <- ple$PL_STATS$pts
cand <- data.frame(player_id = c("a", "b", "c", "d", "e"), player = c("A", "B", "C", "D", "E"),
                   team = "BOS", position = c("G", "F", "C", "PG", "G-F"),
                   value = c(20, 25, 25, 30, 18), sample = c(30, 30, 30, 28, 30),
                   team_games_played = 41, stringsAsFactors = FALSE)
# 70% rule: bar = 0.70 * 41 = 28.7 games: d (28 games) does not qualify.
cd <- ple$pl_card(st_pts, cand, "2026-11-23")
ranks <- vapply(cd$leaders$all, `[[`, 0L, "rank"); who <- vapply(cd$leaders$all, `[[`, "", "player")
ok("non-qualifier excluded below 70% of team games", !("D" %in% who) && cd$qualified_count$all == 4L)
ok("highest leads, ties share rank and list by name", identical(who, c("B", "C", "A", "E")) && identical(ranks, c(1L, 1L, 3L, 4L)))
ok("position filter lists: G gets A and E (G-F -> G), F gets B, C gets C",
   identical(vapply(cd$leaders$G, `[[`, "", "player"), c("A", "E")) &&
     identical(vapply(cd$leaders$F, `[[`, "", "player"), "B") && cd$leaders$C[[1]]$rank == 1L)
ok("card carries through date, required and status ok",
   cd$through_date == "2026-11-23" && cd$status == "ok" && near(cd$leaders$all[[1]]$required, 28.7))
st_tov <- ple$PL_STATS$tov
cd2 <- ple$pl_card(st_tov, transform(cand, value = c(3, 1, 2, 0.5, 4), sample = c(30, 30, 30, 2, 30), minutes = 1000), "2026-11-23")
ok("turnovers: lowest leads", identical(vapply(cd2$leaders$all, `[[`, "", "player"), c("B", "C", "A", "E")))
cd3 <- ple$pl_card(st_pts, transform(cand, sample = 1), "2026-11-23")
ok("no qualifiers -> not_enough_games with the panel text and a reason",
   cd3$status == "not_enough_games" && cd3$status_text == "Not enough games yet" &&
     nzchar(cd3$null_reason) && length(cd3$leaders$all) == 0L)
ok("top 10 cap", length(ple$pl_card(st_pts, data.frame(player_id = as.character(1:15), player = sprintf("P%02d", 1:15),
   team = "BOS", position = "G", value = 1:15, sample = 50, team_games_played = 41), "x")$leaders$all) == 10L)

# Traded player: games for two teams; identity and bar follow the latest team.
g <- data.frame(game_id = c("1", "2", "3"), game_date = c("2026-11-01", "2026-11-02", "2026-11-05"),
                player_id = "t", player = "Traded", team_id = c("10", "10", "20"), team = c("BOS", "BOS", "NYK"),
                position = "G", min = 30, fgm = 5, fga = 10, fg3m = 1, fg3a = 3, ftm = 2, fta = 2,
                oreb = 1, dreb = 4, reb = 5, ast = 3, stl = 1, blk = 0, tov = 2, pts = 13,
                tm_min = 240, tm_fgm = 40, tm_fga = 85, tm_fta = 20, tm_tov = 14, tm_oreb = 10, tm_dreb = 33,
                opp_oreb = 11, opp_dreb = 32, stringsAsFactors = FALSE)
tot <- ple$pl_add_games(ple$pl_empty_totals(), g)
ok("traded player: 3 games summed, team follows the latest game", tot$games == 3 && tot$team == "NYK" && tot$team_id == "20")

# ---------------------------------------------------------------------------
cat("5. rate formulas (study definitions)\n")
share <- 30 / (240 / 5)
cards <- ple$pl_box_cards(tot, data.frame(team_id = c("10", "20"), team = c("BOS", "NYK"), games = c(82, 82)), "2026-11-05")
val <- function(k) { x <- Filter(function(c) c$key == k, cards)[[1]]; x$leaders$all }
# Minute bars at 82 games (90 minutes played) exclude rate cards; recompute directly.
v <- function(k) { st <- ple$PL_STATS[[k]]; st$num(tot) / st$den(tot) }
ok("eFG% = (FG + 0.5*3P)/FGA", near(v("efg_pct"), (15 + 1.5) / 30))
ok("TS% = PTS/(2*(FGA+0.44*FTA))", near(v("ts_pct"), 39 / (2 * (30 + 0.44 * 6))))
ok("TOV% = 100*TOV/(FGA+0.44*FTA+TOV)", near(v("tov_pct"), 100 * 6 / (30 + 0.44 * 6 + 6)))
ok("ORB% = 100*ORB*(TmMP/5)/(MP*(TmORB+OppDRB))", near(v("orb_pct"), 100 * 3 / (3 * share * (10 + 32))))
ok("DRB% = 100*DRB*(TmMP/5)/(MP*(TmDRB+OppORB))", near(v("drb_pct"), 100 * 12 / (3 * share * (33 + 11))))
ok("AST% = 100*AST/((MP/(TmMP/5))*TmFG - FG)", near(v("ast_pct"), 100 * 9 / (3 * share * 40 - 15)))
ok("USG% = 100*(FGA+0.44FTA+TOV)*(TmMP/5)/(MP*(TmFGA+0.44TmFTA+TmTOV))",
   near(v("usg_pct"), 100 * (30 + 0.44 * 6 + 6) / (3 * share * (85 + 0.44 * 20 + 14))))
ok("90 minutes is below the scaled 1,000-minute bar at 82 team games", length(val("ts_pct")) == 0L)
g_na <- g; g_na$tm_oreb[1] <- NA
tot_na <- ple$pl_add_games(ple$pl_empty_totals(), g_na)
cards_na <- ple$pl_box_cards(tot_na, data.frame(team_id = c("10", "20"), team = c("BOS", "NYK"), games = c(5, 5)), "x")
orb_na <- Filter(function(c) c$key == "orb_pct", cards_na)[[1]]
ok("missing team context -> no rate (not imputed), not ranked", tot_na$ctx_missing_games == 1 && length(orb_na$leaders$all) == 0L)

# ---------------------------------------------------------------------------
cat("6. RAPM\n")
tg <- data.frame(team_id = c("10", "20"), team = c("BOS", "NYK"), games = c(41, 41), stringsAsFactors = FALSE)
rapm <- data.frame(player_id = c("p1", "p2", "p3"), player_name = c("Traded", "Two", "Three"), team = c("NYK", "BOS", "BOS"),
                   off_possessions = c(1500, 900, 1200), def_possessions = c(1400, 1300, 990),
                   orapm = c(1, 2, 3), drapm = c(0.5, 1, 2), total_rapm = c(1.5, 3, 5),
                   season = 2026L, season_label = "2025-26", stringsAsFactors = FALSE)
rc <- ple$pl_rapm_cards(rapm, tg, tot, season = 2027L)
ok("past-season fit: every RAPM card empty with a no-fallback reason",
   all(vapply(rc, function(c) c$status == "not_enough_games" && grepl("does not fall back", c$null_reason), logical(1))))
rapm$season <- 2027L
# Qualifying is checked with every RAPM stat ranked (fixture minimums), so the
# reliability gate (section 6d) does not empty the cards.
ranked_rapm <- list(minimums = data.frame(key = c("orapm", "drapm", "total_rapm"), ranked_minimum = 1,
                                          early_read_minimum = 1, stringsAsFactors = FALSE),
                    curves = list())
rc2 <- ple$pl_rapm_cards(rapm, tg, tot, season = 2027L, ss_minimums = ranked_rapm)
# bar = 2000 * 41 / 82 = 1000 per side: p1 qualifies, p2 (900 off) and p3 (990 def) do not.
ok("current-season fit: 1,000 per side at 41 games, both sides required",
   identical(vapply(rc2$total_rapm$leaders$all, `[[`, "", "player"), "Traded"))

# ---------------------------------------------------------------------------
cat("6b. turnovers per game: 1,000-minute floor (owner decision, 2026-11-25)\n")
ok("config: LEADERS_MIN_MINUTES_TOV_PER_GAME is 1000", identical(as.integer(ple$LEADERS_MIN_MINUTES_TOV_PER_GAME), 1000L))
st_tov <- ple$PL_STATS[["tov"]]
cand_tov <- data.frame(player_id = c("a", "b", "c"), player = c("Low minutes", "Enough minutes", "Few games"),
                       team = "BOS", position = "G", value = c(0, 1.2, 0.5), sample = c(30, 30, 20),
                       minutes = c(100, 600, 900), team_games_played = 41, stringsAsFactors = FALSE)
# At 41 team games: 28.7 games (70%) and 500 minutes. "Low minutes" fails minutes, "Few games" fails games.
card_tov <- ple$pl_card(st_tov, cand_tov, "2026-11-23")
ok("tov: only the player past both bars qualifies",
   identical(vapply(card_tov$leaders$all, `[[`, "", "player"), "Enough minutes"))
ok("tov card carries the minutes bar", identical(card_tov$minimum_minutes_full_season, 1000) &&
   identical(card_tov$minimum_minutes_constant, "LEADERS_MIN_MINUTES_TOV_PER_GAME"))
card_pts <- ple$pl_card(ple$PL_STATS[["pts"]], cand_tov, "2026-11-23")
ok("other cards have no minutes bar", is.null(card_pts$minimum_minutes_full_season) &&
   identical(sort(vapply(card_pts$leaders$all, `[[`, "", "player")), c("Enough minutes", "Low minutes")))
card_none <- ple$pl_card(st_tov, cand_tov[1, ], "2026-11-23")
ok("empty tov card names both bars", grepl("1,000 minutes", card_none$null_reason))

cat("6c. leader RAPM fit is separate from the ensemble fit\n")
ok("RAPM cards name the leader cache file", grepl("rapm_ratings_leaders.rds", rc2$total_rapm$through_date_null_reason, fixed = TRUE))
tmpd <- tempfile("leaders_rapm_"); dir.create(tmpd)
fake <- file.path(tmpd, "engine.R")
writeLines(c("load_or_build_possession_cache <- function(season, force_refresh = FALSE) NULL",
             "estimate_rapm_from_possessions <- function(...) stop('must not be called')"), fake)
out_rds <- file.path(tmpd, "rapm_ratings_leaders.rds")
res <- suppressMessages(ple$pl_fit_leader_rapm(2027L, out_path = out_rds, engine = fake))
ok("no current-season possessions: no fit, no file, no error", is.null(res) && !file.exists(out_rds))
ok("autorun flag restored after the fit", !nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN")))
eng_src <- readLines(file.path(REPO_ROOT, "rapm_engine.R"))
ok("rapm_engine.R honours NBA_SKIP_STAGE_AUTORUN", any(grepl("NBA_SKIP_STAGE_AUTORUN", eng_src, fixed = TRUE)))

# ---------------------------------------------------------------------------
cat("6d. RAPM reliability gate (owner rule 2026-12-09; front-office#451)\n")
# Real study figures: web/public/data/leader_methodology.json (rapm$thresholds).
real_mins <- ple$pl_ss_minimums(refresh = TRUE)
ok("study file read", !is.null(real_mins))
rapm_r <- function(meas) real_mins$curves[[meas]]$r
ok("study: defensive and total RAPM never reach 0.5 split-half (hidden)",
   max(rapm_r("drapm"), na.rm = TRUE) < 0.5 && max(rapm_r("total_rapm"), na.rm = TRUE) < 0.5)
ok("study: offensive RAPM reaches 0.5 but not 0.7 (early read)",
   max(rapm_r("orapm"), na.rm = TRUE) >= 0.5 && max(rapm_r("orapm"), na.rm = TRUE) < 0.7)
big <- transform(rapm, off_possessions = 3000, def_possessions = 3000)
rc_real <- ple$pl_rapm_cards(big, tg, tot, season = 2027L, ss_minimums = real_mins)
all_rows <- function(cd) unlist(cd$leaders, recursive = FALSE)
ok("contract: no RAPM row carries a rank unless its stat is ranked (split-half >= 0.7)",
   all(vapply(rc_real, function(cd) cd$reliability_status == "ranked" ||
                all(vapply(all_rows(cd), function(r) is.null(r$rank), logical(1))), logical(1))))
ok("early read (orapm): rows listed, unranked, greyable, with a cited note",
   identical(rc_real$orapm$reliability_status, "early_read") && length(rc_real$orapm$leaders$all) == 3L &&
     grepl("0.52", rc_real$orapm$reliability_note, fixed = TRUE) && grepl("0.7", rc_real$orapm$reliability_note, fixed = TRUE))
ok("hidden (drapm, total_rapm): no rows in any list, qualifier counts kept, note cites the study's highest r",
   all(vapply(rc_real[c("drapm", "total_rapm")], function(cd)
     identical(cd$reliability_status, "hidden") && length(all_rows(cd)) == 0L && cd$qualified_count$all == 3L &&
       grepl("never reaches split-half agreement of 0.5", cd$reliability_note), logical(1))))
ok("hidden note figures come from the study curve",
   grepl(sprintf("%.2f", max(rapm_r("drapm"), na.rm = TRUE)), rc_real$drapm$reliability_note, fixed = TRUE))
no_fig <- list(minimums = real_mins$minimums[real_mins$minimums$key != "total_rapm", ],
               curves = real_mins$curves[setdiff(names(real_mins$curves), "total_rapm")])
rc_nf <- ple$pl_rapm_cards(big, tg, tot, season = 2027L, ss_minimums = no_fig)
ok("no study figure -> treated as below the bar (no rows, pending status, says so)",
   identical(rc_nf$total_rapm$reliability_status, "pending_335") && length(all_rows(rc_nf$total_rapm)) == 0L &&
     grepl("no split-half figure", rc_nf$total_rapm$reliability_note))
ok("box-score cards are not gated (no reliability_status field)",
   is.null(ple$pl_card(ple$PL_STATS$pts, cand, "2026-11-23")$reliability_status))
ok("JSON writes an unranked row's rank as null",
   grepl('"rank":null', ple$pl_json_text(list(x = rc_real$orapm$leaders$all[[1]])), fixed = TRUE))

# ---------------------------------------------------------------------------
cat("6e. RAPM through date = last game in the RAPM input (front-office#450)\n")
tmap <- c("1610612738" = "BOS", "1610612752" = "NYK", "1610612747" = "LAL")
poss <- data.frame(game_id = c("0022600001", "0022600001", "0022600002", "0022600003", "0012600001"),
                   offense_team_id = c("1610612738", "1610612752", "1610612752", "1610612738", "1610612738"),
                   defense_team_id = c("1610612752", "1610612738", "1610612747", "1610612752", "1610612747"),
                   stringsAsFactors = FALSE)
tgd <- data.frame(game_id = c("e1", "e1", "e2", "e2", "e3", "e3", "e4", "e4"),
                  game_date = c("2026-10-21", "2026-10-21", "2026-10-23", "2026-10-23",
                                "2026-11-02", "2026-11-02", "2026-11-05", "2026-11-05"),
                  team = c("BOS", "NY", "NY", "LAL", "NY", "BOS", "LAL", "BOS"),
                  opponent = c("NY", "BOS", "LAL", "NY", "BOS", "NY", "BOS", "LAL"), stringsAsFactors = FALSE)
td <- ple$pl_rapm_through_date(poss, tmap, tgd)
# Input: BOS-NYK twice, NYK-LAL once (the 001 preseason game is not in the fit).
# Box score also has a later BOS-LAL game (11-05) that is not in the input.
ok("through date is the last game in the input, not the last game played",
   identical(td$through_date, "2026-11-02") && td$games == 3L && td$matched == 3L)
td2 <- ple$pl_rapm_through_date(poss, tmap, tgd[tgd$game_id != "e3", ])
ok("a game that cannot be dated -> no through date", is.na(td2$through_date) && td2$matched == 2L)
tmpd2 <- tempfile("leaders_td_"); dir.create(tmpd2)
fit <- data.frame(player_id = "p", player_name = "X", season = 2027L, stringsAsFactors = FALSE)
st_out <- file.path(tmpd2, "r.rds")
stamped <- suppressMessages(ple$pl_stamp_rapm_through_date(fit, list(possessions = poss, team_map = tmap), tgd, st_out))
ok("fit stamped and the cache rewritten with the through date",
   identical(readRDS(st_out)$through_date, "2026-11-02") && identical(stamped$through_games_dated, 3L))
rapm_td <- transform(rapm, through_date = "2026-11-02")
rc_td <- ple$pl_rapm_cards(rapm_td, tg, tot, season = 2027L, ss_minimums = ranked_rapm)
ok("RAPM cards carry the stored through date and no null reason",
   all(vapply(rc_td, function(cd) identical(cd$through_date, "2026-11-02") && is.null(cd$through_date_null_reason), logical(1))))
ok("without a stored date: null date with a reason (the page then shows no date corner)",
   is.null(rc2$orapm$through_date) && grepl("no through date", rc2$orapm$through_date_null_reason))
ok("team box -> team-game rows with opponents",
   identical(names(ple$pl_team_game_dates(data.frame(game_id = 1, game_date = "2026-11-01", season_type = 2L,
     team_abbreviation = "GS", opponent_team_abbreviation = "NY"))), c("game_id", "game_date", "team", "opponent")))

# ---------------------------------------------------------------------------
cat("6f. one display identity per player on every card (front-office#451)\n")
tot_id <- data.frame(player_id = c("3945274", "4065648", "1", "2"),
                     player = c("Luka Doncic", "Jaren Jackson Jr.", "Same Name", "Same Name"),
                     team = c("LAL", "MEM", "BOS", "NYK"), position = c("G", "F", "C", "G"),
                     stringsAsFactors = FALSE)
rapm_id <- data.frame(player_id = c("1629029", "1628991", "9", "8", "7"),
                      player_name = c("Luka Don\u010di\u0107", "Jaren Jackson Jr", "Same Name", "Same Name", "Nobody Here"),
                      team = c("LAL", "MEM", "NYK", "PHI", "BOS"), stringsAsFactors = FALSE)
id <- ple$pl_rapm_identity(rapm_id, tot_id)
ok("accented RAPM name maps to the box-score id, name and position",
   identical(id$player_id[1], "3945274") && identical(id$player[1], "Luka Doncic") && identical(id$position[1], "G"))
ok("suffix and punctuation differences still match", identical(id$player[2], "Jaren Jackson Jr.") && identical(id$position[2], "F"))
ok("a shared name is settled by team; unsettled stays unmatched",
   identical(id$player_id[3], "2") && !id$matched[4] && identical(id$player_id[4], "8"))
ok("no box-score match keeps the fit's identity with no position",
   !id$matched[5] && identical(id$player[5], "Nobody Here") && is.na(id$position[5]))

# ---------------------------------------------------------------------------
cat("7. ESPN summary parsing\n")
fx <- jsonlite::fromJSON(file.path(REPO_ROOT, "tests", "fixtures", "espn_summary_401910036.json"), simplifyVector = FALSE)
er <- ple$pl_game_rows_from_espn(fx, "401910036", "2026-11-23")
mem <- er$players[er$players$team == "MEM", ]
ok("two teams, players who played only", nrow(er$teams) == 2L && all(!is.na(er$players$min)))
ok("MEM player sums match the team box (39-81 FG, 24 FTA)", sum(mem$fgm) == 39 && sum(mem$fga) == 81 && sum(mem$fta) == 24)
ok("team context attached (opponent rebounds, team minutes)", all(!is.na(er$players$opp_dreb)) && all(er$players$tm_min > 0))
ok("bad summary stops", inherits(tryCatch(ple$pl_game_rows_from_espn(list(), "x", "d"), error = function(e) e), "error"))

# ---------------------------------------------------------------------------
cat("8. evening refresh (tools/refresh_live_results.R)\n")
source(file.path(REPO_ROOT, "tools", "refresh_live_results.R"))
d <- tempfile("plr_"); dir.create(d)
m <- data.frame(game_id = c("401910036", "777"), game_date = c("2026-11-23", "2026-11-23"),
                home_team = c("CHA", "BOS"), away_team = c("MEM", "NYK"), is_completed = c(TRUE, FALSE),
                home_score = c(100L, NA), away_score = c(110L, NA), actual_margin = c(-10L, NA),
                actual_winner = c("MEM", NA), predicted_winner = c("MEM", "BOS"), prediction_correct = c(TRUE, NA),
                slate = 1L, stringsAsFactors = FALSE)
p <- list(completed_games = 1L, pending_games = 1L, matchups = m,
          slates = data.frame(slate = 1L, graded_total = 1L, correct_total = 1L, accuracy_pct = 100))
mp <- file.path(d, "matchups_slates.json")
writeLines(jsonlite::toJSON(p, auto_unbox = TRUE, na = "null", pretty = TRUE), mp)
lp <- file.path(d, "player_leaders.json")
empty_payload <- ple$pl_build_payload(ple$pl_empty_totals(),
  data.frame(team_id = character(0), team = character(0), games = numeric(0), stringsAsFactors = FALSE),
  character(0), list(), list(player_box = "fixture"))
ple$pl_write_payload(empty_payload, lp)
bytes_before <- readBin(lp, "raw", file.info(lp)$size)
scores <- function(dates) data.frame(game_id = "777", is_final = TRUE, home_score = 101L, away_score = 99L)

# Failure path: summary fetch fails -> scores patched, leaders file untouched.
r_fail <- suppressWarnings(refresh_live_results(dates = "2026-11-23", payload_path = mp, fetcher = scores,
                                                summary_fetcher = function(id) NULL, today = as.Date("2026-11-24")))
ok("fetch failure: final score still patched", r_fail$n_changed == 1L && !is.null(r_fail$file))
ok("fetch failure: leaders status reports it and file is byte-identical",
   grepl("^fetch_failed", r_fail$leaders$status) && is.null(r_fail$leaders$file) &&
     identical(readBin(lp, "raw", file.info(lp)$size), bytes_before))
r_err <- refresh_live_results(dates = "2026-11-23", payload_path = mp, fetcher = scores,
                              summary_fetcher = function(id) stop("boom"), today = as.Date("2026-11-24"))
ok("fetcher error is caught; leaders untouched", grepl("^error", r_err$leaders$status) &&
     identical(readBin(lp, "raw", file.info(lp)$size), bytes_before))

# Success path: both games now final; 401910036 parses from the fixture, 777 has none -> all or nothing.
r_partial <- suppressWarnings(refresh_live_results(dates = "2026-11-23", payload_path = mp, fetcher = scores,
  summary_fetcher = function(id) if (id == "401910036") fx else NULL, today = as.Date("2026-11-24")))
ok("one of two summaries missing: all or nothing, file untouched",
   grepl("^fetch_failed: 777", r_partial$leaders$status) && identical(readBin(lp, "raw", file.info(lp)$size), bytes_before))
pm <- jsonlite::fromJSON(mp); pm$matchups$is_completed[pm$matchups$game_id == "777"] <- FALSE
pm$matchups$game_id[pm$matchups$game_id == "777"] <- "778"
writeLines(jsonlite::toJSON(pm, auto_unbox = TRUE, na = "null", pretty = TRUE), mp)
r_ok <- refresh_live_results(dates = character(0), payload_path = mp, fetcher = scores,
                             summary_fetcher = function(id) fx, today = as.Date("2026-11-24"))
out <- jsonlite::fromJSON(lp, simplifyVector = FALSE)
pts <- Filter(function(c) c$key == "pts", out$cards)[[1]]
ok("success: game added, through date set, cards rebuilt",
   r_ok$leaders$status == "updated" && r_ok$leaders$n_games == 1L && out$through_date == "2026-11-23" &&
     identical(unlist(out$season_totals$game_ids), "401910036") && pts$status == "ok")
ok("success: team games played counted once per team", all(unlist(out$season_totals$team_games$games) == 1))
r_again <- refresh_live_results(dates = character(0), payload_path = mp, fetcher = scores,
                                summary_fetcher = function(id) stop("must not be called"), today = as.Date("2026-11-24"))
ok("re-run: up to date, nothing fetched", r_again$leaders$status == "up_to_date")
ok("log line names the windows outcome (skipped_old_schema / skipped_error nights show up)",
   exists(".rlr_leaders_log_line") &&
     identical(.rlr_leaders_log_line(list(status = "updated", n_games = 2L, file = "x/player_leaders.json", windows = "skipped_error")),
               "League leaders: updated (2 game(s) added), rewrote player_leaders.json; windows skipped_error") &&
     identical(.rlr_leaders_log_line(list(status = "up_to_date", n_games = 0L, file = NULL)),
               "League leaders: up_to_date (0 game(s) added)") &&
     grepl("windows skipped_old_schema$", .rlr_leaders_log_line(list(status = "updated", n_games = 1L, file = "p.json",
                                                                       windows = "skipped_old_schema"))))
ok("no leaders file -> nothing to patch", refresh_live_results(dates = character(0), payload_path = mp,
   leaders_path = file.path(d, "absent.json"), today = as.Date("2026-11-24"))$leaders$status == "no_file")

# Payload text carries no betting vocabulary.
txt <- ple$pl_json_text(out)
ok("no betting terms in the payload",
   !grepl("\\b(lines?|spreads?|picks?|props?|wagers?|edges?|bets?|betting|sportsbook|moneyline|parlay)\\b", txt, ignore.case = TRUE))

# ---------------------------------------------------------------------------
cat("9. methods.windows: the game windows' qualifying rules (leaders windows Task 7)\n")
mw <- ple$pl_methods()$windows
ok("methods.windows: values come from the HP_* constants",
   is.list(mw) && identical(mw$min_minutes_per_game, ple$HP_MIN_MPG) && identical(mw$active_days, ple$HP_ACTIVE_DAYS) &&
     identical(mw$opens_after_league_games, ple$HP_MIN_LEAGUE_GAMES) && identical(mw$games, ple$HP_WINDOWS))
ok("methods.windows: the rule text names 15 minutes, 14 days and 150 league games",
   grepl(sprintf("%s+ minutes a game", format(ple$HP_MIN_MPG)), mw$qualifying_text, fixed = TRUE) &&
     grepl(sprintf("in the last %d days", ple$HP_ACTIVE_DAYS), mw$qualifying_text, fixed = TRUE) &&
     grepl(sprintf("after %d league games", ple$HP_MIN_LEAGUE_GAMES), mw$opens_text, fixed = TRUE))
ok("methods.windows: says the windows describe games already played",
   grepl("games already played", mw$description, fixed = TRUE))
ok("methods.windows: no forecasting words",
   !grepl("predict|hot|trend|forecast", paste(unlist(mw), collapse = " "), ignore.case = TRUE))
ok("methods.windows: no early-read text without the reliability file's bars", is.null(mw$early_read_text))
ok("methods.windows: the description names the HP_WINDOWS sizes",
   grepl(sprintf("The Last %s games options", ple$pl_join_and(ple$HP_WINDOWS)), mw$description, fixed = TRUE))
mw7 <- ple$pl_window_methods(windows = c(3L, 7L, 12L, 20L))
ok("methods.windows: the description follows the window sizes passed in",
   grepl("The Last 3, 7, 12 and 20 games options", mw7$description, fixed = TRUE) &&
     !grepl("5, 9 and 18", mw7$description, fixed = TRUE) && identical(mw7$games, c(3L, 7L, 12L, 20L)))
ok("pl_join_and: one and two items", identical(ple$pl_join_and(9L), "9") && identical(ple$pl_join_and(c(5L, 9L)), "5 and 9"))
bars <- list(ranked = 0.7, early_read = 0.5)
mwb <- ple$pl_methods(list(bars = bars))$windows
ok("methods.windows: early_read_text and bars from the reliability file",
   identical(mwb$ranked_bar, 0.7) && identical(mwb$early_read_bar, 0.5) &&
     grepl("0.50", mwb$early_read_text, fixed = TRUE) && grepl("0.70", mwb$early_read_text, fixed = TRUE))
ok("methods.windows: early_read_text changes with the file's bars",
   grepl("0.60", ple$pl_methods(list(bars = list(ranked = 0.8, early_read = 0.6)))$windows$early_read_text, fixed = TRUE))

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
