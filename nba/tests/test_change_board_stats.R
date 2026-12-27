# ==============================================================================
# tests/test_change_board_stats.R - Change board stat definitions and box fields
# Usage: Rscript tests/test_change_board_stats.R
# ==============================================================================
f <- sub("^--file=", "", commandArgs(FALSE)[grepl("^--file=", commandArgs(FALSE))])
if (length(f) == 1L) setwd(file.path(dirname(normalizePath(f)), ".."))
passes <- 0L; failures <- 0L
ok <- function(label, cond) if (isTRUE(cond)) { passes <<- passes + 1L; cat("  PASS ", label, "\n") } else { failures <<- failures + 1L; cat("  FAIL ", label, "\n") }
source("R/hot_players.R"); source("R/change_board.R"); source("R/change_board_fields.R")

cat("\n[1] Definitions\n")
ok("stats in board order", identical(CB_STATS, c("pts", "reb", "oreb", "dreb", "ast", "fg3m", "blk", "tov", "ft_pct", "ts_pct", "usg")))
ok("windows 5, 9, 18", identical(CB_WINDOWS, c(5L, 9L, 18L)))
ok("no pra, no stl", !any(c("pra", "stl") %in% CB_STATS))
ok("only turnovers are better down", CB_STAT_DEFS$tov$better == "down" && all(vapply(CB_STAT_DEFS[setdiff(CB_STATS, "tov")], `[[`, "", "better") == "up"))
ok("labels", identical(unname(vapply(CB_STAT_DEFS, `[[`, "", "label")), c("Points", "Rebounds", "Offensive rebounds", "Defensive rebounds", "Assists",
   "Threes made", "Blocks", "Turnovers", "Free-throw %", "True shooting %", "Usage rate")))
ok("units and scales", all(vapply(CB_STAT_DEFS[1:8], function(x) x$unit == "per36" && x$scale == 36 && x$den == "min", logical(1))) &&
     all(vapply(CB_STAT_DEFS[9:11], function(x) x$unit == "pct" && x$scale == 100, logical(1))))
ok("rate numerators and denominators", identical(CB_STAT_DEFS$ft_pct[c("num", "den")], list(num = "ftm", den = "fta")) &&
     identical(CB_STAT_DEFS$ts_pct[c("num", "den")], list(num = "pts", den = "ts_den")) && identical(CB_STAT_DEFS$usg[c("num", "den")], list(num = "usg_num", den = "usg_den")))
ok("min_den: 20 attempts for free throws, ts_den 40 for true shooting, none for the rest (owner 2026-12-24)",
   CB_STAT_DEFS$ft_pct$min_den == 20 && CB_STAT_DEFS$ts_pct$min_den == 40 &&
     all(is.na(vapply(CB_STAT_DEFS[setdiff(CB_STATS, c("ft_pct", "ts_pct"))], `[[`, 0, "min_den"))))

cat("\n[1b] Hidden views (owner decision 2026-12-24, NBA_analytics#620)\n")
shown14 <- c("pts:9", "pts:18", "reb:9", "reb:18", "oreb:9", "dreb:5", "dreb:9", "dreb:18", "ast:5", "ast:9", "ast:18", "usg:5", "usg:9", "usg:18")
grid <- as.vector(outer(CB_STATS, CB_WINDOWS, paste, sep = ":"))
ok("CB_HIDDEN_VIEWS has 19 distinct entries", length(CB_HIDDEN_VIEWS) == 19L && !anyDuplicated(CB_HIDDEN_VIEWS))
ok("shown and hidden do not overlap, and together are CB_STATS x CB_WINDOWS", !length(intersect(CB_SHOWN_VIEWS, CB_HIDDEN_VIEWS)) &&
     setequal(c(CB_SHOWN_VIEWS, CB_HIDDEN_VIEWS), grid) && length(grid) == 33L)
ok("the shown set is the owner's 14 views (ft_pct:18 hidden on 2026-12-26)", setequal(CB_SHOWN_VIEWS, shown14) && length(CB_SHOWN_VIEWS) == 14L)
ok("windows 5, 9 and 18 each keep a shown stat; stats with none are fg3m, blk, tov, ft_pct, ts_pct",
   identical(cb_shown_windows(), c(5L, 9L, 18L)) && identical(setdiff(CB_STATS, unlist(lapply(CB_WINDOWS, cb_shown_stats))), c("fg3m", "blk", "tov", "ft_pct", "ts_pct")))
ok("shown stats per window, in board order", identical(cb_shown_stats(5L), c("dreb", "ast", "usg")) &&
     identical(cb_shown_stats(9L), c("pts", "reb", "oreb", "dreb", "ast", "usg")) &&
     identical(cb_shown_stats(18L), c("pts", "reb", "dreb", "ast", "usg")))
od <- jsonlite::fromJSON(file.path("docs", "research", "change_board_stats_owner_decision.json"))
od_views <- function(v) sub(" ", ":", v$view, fixed = TRUE)
ok("CB_SHOWN_VIEWS is exactly the owner decision record's final shown views (2026-12-26)",
   setequal(CB_SHOWN_VIEWS, sub(" ", ":", od$final$shown_views, fixed = TRUE)) && length(CB_SHOWN_VIEWS) == od$final$shown_n)
ok("... which are the rule's shown views less the one the owner hid; every other view is hidden",
   setequal(c(CB_SHOWN_VIEWS, sub(" ", ":", od$final$hidden_by_owner, fixed = TRUE)), od_views(od$shown_views)) &&
     setequal(CB_HIDDEN_VIEWS, c(od_views(od$hidden_views), sub(" ", ":", od$final$hidden_by_owner, fixed = TRUE))))
erv <- od$final$early_read_views
ok("CB_EARLY_READ_VIEWS: the record's early reads, with its real and fixed-denominator listings",
   setequal(names(CB_EARLY_READ_VIEWS), od_views(erv)) && length(CB_EARLY_READ_VIEWS) == od$final$early_read_n &&
     all(vapply(seq_len(nrow(erv)), function(i) { e <- CB_EARLY_READ_VIEWS[[od_views(erv[i, ])]]
       e[["real"]] == erv$real[i] && e[["chance"]] == erv$fixden[i] }, TRUE)))
ok("early reads are shown views; cb_view_early_read() finds them", all(names(CB_EARLY_READ_VIEWS) %in% CB_SHOWN_VIEWS) &&
     cb_view_early_read("dreb", 5L) && cb_view_early_read("oreb", 9L) && !cb_view_early_read("dreb", 18L) && !cb_view_early_read("pts", 9L))
ok("an allow-list entry that is not a stat:window pair stops with its name",
   grepl("do not exist: pts:7, ftpct:18", tryCatch({ cb_allowed_views(c("pts:9", "pts:7", "ftpct:18")); "no error" }, error = conditionMessage)))
ok("a stat or window missing from the allow-list is hidden by default",
   identical(cb_allowed_views(c("pts:9"), c(CB_ALL_VIEWS, "new:5")), "pts:9"))
ok("Hot Players' stats are unchanged", identical(names(HP_STATS), c("pra", "pts", "reb", "ast", "fg3m", "stl", "blk")))

cat("\n[2] Box fields\n")
TEAMS <- c("LAL", "BOS")
mk <- function(mins = c(48, 48)) {
  n <- 10L; tm <- rep(TEAMS, each = 5L); k <- rep(1:5, 2)
  data.frame(game_id = "g1", season = 2027L, season_type = 2L, game_date = "2026-10-21", athlete_id = as.character(100 + seq_len(n)),
             athlete_display_name = paste("P", seq_len(n)), team_abbreviation = tm, opponent_team_abbreviation = rev(tm),
             athlete_position_abbreviation = "G", minutes = rep(mins, each = 5L), did_not_play = FALSE, points = 10 + k, rebounds = 3, assists = 2,
             steals = 1, blocks = 0, three_point_field_goals_made = 1, field_goals_made = 3 + k, field_goals_attempted = 7 + 2 * k,
             free_throws_made = k, free_throws_attempted = 2 * k, offensive_rebounds = k, defensive_rebounds = 2, turnovers = k %% 3, stringsAsFactors = FALSE)
}
raw <- mk(); d0 <- hp_clean_box(raw)
d <- cb_box_fields(raw, d0)
ok("new columns present", all(c("fgm", "fga", "ftm", "fta", "oreb", "dreb", "tov", "ts_den", "usg_num", "usg_den") %in% names(d)) && nrow(d) == nrow(d0))
ok("hp_clean_box rows and columns are kept", identical(d[names(d0)], d0))
ok("counts matched on game and player", all(d$fga == raw$field_goals_attempted[match(d$id, raw$athlete_id)]) && all(d$tov == raw$turnovers[match(d$id, raw$athlete_id)]))
ok("ts_den = 2 * (fga + 0.44 * fta)", isTRUE(all.equal(d$ts_den, 2 * (d$fga + 0.44 * d$fta))))
ok("usg_num = fga + 0.44 * fta + tov", isTRUE(all.equal(d$usg_num, d$fga + 0.44 * d$fta + d$tov)))
ok("usg_den is the team's usg_num sum at 48 of 240/5 minutes", isTRUE(all.equal(d$usg_den, ave(d$usg_num, d$team, FUN = sum))))
raw2 <- raw[nrow(raw):1, ]
ok("raw row order does not matter", identical(cb_box_fields(raw2, hp_clean_box(raw2))[names(d)], d[names(d)]))
raw3 <- mk(); raw3$minutes <- rep(c(20, 40, 50, 60, 70), 2); d3 <- cb_box_fields(raw3, hp_clean_box(raw3))
ok("usg_den scales with a player's minutes share", isTRUE(all.equal(d3$usg_den, ave(d3$usg_num, d3$team, FUN = sum) * d3$min / (ave(d3$min, d3$team, FUN = sum) / 5))))

raw4 <- mk(c(30, 48)); w <- NULL
d4 <- withCallingHandlers(cb_box_fields(raw4, hp_clean_box(raw4)), warning = function(x) { w <<- c(w, conditionMessage(x)); invokeRestart("muffleWarning") })
ok("a 150-minute team: NA usg_num and usg_den on every row of that team only", all(is.na(d4$usg_den[d4$team == "LAL"])) && all(is.na(d4$usg_num[d4$team == "LAL"])) && !anyNA(d4$usg_den[d4$team == "BOS"]) && !anyNA(d4$usg_num[d4$team == "BOS"]))
ok("and one warning naming team minutes and the count", length(w) == 1L && grepl("team minutes", w) && grepl("1 team-games", w))
ok("the short team's ts_den is still filled", !anyNA(d4$ts_den))
ok("a full game raises no warning", !inherits(tryCatch(cb_box_fields(raw, d0), warning = function(x) x), "warning"))

ok("a raw table without turnovers stops", grepl("box scores lack columns", tryCatch(cb_box_fields(raw[setdiff(names(raw), "turnovers")], d0), error = conditionMessage)))
rawn <- raw; rawn$free_throws_attempted[3] <- NA
ok("a missing count among played rows stops", grepl("missing values among played rows", tryCatch(cb_box_fields(rawn, hp_clean_box(rawn)), error = conditionMessage)))

rawd <- raw[1, ]; rawd$did_not_play <- TRUE; rawd$minutes <- 0
rawd[c("points", "field_goals_made", "field_goals_attempted", "free_throws_made", "free_throws_attempted", "offensive_rebounds", "defensive_rebounds", "turnovers")] <- 0
rawd <- rbind(rawd, raw)
ok("a repeated game and player (a did-not-play row ahead of the played one) stops instead of taking the first row's counts",
   grepl("repeat a game and player", tryCatch({ cb_box_fields(rawd, hp_clean_box(rawd)); "no error" }, error = conditionMessage)))

cat("\n[3] One test for per-minute and rate stats\n")
fails <- function(expr) inherits(try(expr, silent = TRUE), "try-error")
# Review Focus 4: pts over 9 and 18 games matches origin/main's per-minute code
# (fixture made by tests/fixtures/make_change_board_pts_regression.R).
fx <- readRDS("tests/fixtures/change_board_pts_regression.rds")
for (k in names(fx$cases)) {
  cs <- fx$cases[[k]]
  v <- cb_test_view(fx$inputs[[cs$data]], "pts", cs$n, cs$through, cs$seed)
  ok(sprintf("regression %s: same players, p, listed and change as main (%s)", k, substr(fx$made_from, 1, 8)),
     identical(v$id, cs$id) && identical(v$p, cs$p) && identical(v$listed, cs$listed) && identical(v$change, cs$change36))
}
ok("regression fixture lists someone (it is not trivially empty)", sum(vapply(fx$cases, function(cs) sum(cs$listed), 0)) > 0)

# Review Focus 1: games with den 0 inside the series.
pz <- cb_shuffle_p(num = c(1,0,2,0,1,0,3,0,1,0,2,1), den = c(2,0,3,0,2,0,4,0,2,0,3,2), n_recent = 3, seed = 1)
ok("zero denominators: p is finite and in (0, 1]", is.finite(pz) && pz > 0 && pz <= 1)
# Observed: game 4 recent (rate 1) against 0/2 earlier, change 1. Of the 4 one-game draws, game 3
# (den 0) has no recent rate and counts as a hit, game 4 ties; games 1 and 2 give |change| 0.5.
# So p is about 2/4; were the den-0 draw not a hit, about 1/4.
ph <- cb_shuffle_p(num = c(0, 0, 0, 1), den = c(1, 1, 0, 1), n_recent = 1, seed = 2, b = 4000L, b_more = 10L)
ok("a shuffled side with denominator 0 counts as a hit", abs(as.numeric(ph) - 0.5) < 0.04)
ok("an observed side with denominator 0 stops", fails(cb_shuffle_p(c(1, 1, 0), c(1, 1, 0), 1L, seed = 1)))
# Count-based zero-denominator hit rule (R/change_board.R, `none <- none | sp == 0 | sp == P0`).
# Fractional denominators chosen so that a draw putting all 4 games with den > 0 in the recent
# stretch leaves an earlier denominator of rounding noise (not 0), so the ratio test alone sees a
# finite change (22 / 81.3, below the observed 22 / 48.21) and would not count it a hit.
zden <- c(6.13, 26.96, rep(0, 8), 28.35, 19.86); znum <- c(0, 0, rep(0, 8), 10, 12)
zS <- matrix(rep(as.numeric(zden > 0), 3L), 3L, byrow = TRUE)
ok("fixture: the all-positive draw leaves a non-zero rounding remainder", sum(zden) - as.vector(zS %*% zden)[1L] != 0)
no_count <- cb_shuffle_p
body(no_count) <- parse(text = sub("none <- none | sp == 0 | sp == P0", "none <- none", paste(deparse(body(cb_shuffle_p)), collapse = "\n"), fixed = TRUE))[[1]]
ok("fixture: the copy without the count rule really lacks it", !identical(deparse(body(no_count)), deparse(body(cb_shuffle_p))))
pc <- cb_shuffle_p(znum, zden, 4L, seed = 5L, b = 20000L, b_more = 10L); pn <- no_count(znum, zden, 4L, seed = 5L, b = 20000L, b_more = 10L)
# 1 draw in choose(12, 4) = 495 puts all 4 positive games in the recent stretch: about 40 of 20,000.
ok("only the count rule makes the all-positive draw a hit (p higher with it, by about 1 in 495)",
   pc > pn && abs((as.numeric(pc) - as.numeric(pn)) - 1 / 495) < 0.0012)

ok("cb_rates is a ratio of sums", isTRUE(all.equal(cb_rates(c(1, 3, 2, 2), c(2, 4, 2, 4), c(FALSE, FALSE, TRUE, TRUE)), list(earlier = 4/6, recent = 4/6, change = 0))))

# Made-up cleaned rows with the box fields (columns as cb_box_fields() returns them).
D0 <- as.Date("2026-10-20")
sg <- function(id, n = 30L, min = 30, pts = 10, ftm = 2, fta = 4, tov = 2, usg_num = 12, usg_den = 60) {
  r <- function(x) rep_len(x, n)
  data.frame(season = 2027L, game_id = sprintf("%s-%03d", id, seq_len(n)), date = D0 + seq_len(n), id = id, name = id, team = "LAL",
             position = "G", min = r(min), pts = r(pts), reb = 4, ast = 3, fg3m = 1, stl = 1, blk = 0, pra = r(pts) + 7,
             fgm = 4, fga = 8, ftm = r(ftm), fta = r(fta), oreb = 1, dreb = 3, tov = r(tov), ts_den = 2 * (8 + 0.44 * r(fta)),
             usg_num = r(usg_num), usg_den = r(usg_den), stringsAsFactors = FALSE)
}
thr <- D0 + 30
# Review Focus 2: FTA 0 in each of the last 5 games.
nofta <- sg("nofta", fta = c(rep(4, 25), rep(0, 5)), ftm = c(rep(2, 25), rep(0, 5)))
ftd <- rbind(nofta, sg("ok"))
ok("no free throws over the whole recent stretch: not eligible for ft_pct", !"nofta" %in% cb_eligible(ftd, 5L, thr, "ft_pct") && "ok" %in% cb_eligible(ftd, 5L, thr, "ft_pct"))
ok("... but still eligible for points", "nofta" %in% cb_eligible(ftd, 5L, thr, "pts"))
ok("default stat is pts (old calls still work)", identical(cb_eligible(ftd, 5L, thr), cb_eligible(ftd, 5L, thr, "pts")))
ok("min_den is passed through: 20 recent FTA needed, the player has 20", "ok" %in% cb_eligible(ftd, 5L, thr, "ft_pct", min_den = 20) &&
     !"ok" %in% cb_eligible(ftd, 5L, thr, "ft_pct", min_den = 20.5))
ok("min_den must be one number: NA_real_ is fine, logical NA, text and two numbers stop",
   identical(cb_eligible(ftd, 5L, thr, "ft_pct", min_den = NA_real_), cb_eligible(ftd, 5L, thr, "ft_pct")) &&
   grepl("min_den must be one number", tryCatch(cb_eligible(ftd, 5L, thr, "ft_pct", min_den = NA), error = conditionMessage)) &&
   fails(cb_eligible(ftd, 5L, thr, "ft_pct", min_den = "20")) && fails(cb_eligible(ftd, 5L, thr, "ft_pct", min_den = c(10, 20))) &&
   fails(cb_test_view(ftd, "ft_pct", 5L, thr, seed = 1L, min_den = numeric())))
ok("cb_test_view passes min_den through", nrow(cb_test_view(ftd, "ft_pct", 5L, thr, seed = 1L, min_den = 21)) == 0L &&
     nrow(cb_test_view(ftd, "ft_pct", 5L, thr, seed = 1L)) == 1L)
# a rate by hand, in percentage points: 2/4 earlier, 4/5 recent
ftr <- sg("ftr", ftm = c(rep(2, 21), rep(4, 9)), fta = c(rep(4, 21), rep(5, 9)))
vf <- cb_test_view(rbind(ftr, sg("ok")), "ft_pct", 9L, thr, seed = 1L)
ok("ft_pct in percentage points, ratio of sums", isTRUE(all.equal(unlist(vf[vf$id == "ftr", c("earlier", "recent", "change")], use.names = FALSE), c(50, 80, 30))))
ok("a rate view has the promised columns", identical(names(vf), c("id", "change", "earlier", "recent", "min_earlier", "min_recent", "p", "listed")))

# Turnovers: a planted rise is change > 0 (which list it goes in is Task 4's).
flat <- do.call(rbind, lapply(1:30, function(i) sg(sprintf("f%02d", i), tov = rep(c(1, 2, 3), length.out = 30 + i %% 3)[(i %% 3 + 1):(30 + i %% 3)])))
tv <- cb_test_view(rbind(flat, sg("tov", tov = c(rep(1, 21), rep(6, 9)))), "tov", 9L, thr, seed = 3L)
ok("a planted turnover rise has change > 0 and is listed", tv$change[tv$id == "tov"] > 0 && tv$listed[tv$id == "tov"] && sum(tv$listed) == 1L)

# Usage: games with NA usage (short team-games) are dropped for usage only, before the split.
us <- sg("us", usg_num = c(rep(10, 22), rep(20, 5), NA, NA, NA), usg_den = c(rep(50, 27), NA, NA, NA), pts = c(rep(10, 22), rep(10, 5), 30, 30, 30))
vu <- cb_test_view(rbind(us, sg("ok")), "usg", 5L, thr, seed = 1L)
ok("usage: the window is the last 5 games with usage (games 23-27), the NA games are skipped",
   isTRUE(all.equal(unlist(vu[vu$id == "us", c("earlier", "recent")], use.names = FALSE), c(20, 40))))
vp <- cb_test_view(rbind(us, sg("ok")), "pts", 5L, thr, seed = 1L)
ok("... and points still uses every game (the last 5 are games 26-30)", isTRUE(all.equal(vp$recent[vp$id == "us"], 36 * (2 * 10 + 3 * 30) / 150)))
u15 <- sg("u15", usg_num = c(rep(NA, 15), rep(12, 15)), usg_den = c(rep(NA, 15), rep(60, 15)))
ok("usage eligibility counts only games with usage (15 usable: yes for 5 games; 14: no)",
   "u15" %in% cb_eligible(u15, 5L, thr, "usg") && !"u14" %in% cb_eligible(transform(u15, id = "u14", usg_num = replace(usg_num, 16, NA)), 5L, thr, "usg"))
ok("NA usage in the last 3 games: still eligible on the usable games (last one 3 days before through)", "us" %in% cb_eligible(us, 5L, thr, "usg"))

# The stat guard: exactly names(CB_STAT_DEFS).
big <- rbind(ftd, ftr)
ok("cb_test_view takes every defined stat", all(vapply(CB_STATS, function(s) is.data.frame(cb_test_view(big, s, 5L, thr, seed = 1L, min_den = NA_real_)), logical(1))))
ok("pra and unknown stats stop", fails(cb_test_view(big, "pra", 5L, thr, seed = 1L)) && fails(cb_test_view(big, "nope", 5L, thr, seed = 1L)) && fails(cb_eligible(big, 5L, thr, "stl")))
ok("missing box fields stop with a pointer to cb_box_fields()", grepl("cb_box_fields", tryCatch(cb_test_view(big[setdiff(names(big), "fta")], "ft_pct", 5L, thr, seed = 1L), error = conditionMessage)))

cat("\n[4] No change is never listed (rounding noise is a tie)\n")
# Constant usage as cb_box_fields builds it: focal fga 12, fta 3, tov 2, 30 min; 13 teammates fga 7 at 14 min (212 team min).
cg <- function(id, fga, min) data.frame(game_id = sprintf("g%02d", 1:40), season = 2027L, season_type = 2L, game_date = as.character(D0 + 1:40),
  athlete_id = id, athlete_display_name = id, team_abbreviation = "LAL", opponent_team_abbreviation = "BOS", athlete_position_abbreviation = "G",
  minutes = min, did_not_play = FALSE, points = 10, rebounds = 4, assists = 3, steals = 1, blocks = 0, three_point_field_goals_made = 1,
  field_goals_made = 4, field_goals_attempted = fga, free_throws_made = 2, free_throws_attempted = 3, offensive_rebounds = 1,
  defensive_rebounds = 3, turnovers = 2, stringsAsFactors = FALSE)
craw <- do.call(rbind, c(list(cg("focal", 12, 30)), lapply(1:13, function(j) cg(sprintf("t%02d", j), 7, 14))))
cd <- cb_box_fields(craw, hp_clean_box(craw)); cu <- cb_usable(cd, "usg", D0 + 40); cu <- cu[cu$id == "focal", ]
ok("fixture: the built usage ratio is constant to rounding noise (spread under 1e-12 of its level)", diff(range(cu$usg_num / cu$usg_den)) < 1e-12 * mean(cu$usg_num / cu$usg_den))
ok("constant fractional usage built by cb_box_fields: p == 1 (a guard; this input's den bit pattern did not trigger the old bug)", as.numeric(cb_shuffle_p(cu$usg_num, cu$usg_den, 5L, seed = 20261223L)) == 1)
# Literal pin, as the re-review reproduced it: num = 12 + 0.44 * 3 + 2 = 15.32; den = (15.32 + 13 * 10.32) * 30 / (212 / 5)
# = 105.76415094339622 (bits 0x1.a70e7d95bc609p+6). On the old tolerance this gave p = 4.99998e-06. The den that
# cb_box_fields builds is one ulp higher and does not trigger the bug, which is why the case is pinned as literals.
ok("literal constant usage (15.32 over 105.76415094339622, 31 games): p == 1", as.numeric(cb_shuffle_p(rep(15.32, 31), rep(105.76415094339622, 31), 5L, seed = 20261223L)) == 1)
set.seed(11); fm <- round(runif(40, 20, 38), 3)
ok("constant per-36 series with fractional minutes: p == 1", as.numeric(cb_shuffle_p(0.4321 * fm, fm, 9L, seed = 5L)) == 1)
ok("many constant series: p == 1 for all", all(vapply(1:30, function(i) { set.seed(i); m <- round(runif(40, 15, 40), 2); v <- runif(1, 0.1, 2)
  as.numeric(cb_shuffle_p(v * m, m, 5L, seed = i)) == 1 }, logical(1))))
ok("a planted usage rise still has a small p", as.numeric(cb_shuffle_p(c(rep(0.2, 35), rep(0.4, 5)) * 30, rep(30, 40), 5L, seed = 20261223L)) < 0.001)

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
