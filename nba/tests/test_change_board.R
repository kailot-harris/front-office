# ==============================================================================
# tests/test_change_board.R - Change board shuffle test (offline, made-up players)
# Usage: Rscript tests/test_change_board.R
# ==============================================================================
f <- sub("^--file=", "", commandArgs(FALSE)[grepl("^--file=", commandArgs(FALSE))])
if (length(f) == 1L) setwd(file.path(dirname(normalizePath(f)), ".."))
passes <- 0L; failures <- 0L
ok <- function(label, cond) if (isTRUE(cond)) { passes <<- passes + 1L; cat("  PASS ", label, "\n") } else { failures <<- failures + 1L; cat("  FAIL ", label, "\n") }
source("R/hot_players.R"); source("R/change_board.R")

D0 <- as.Date("2026-10-20")
# made-up cleaned box rows for one player (columns as hp_clean_box() returns them)
pg <- function(id, stat, min = 30, team = "LAL", start = 0) {
  n <- length(stat)
  data.frame(season = 2027L, game_id = sprintf("%s-%03d", id, start + seq_len(n)), date = D0 + start + seq_len(n), id = id,
             name = paste("Player", id), team = team, position = "G", min = rep_len(min, n), pts = stat, reb = 0, ast = 0,
             fg3m = 0, stl = 0, blk = 0, pra = stat, stringsAsFactors = FALSE)
}

cat("\n[1] Rates\n")
ok("rates are per minute", isTRUE(all.equal(cb_rates(c(10,10,20,20), c(20,20,20,20), c(F,F,T,T))$change, 0.5)))
r <- cb_rates(c(10,10,20,20), c(20,20,20,20), c(F,F,T,T))
ok("earlier and recent rates are totals over totals", r$earlier == 0.5 && r$recent == 1)
r <- cb_rates(c(10,30), c(10,30), c(F,T))
ok("a rate is not the mean of game rates", r$earlier == 1 && r$recent == 1)

cat("\n[2] Shuffle p\n")
x <- c(rep(5,30), rep(15,18)); m <- rep(30,48)
ok("a planted jump is found", cb_shuffle_p(x, m, 18L, seed = 1L) < 0.001)
ok("no change gives a large p", cb_shuffle_p(rep(c(8,12),24), rep(30,48), 18L, seed = 1L) > 0.5)
ok("all zeros: p is 1", cb_shuffle_p(rep(0,40), rep(25,40), 9L, seed = 1L) == 1)
set.seed(3); xs <- rpois(40, 10); ms <- runif(40, 20, 36)
ok("same seed, same p", identical(cb_shuffle_p(xs, ms, 9L, seed = 7L), cb_shuffle_p(xs, ms, 9L, seed = 7L)))
ok("a different seed can change p", !identical(cb_shuffle_p(xs, ms, 9L, seed = 7L), cb_shuffle_p(xs, ms, 9L, seed = 8L)))
pn <- cb_shuffle_p(rep(c(8,12),24), rep(30,48), 18L, seed = 1L); pj <- cb_shuffle_p(x, m, 18L, seed = 1L)
ok("2,000 shuffles when p is 0.01 or more", attr(pn, "b") == 2000L)
ok("202,000 shuffles when p is under 0.01", attr(pj, "b") == 202000L)
ok("p is never 0 (the +1)", pj >= 1 / 200001)
# shuffled minutes stay with their game: a game with huge stat AND huge minutes among tiny ones
xg <- c(rep(1, 20), 100); mg <- c(rep(10, 20), 100)
ok("p of a one-game recent window is at least 1/(games)", cb_shuffle_p(xg, mg, 1L, seed = 1L, b = 4000L, b_more = 10L) >= 1/21 - 0.02)
pb <- cb_shuffle_p(c(5,5,5,15,15,15), c(30,30,30,30,30,30), 3L, seed = 2L, b = 2000L, b_more = 10L)
ok("exactly tied extremes count (6 games, 3 recent: observed is the most extreme 2 of 20 splits)", abs(as.numeric(pb) - 0.1) < 0.03)

cat("\n[3] Eligibility\n")
thr <- D0 + 40
base <- rbind(pg("1", c(rep(5, 22), rep(9, 9)), start = 0))   # 31 games, last on D0+31
ok("an ordinary player is eligible", identical(cb_eligible(base, 9L, thr), "1"))
ok("under 15 recent minutes: not eligible", length(cb_eligible(transform(base, min = c(rep(30, 22), rep(14.9, 9))), 9L, thr)) == 0L)
ok("15 recent minutes exactly counts", length(cb_eligible(transform(base, min = c(rep(30, 22), rep(15, 9))), 9L, thr)) == 1L)
ok("under 15 earlier minutes per game: not eligible", length(cb_eligible(transform(base, min = c(rep(14.9, 22), rep(30, 9))), 9L, thr)) == 0L)
ok("under 10 earlier games: not eligible", length(cb_eligible(base[-(1:13), ], 9L, thr)) == 0L && length(cb_eligible(base[-(1:12), ], 9L, thr)) == 1L)
ok("no game in 14 days: not eligible", length(cb_eligible(base, 9L, D0 + 31 + 15)) == 0L && length(cb_eligible(base, 9L, D0 + 31 + 14)) == 1L)
ok("games after `through` are ignored", identical(cb_eligible(rbind(base, pg("2", rep(5, 25), start = 60)), 9L, thr), "1"))

cat("\n[4] A view\n")
flat <- do.call(rbind, lapply(1:40, function(i) pg(sprintf("f%02d", i), rep(c(8, 10, 12), length.out = 31 + i %% 3)[(i %% 3 + 1):(31 + i %% 3)])))   # steady, no real change
planted <- pg("jump", c(rep(5, 22), rep(15, 9)))
box <- rbind(flat, planted)
v <- cb_test_view(box, "pts", 9L, thr, seed = 11L)
ok("one row per eligible player with the promised columns", nrow(v) == 41L && identical(names(v), c("id","change36","earlier36","recent36","min_earlier","min_recent","p","listed")))
ok("BH at 0.10 lists the planted player only", identical(v$id[v$listed], "jump"))
j <- v[v$id == "jump", ]
ok("per-36 numbers by hand", abs(j$earlier36 - 5/30*36) < 1e-9 && abs(j$recent36 - 15/30*36) < 1e-9 && abs(j$change36 - 12) < 1e-9)
ok("minutes are per game averages", j$min_earlier == 30 && j$min_recent == 30)
ok("listed matches BH at 0.10 on the p column", identical(v$listed, stats::p.adjust(v$p, "BH") <= 0.10))
ok("a player's p is unchanged when another player is removed", identical(v$p[v$id == "jump"], cb_test_view(box[box$id != "f01", ], "pts", 9L, thr, seed = 11L)$p[cb_test_view(box[box$id != "f01", ], "pts", 9L, thr, seed = 11L)$id == "jump"]))
set.seed(5); st <- .Random.seed; invisible(cb_test_view(box, "pts", 9L, thr, seed = 11L))
ok("the caller's RNG state is unchanged", identical(st, .Random.seed))
rm(.Random.seed, envir = globalenv()); invisible(cb_shuffle_p(rep(c(8,12),24), rep(30,48), 18L, seed = 1L))
ok("no RNG state is created if the caller had none", !exists(".Random.seed", envir = globalenv(), inherits = FALSE))
tr <- rbind(pg("t", rep(5, 15), team = "LAL"), pg("t", rep(5, 16), team = "GS", start = 15))
vt <- cb_test_view(tr, "pts", 9L, thr, seed = 1L)
ok("a traded player keeps all his games (both teams count)", nrow(vt) == 1L && vt$min_earlier == 30 && vt$min_recent == 30)
ok("an unknown stat stops", inherits(try(cb_test_view(box, "nope", 9L, thr, seed = 1L), silent = TRUE), "try-error"))
ok("no eligible players gives an empty table", nrow(cb_test_view(box, "pts", 9L, D0 - 100, seed = 1L)) == 0L)

cat("\n[5] Dating the change\n")
dd <- function(n) D0 + seq_len(n)
cs <- cb_start(c(rep(5, 30), rep(15, 18)), rep(30, 48), dd(48), sign = 1, seed = 3L)
ok("planted start found within 2 games", abs(cs$games_since - 18) <= 2)
ok("the start date is the first game of the after side", cs$start_date == dd(48)[48 - cs$games_since + 1L])
ok("range contains the start", cs$low_date <= cs$start_date && cs$start_date <= cs$high_date)
ok("range is dates in order of the player's games", inherits(cs$low_date, "Date") && inherits(cs$high_date, "Date") && cs$low_date >= dd(48)[1] && cs$high_date <= dd(48)[48])
ce <- cb_start(c(rep(5, 4), rep(15, 18)), rep(30, 22), dd(22), sign = 1, seed = 3L)
ok("start never leaves fewer than 10 earlier games", ce$games_since <= 12L && ce$start_date >= dd(22)[11] && ce$low_date >= dd(22)[11])
cd <- cb_start(c(rep(10, 15), rep(4, 10), rep(16, 10)), rep(30, 35), dd(35), sign = 1, seed = 3L)
ok("start agrees with the sign: sign = +1 picks the rise", abs(cd$games_since - 10) <= 2)
cdn <- cb_start(c(rep(10, 15), rep(4, 10)), rep(30, 25), dd(25), sign = -1, seed = 3L)
ok("sign = -1 picks the dip", abs(cdn$games_since - 10) <= 2)
cn <- cb_start(c(rep(15, 30), rep(5, 10)), rep(30, 40), dd(40), sign = 1, seed = 3L)
ok("no candidate agrees with sign: dates are NA, no error", is.na(cn$start_date) && is.na(cn$low_date) && is.na(cn$high_date) && is.na(cn$games_since))
ok("same seed gives the same range", identical(cs, cb_start(c(rep(5, 30), rep(15, 18)), rep(30, 48), dd(48), sign = 1, seed = 3L)))
set.seed(5); st2 <- .Random.seed; invisible(cb_start(c(rep(5, 30), rep(15, 18)), rep(30, 48), dd(48), sign = 1, seed = 3L))
ok("cb_start restores the caller's RNG state", identical(st2, .Random.seed))
ok("too few games for any candidate: NA, no error", is.na(cb_start(rep(5, 12), rep(30, 12), dd(12), sign = 1, seed = 1L)$games_since))

noisy_ok <- vapply(1:8, function(i) {
  set.seed(100 + i); mn <- round(runif(50, 26, 34)); st <- rpois(50, mn * ifelse(seq_len(50) > 50 - (5 + 3 * i), 0.45, 0.30))
  r <- cb_start(st, mn, dd(50), sign = 1, seed = i, b = 200L)
  !is.na(r$start_date) && (r$low_date <= r$start_date && r$start_date <= r$high_date)
}, logical(1))
ok("range contains the start on noisy seeded series", all(noisy_ok))
ok("cb_widen_range: q entirely after the start", identical(cb_widen_range(c(30, 40), 20), c(20, 40)))
ok("cb_widen_range: q entirely before the start", identical(cb_widen_range(c(5, 10), 20), c(5, 20)))
ok("cb_widen_range: q around the start is unchanged", identical(cb_widen_range(c(15, 25), 20), c(15, 25)))
c0 <- cb_start(c(rep(5, 30), rep(15, 18)), rep(30, 48), dd(48), sign = 1, seed = 3L, b = 0L)
ok("no resample agrees: range is the full candidate span, n_used 0", c0$n_used == 0L && c0$low_date == dd(48)[48 - 38 + 1L] && c0$high_date == dd(48)[48 - 3L + 1L])
ok("full span: low and high contain the start", c0$low_date <= c0$start_date && c0$start_date <= c0$high_date)
ok("cb_range: just under half agree -> full span", identical(cb_range(c(rep(30L, 499), rep(NA_integer_, 501)), 1000L, 40L, 11L, 46L), c(11L, 46L)))
ok("cb_range: half agree -> percentile range, widened", all(cb_range(c(rep(30L, 500), rep(NA_integer_, 500)), 1000L, 40L, 11L, 46L) == c(30, 40)))
ok("n_used counts resamples with an agreeing candidate", cs$n_used > 0L && cs$n_used <= 1000L)
ok("zero minutes stop", inherits(try(cb_start(c(1, 2), c(0, 30), dd(2), sign = 1, seed = 1L), silent = TRUE), "try-error"))

cat("\n[6] Board constants (Amendments 1 and 2)\n")
ok("six stats, steals dropped (Amendment 1); Hot Players keeps steals", identical(CB_STATS, c("pra", "pts", "reb", "ast", "fg3m", "blk")) && "stl" %in% names(HP_STATS))
ok("the start is shown to the day (study #613)", identical(CB_DATE_DISPLAY, "date"))
ok("windows 9 and 18, BH at 10%", identical(CB_WINDOWS, c(9L, 18L)) && CB_BH_Q == 0.10)

cat("\n[7] The stage (build_change_board.R)\n")
fails <- function(expr) inherits(try(expr, silent = TRUE), "try-error")
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1"); e <- new.env(parent = globalenv())
sys.source("build_change_board.R", envir = e); Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN"); attach(e, warn.conflicts = FALSE)
ok("loading the stage does not run the Hot Players stage or leave the skip flag set", !nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN")) && exists("hp_clean_box") && exists("build_change_board"))
# raw box rows (columns as the cache holds them); one player per team so all 30 teams play
rg <- function(i, pts, n = length(pts), start = 0) {
  tm <- HP_NBA_TEAMS[i]; id <- as.character(5000000 + i)
  data.frame(game_id = sprintf("%s-%03d", id, start + seq_len(n)), season = 2027L, season_type = 2L, game_date = as.character(D0 + start + seq_len(n)),
             athlete_id = id, athlete_display_name = paste("Player", id), team_abbreviation = tm, opponent_team_abbreviation = HP_NBA_TEAMS[i %% 30 + 1],
             athlete_position_abbreviation = c("G", "F", "C")[i %% 3 + 1], minutes = 30, did_not_play = FALSE, points = pts, rebounds = 5,
             assists = 3, steals = 1, blocks = 0, three_point_field_goals_made = 2, stringsAsFactors = FALSE)
}
steady <- function(i) rep(c(8, 10, 12), length.out = 31 + i %% 3)[(i %% 3 + 1):(31 + i %% 3)]
raw <- do.call(rbind, c(list(rg(1, c(rep(5, 22), rep(15, 9))), rg(2, c(rep(15, 13), rep(5, 18))), rg(3, c(rep(5, 22), rep(25, 9)))),
                        lapply(4:30, function(i) rg(i, steady(i)))))
conf <- stats::setNames(rep(c("East", "West"), 15), hp_site_team(HP_NBA_TEAMS))
prior <- data.frame(player_id = c("5000001", "5000002"), last_season = 2026L)
NOW <- as.POSIXct("2026-12-22 08:00", tz = "UTC")
d <- hp_clean_box(raw)
P <- cb_build_payload(d, prior, conf, 2027L, NOW)
ok("payload fields in order", identical(names(P), c("season", "generated_at", "through_date", "league_games", "date_display", "rules", "windows")))
ok("rules as published", identical(names(P$rules), c("min_minutes", "active_days", "earlier_min_games", "min_league_games", "q", "windows")) &&
     P$rules$min_minutes == 15 && P$rules$active_days == 14L && P$rules$earlier_min_games == 10L && P$rules$min_league_games == 150L && P$rules$q == 0.10 && identical(P$rules$windows, c(9L, 18L)))
ok("season, through date, league games, date display", P$season == "2026-27" && P$through_date == as.character(D0 + 31) && P$league_games == 30 * 31 && P$date_display == "date")
ok("two windows, six stats each, with labels", identical(vapply(P$windows, `[[`, 0L, "n"), c(9L, 18L)) &&
     all(vapply(P$windows, function(w) identical(vapply(w$stats, `[[`, "", "key"), CB_STATS), logical(1))) && P$windows[[1]]$stats[[2]]$label == "Points")
pv <- function(n, s) Filter(function(x) x$key == s, Filter(function(w) w$n == n, P$windows)[[1]]$stats)[[1]]
ok("every eligible player is tested (30 in each view)", all(unlist(lapply(P$windows, function(w) vapply(w$stats, `[[`, 0L, "tested"))) == 30L))
p9 <- pv(9L, "pts")
ok("the planted rises are listed as Improved, largest first; the drop as Slumped", identical(vapply(p9$improved, `[[`, "", "id"), c("5000003", "5000001")) && identical(vapply(p9$slumped, `[[`, "", "id"), "5000002"))
ok("the planted drop is listed as Slumped over 18 games", identical(vapply(pv(18L, "pts")$slumped, `[[`, "", "id"), "5000002"))
row <- p9$improved[[2]]
ok("a row has exactly the published fields (no since_low / since_high)", identical(names(row), c("id", "name", "team", "position", "conference", "rookie", "earlier36", "recent36",
     "change36", "min_earlier", "min_recent", "since", "games_since")))
ok("row numbers by hand: 6.0 -> 18.0 per 36, minutes 30 -> 30", row$earlier36 == 6 && row$recent36 == 18 && row$change36 == 12 && row$min_earlier == 30 && row$min_recent == 30)
# The contract's invariants (web/tests/contracts/change_board.contract.test.ts, run fatally in
# publish gate G), checked here so R catches a bad payload before the gate does.
cb_contract_ok <- function(P) all(unlist(lapply(P$windows, function(w) lapply(w$stats, function(s) {
  imp <- vapply(s$improved, `[[`, 0, "change36"); slu <- vapply(s$slumped, `[[`, 0, "change36")
  adds <- vapply(c(s$improved, s$slumped), function(r) abs(r$change36 - (r$recent36 - r$earlier36)) <= 0.1 + 1e-9, logical(1))
  c(all(imp > 0), all(slu < 0), !is.unsorted(-abs(imp)), !is.unsorted(-abs(slu)), all(adds),
    s$tested >= length(imp) + length(slu))
}))))
ok("the built payload meets the contract (sign by list, largest |change| first, change within 0.1 of the shown rates)", cb_contract_ok(P))
ok("identity: site team code, conference, position letter, rookie", row$team == "ATL" && row$conference == "East" && row$position == "F" && identical(row$rookie, FALSE) && identical(p9$improved[[1]]$rookie, TRUE))
ok("since is the planted start (first of the last 9 games), with games since", row$since == as.character(D0 + 23) && row$games_since == 9L)
ok("a view with nobody listed has empty lists", length(pv(9L, "reb")$improved) == 0L && length(pv(9L, "reb")$slumped) == 0L && pv(9L, "reb")$tested == 30L)
ok("the same night rebuilt is identical (seeded from the date)", identical(P, cb_build_payload(d, prior, conf, 2027L, NOW)))
ok("seed = the through date as YYYYMMDD", identical(cb_seed(as.Date("2026-12-21")), 20261221L))
ok("listed matches cb_test_view with the date seed", identical(vapply(p9$improved, `[[`, "", "id"), { v <- cb_test_view(d, "pts", 9L, D0 + 31, cb_seed(D0 + 31)); u <- v[v$listed & v$change36 > 0, ]; u$id[order(-u$change36)] }))
# Rounding (final review, Critical 1). Rows 5000001 and 5000003: ordered by the published
# change, round(recent) - round(earlier) would flip them (2.1 then 2.0 against 2.0 then
# 2.1). Row 5000004: change 0.04, which round(recent) - round(earlier) shows as 0.0.
fv <- data.frame(id = c("5000001", "5000003", "5000004"), earlier36 = c(10.04, 10.06, 10.06), recent36 = c(12.06, 12.12, 10.10),
                 min_earlier = 30, min_recent = 30, p = 0.001, listed = TRUE, stringsAsFactors = FALSE)
fv$change36 <- fv$recent36 - fv$earlier36
ok("the fixture: old rounding would publish these out of order and as 0.0",
   identical(round(fv$recent36, 1) - round(fv$earlier36, 1) > 0, c(TRUE, TRUE, FALSE)) && round(12.06, 1) - round(10.04, 1) > round(12.12, 1) - round(10.06, 1))
invisible(capture.output(fr <- cb_view_rows(d, fv, "pts", 9L, D0 + 31, cb_seed(D0 + 31), conf, prior, 2027L)))
ok("published change36 = the change rounded once; 2 decimals when 1 would be 0.0",
   isTRUE(all.equal(vapply(fr$improved, `[[`, 0, "change36"), c(2.1, 2.0, 0.04))) && !length(fr$slumped))
ok("rows ordered by published change36, largest first", identical(vapply(fr$improved, `[[`, "", "id"), c("5000003", "5000001", "5000004")))
ok("earlier36 and recent36 stay at 1 decimal", identical(vapply(fr$improved, `[[`, 0, "earlier36"), c(10.1, 10.0, 10.1)) && identical(vapply(fr$improved, `[[`, 0, "recent36"), c(12.1, 12.1, 10.1)))
ok("a payload built from these rows meets the contract", cb_contract_ok(list(windows = list(list(n = 9L, stats = list(list(tested = 3L, improved = fr$improved, slumped = fr$slumped)))))))
sv <- transform(fv, earlier36 = recent36, recent36 = earlier36); sv$change36 <- sv$recent36 - sv$earlier36
invisible(capture.output(sr <- cb_view_rows(d, sv, "pts", 9L, D0 + 31, cb_seed(D0 + 31), conf, prior, 2027L)))
ok("Slumped mirrors it: most negative published change first, never 0.0", identical(vapply(sr$slumped, `[[`, "", "id"), c("5000003", "5000001", "5000004")) &&
     isTRUE(all.equal(vapply(sr$slumped, `[[`, 0, "change36"), c(-2.1, -2.0, -0.04))))
ok("ties on the published change fall back to the unrounded change, then id",
   identical(cb_list_order(c(2.1, 2.1, 2.1), c(2.08, 2.12, 2.08), c("b", "a", "a"), TRUE), c(2L, 3L, 1L)) &&
   identical(cb_list_order(c(-2.1, -2.1), c(-2.08, -2.12), c("a", "b"), FALSE), c(2L, 1L)))
ok("last season's box scores stop the run", fails(cb_build_payload(d, prior, conf, 2028L, NOW)))
ok("a team with no conference stops the run", fails(cb_build_payload(d, prior, conf[-1], 2027L, NOW)))
w149 <- cb_build_payload(hp_clean_box(raw[1:149, ]), prior, conf, 2027L, NOW); w150 <- cb_build_payload(hp_clean_box(raw[1:150, ]), prior, conf, 2027L, NOW)
ok("149 league games: an empty board with no date; 150: open", is.null(w149$through_date) && w149$league_games == 149L && !is.null(w150$through_date))
ok("a waiting board keeps its shape with nobody tested or listed", all(unlist(lapply(w149$windows, function(w) vapply(w$stats, function(s) s$tested == 0L && !length(s$improved) && !length(s$slumped), logical(1))))) && length(w149$windows) == 2L)

tmp <- tempfile("cbb"); dir.create(tmp); fp <- function(x) file.path(tmp, x)
B <- function(season, date) sprintf('{"season":"%s","through_date":%s,"date_display":"date","rules":{},"windows":[]}', season, if (is.na(date)) "null" else sprintf('"%s"', date))
# A Hot Players-shaped file (its real top-level parts: rules, windows and boards; no date_display)
HPF <- function(season, date) sprintf('{"schema_version":1,"season":"%s","through_date":%s,"rules":{},"stats":[],"windows":[],"boards":[]}', season, if (is.na(date)) "null" else sprintf('"%s"', date))
saveRDS(raw, fp("box.rds")); saveRDS(raw[0, ], fp("box0.rds")); saveRDS(raw[raw$game_date <= as.character(D0 + 4), ], fp("box120.rds"))
saveRDS(raw[raw$game_date <= as.character(D0 + 25), ], fp("box25.rds"))
write.csv(prior, fp("prior.csv"), row.names = FALSE)
jsonlite::write_json(data.frame(team = names(conf), conference = unname(conf)), fp("teams.json"))
bc <- function(box = fp("box.rds"), now = NOW) try(capture.output(build_change_board(2027L, box, fp("prior.csv"), fp("teams.json"), fp("out.json"), now)), silent = TRUE)
same <- function(x) identical(readLines(fp("out.json"), warn = FALSE), x)
full_out <- bc()
ok("a full run writes the board", !inherits(full_out, "try-error") && jsonlite::fromJSON(fp("out.json"))$through_date == as.character(D0 + 31))
ok("the written file meets the contract too", cb_contract_ok(jsonlite::fromJSON(fp("out.json"), simplifyVector = FALSE)))
ok("a fast build prints no slow-build warning", !any(grepl("took", full_out, fixed = TRUE)))
e$CB_SLOW_SECS <- -1; slow_out <- bc(); e$CB_SLOW_SECS <- 120
ok("a slow build prints [WARN] build_change_board: took Ns, without the >>> stage prefix",
   any(grepl("^\\[WARN\\] build_change_board: took [0-9]+s$", slow_out)) && !any(grepl(">>> \\[WARN\\]", slow_out)))
src <- new.env(); local({ setwd_old <- getwd(); on.exit(setwd(setwd_old)); sys.source("tools/publish_web.R", envir = src) })
ok("the slow-build line is not a stage warning for publish gate D (tests/test_publish_log_scan.R's scanner)",
   !length(src$.scan_stage_warnings(grep("took", slow_out, value = TRUE))) && length(grep("took", slow_out, value = TRUE)) == 1L)
txt <- paste(readLines(fp("out.json"), warn = FALSE), collapse = "")
ok("an empty list is written as [] (not {} or null)", grepl('"key":"reb","label":"Rebounds","tested":30,"improved":[],"slumped":[]', txt, fixed = TRUE))
ok("rookie unknown is null, never NA text", !grepl('"NA"', txt, fixed = TRUE))
writeLines(B("2026-27", "2026-12-20"), fp("out.json"))
ok("mid-season, zero rows: error, the good board is kept", inherits(bc(fp("box0.rds")), "try-error") && same(B("2026-27", "2026-12-20")))
ok("mid-season, missing box file: error, the good board is kept", inherits(bc(fp("none.rds")), "try-error") && same(B("2026-27", "2026-12-20")))
e120 <- bc(fp("box120.rds"))
ok("a partial input (120 games) never empties an open board", inherits(e120, "try-error") && grepl("already open", e120) && same(B("2026-27", "2026-12-20")))
e25 <- bc(fp("box25.rds"))
ok("a shorter input never rolls the board back to an older date", inherits(e25, "try-error") && grepl("already runs later", e25) && same(B("2026-27", "2026-12-20")))
writeLines(B("2026-27", as.character(D0 + 25)), fp("out.json"))
ok("the same date again (a rerun) writes", !inherits(bc(fp("box25.rds")), "try-error") && jsonlite::fromJSON(fp("out.json"))$through_date == as.character(D0 + 25))
writeLines(B("2025-26", "2027-04-12"), fp("out.json"))
ok("last season's board dated LATER than the input does not stop this season's", !hp_board_is_newer(fp("out.json"), "2026-27", D0 + 25, CB_BOARD_PARTS) &&
     !inherits(bc(fp("box25.rds")), "try-error") && jsonlite::fromJSON(fp("out.json"))$season == "2026-27")
writeLines(B("2026-27", "2027-04-12"), fp("out.json"))
ok("this season's board dated later than the input stops it", hp_board_is_newer(fp("out.json"), "2026-27", D0 + 25, CB_BOARD_PARTS) && inherits(bc(fp("box25.rds")), "try-error"))
writeLines(B("2026-27", "not a date"), fp("out.json"))
ok("a through_date that is not a date: no error from the guard", !fails(hp_board_is_newer(fp("out.json"), "2026-27", D0 + 25, CB_BOARD_PARTS)) && !inherits(bc(fp("box25.rds")), "try-error"))
writeLines(B("2025-26", "2026-04-12"), fp("out.json"))
ok("new season, no games yet: an empty board replaces last season's", !inherits(bc(fp("box0.rds")), "try-error") && { j <- jsonlite::fromJSON(fp("out.json"), simplifyVector = FALSE); j$season == "2026-27" && is.null(j$through_date) && j$league_games == 0L })
ok("new season, still no games: the empty board is written again", !inherits(bc(fp("none.rds")), "try-error"))
ok("an early-season empty board may be rewritten nightly (120 games)", !inherits(bc(fp("box120.rds")), "try-error") && is.null(jsonlite::fromJSON(fp("out.json"))$through_date))
for (bad in c("", "{", '{"season":"2026-27"}', '{"season":"2026-27","through_date":null}', '{"season":"2026-27","through_date":null,"windows":[]}',
              '{"season":"2026-27","through_date":null,"windows":[],"boards":[]}', '{"through_date":null,"date_display":"date","rules":{},"windows":[]}',
              '{"season":"2026-27","through_date":null,"rules":{},"windows":[]}', HPF("2026-27", NA), HPF("2026-27", "2026-12-20"))) {
  if (nzchar(bad)) writeLines(bad, fp("out.json")) else { unlink(fp("out.json")); file.create(fp("out.json")) }
  ok(sprintf("a file that is not a Change board is not replaced by an empty one (%s)", if (nzchar(bad)) bad else "0 bytes"),
     inherits(bc(fp("box0.rds")), "try-error") && identical(readLines(fp("out.json"), warn = FALSE), if (nzchar(bad)) bad else character(0))) }
writeLines(HPF("2026-27", "2026-12-20"), fp("hp.json")); writeLines(B("2026-27", NA), fp("y.json"))
ok("a Hot Players file is not a Change board (and the reverse)",
   !is.null(hp_read_board(fp("hp.json"))) && is.null(hp_read_board(fp("hp.json"), CB_BOARD_PARTS, cb_is_board)) &&
     is.null(hp_read_board(fp("y.json"))) && !is.null(hp_read_board(fp("y.json"), CB_BOARD_PARTS, cb_is_board)))
writeLines(HPF("2026-27", "2027-04-12"), fp("out.json"))
ok("a later-dated Hot Players file in change_board.json does not stop the build as a newer board",
   !hp_board_is_newer(fp("out.json"), "2026-27", D0 + 25, CB_BOARD_PARTS, cb_is_board))
unlink(fp("out.json"))
saveRDS(raw[raw$team_abbreviation != "LAL", ], fp("box29.rds"))
ok("the stage runs the team check, naming itself (29 of 30 teams in a month)", { r <- bc(fp("box29.rds")); inherits(r, "try-error") && grepl("build_change_board: only 29 of 30 teams in two weeks", r, fixed = TRUE) })
ok("Hot Players' team check still names build_hot_players", grepl("^build_hot_players: only", tryCatch(hp_check_teams(hp_clean_box(raw[raw$team_abbreviation != "LAL", ])), error = conditionMessage)))

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1)
