# ==============================================================================
# tests/test_live_qb_backup_rule.R - the live quarterback-backup rule (NFL_analytics#490). Offline,
# made-up rows. The depth-chart reader it uses is tested in tests/test_qb_starter_table.R.
#   1. the rule: the same answer as compute_qb_backup_flags() gives the backtest
#   2. loading: when last season's file is loaded, and what a failed load does
#   3. awkward rows, and charts that are too old
# Run: Rscript tests/test_live_qb_backup_rule.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
try_or <- function(expr) tryCatch(expr, error = function(e) structure(conditionMessage(e), class = "failed"))
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(source("team_ratings_engine.R"))
CACHE_QB_DEPTH_LAST_GOOD <- tempfile()   # never the checkout's own saved chart (#491)
# Warnings are kept here, not written to the shared log files other tests have open.
warned <- character(0)
log_warn <- function(msg, ...) { warned <<- c(warned, paste(msg, list(...)$error_message)); invisible(NULL) }
S <- CURRENT_SEASON

chart <- function(dt, team, gsis_id, pos_abb = "QB", pos_rank = 1L) {
  data.frame(dt = dt, team = team, gsis_id = gsis_id, pos_abb = pos_abb, pos_rank = pos_rank, stringsAsFactors = FALSE)
}
game <- function(season, week, gameday, home, away, final = TRUE, gametime = "13:00", game_type = "REG") {
  data.frame(season = season, week = week, game_type = game_type, gameday = gameday, gametime = gametime,
             home_team = home, away_team = away, home_score = if (final) 20 else NA, away_score = if (final) 17 else NA,
             stringsAsFactors = FALSE)
}

# ---- 1. the rule ---------------------------------------------------------------------------
# KC changed quarterback in the offseason (p -> a) and a has started every game. LA lost its starter (b -> c)
# this week. DEN's change (d -> e) is three games old, so e has become its usual starter. SF has not played.
days <- as.Date(sprintf("%d-09-13", S)) + 7 * (0:4)
sch2 <- rbind(
  do.call(rbind, lapply(1:5, function(w) game(S, w, as.character(days[w]), "KC", "LA"))),
  do.call(rbind, lapply(1:5, function(w) game(S, w, as.character(days[w]), "DEN", "LV"))),
  game(S, 6, as.character(days[5] + 7), "KC", "DEN", final = FALSE), game(S, 6, as.character(days[5] + 7), "LA", "SF", final = FALSE),
  game(S - 1L, 1, sprintf("%d-09-07", S - 1L), "SF", "KC"), game(S - 1L, 2, sprintf("%d-09-14", S - 1L), "SF", "KC"))
wk <- function(w, team, id) chart(paste0(days[w] - 1, "T07:00:00Z"), team, id)
now <- function(team, id) chart(paste0(days[5] + 5, "T07:00:00Z"), team, id)
cur <- rbind(do.call(rbind, lapply(1:5, function(w) rbind(wk(w, "KC", "a"), wk(w, "LA", "b"),
                                                          wk(w, "DEN", if (w <= 2) "d" else "e")))),
             now("KC", "a"), now("LA", "c"), now("DEN", "e"), now("SF", "s2"))
old <- do.call(rbind, lapply(sprintf(c("%d-09-01T07:00:00Z", "%d-09-08T07:00:00Z"), S - 1L), function(dt) rbind(chart(dt, "KC", "p"), chart(dt, "SF", "s1"))))
# The forecasts are made on the morning of the week-6 games.
at <- as.POSIXct(paste(days[5] + 7, "09:00"), tz = "UTC")
flags_for <- function(cur, sch, old, now = at) {
  try_or(get_live_qb_backup_flags(sch = sch, load_charts = function(season) if (season == S) cur else old, at = now))
}
fl <- flags_for(cur, sch2, old)
got <- function(f, t) if (is.logical(f)) unname(f[t]) else "failed"
ok("LQB-07 an offseason change is not flagged once the new starter has started this season", identical(got(fl, "KC"), FALSE))
ok("LQB-08 a new starter this week is flagged", identical(got(fl, "LA"), TRUE))
ok("LQB-09 the flag ends when the new starter has the most starts this season", identical(got(fl, "DEN"), FALSE))
ok("LQB-10 before a team's first game, last season's usual starter is compared", identical(got(fl, "SF"), TRUE))
ok("LQB-11 no starter known: unknown, not FALSE", identical(got(fl, "LV"), NA))
ok("LQB-12 one flag for each of the 32 teams", is.logical(fl) && identical(names(fl), names(NFL_TEAMS)))
old_lv <- rbind(old, chart(sprintf("%d-09-01T07:00:00Z", S - 1L), "LV", "v1"))
ok("LQB-20 a team missing from this season's charts stays unknown; last season's chart is not its current starter",
   identical(got(flags_for(cur, sch2, old_lv), "LV"), NA))
no_scores <- sch2; no_scores$home_score[no_scores$week == 5] <- NA; no_scores$away_score[no_scores$week == 5] <- NA
fl5 <- flags_for(cur, no_scores, old)
ok("LQB-13 a game without a final score is not an earlier week (DEN is then level at 2-2: lowest id, d)", identical(got(fl5, "DEN"), TRUE))
bt <- compute_qb_backup_flags(rbind(
  qb_starters_dated_layout(rbind(old, cur), sch2[!is.na(sch2$home_score), ]),
  data.frame(season = S, week = 6, team = c("KC", "LA", "DEN", "SF"), gsis_id = c("a", "c", "e", "s2"))))
bt <- bt[bt$season == S & bt$week == 6, ]
# Shares its functions with the code under test: it checks how they are put together. LQB-07 to 10 state the answers.
ok("LQB-14 same flags as the backtest's compute_qb_backup_flags()", is.logical(fl) && identical(unname(fl[bt$team]), bt$qb_backup_started))

# ---- 2. loading ----------------------------------------------------------------------------
asked <- integer(0)
loader <- function(fail = integer(0)) function(season) {
  asked <<- c(asked, season)
  if (season %in% fail) stop("made-up failure")
  if (season == S) cur else old
}
run <- function(sch, ...) { asked <<- integer(0); try_or(get_live_qb_backup_flags(sch = sch, load_charts = loader(...), at = at)) }
all_played <- do.call(rbind, lapply(seq(1, 31, 2), function(i) game(S, 1, as.character(days[1]), names(NFL_TEAMS)[i], names(NFL_TEAMS)[i + 1])))
cur_all <- cur
cur <- rbind(cur_all, do.call(rbind, lapply(names(NFL_TEAMS), function(t) chart(paste0(days[1] - 3, "T07:00:00Z"), t, paste0("q_", t)))))
r <- run(all_played)
ok("LQB-15 last season's file is not loaded once every team has a start this season", identical(asked, S) && is.logical(r))
cur <- cur_all
r <- run(sch2)
ok("LQB-16 it is loaded while some team has none", setequal(asked, c(S, S - 1L)) && identical(r, fl))
warned <- character(0)
r <- run(sch2, fail = S - 1L)
ok("LQB-37 last season's file failing is logged, and so are the teams it leaves without an adjustment",
   any(grepl("made-up failure", warned)) && any(grepl("compare.*\\bSF\\b", warned)) && !any(grepl("\\bKC\\b", warned)))
ok("LQB-17 if it fails, only the teams that need it are unknown",
   identical(got(r, "SF"), NA) && identical(got(r, "LA"), TRUE) && identical(got(r, "KC"), FALSE))
r <- run(sch2, fail = S)
ok("LQB-18 if this season's file fails, every flag is unknown and nothing stop()s", is.logical(r) && all(is.na(r)) && identical(names(r), names(NFL_TEAMS)))
r <- { asked <- integer(0); try_or(get_live_qb_backup_flags(sch = sch2, load_charts = function(s) data.frame(club_code = "KC"), at = at)) }
ok("LQB-19 the same when its layout is not the daily one", is.logical(r) && all(is.na(r)))

# ---- 3. awkward rows -----------------------------------------------------------------------
ok("LQB-23 chart rows in any order give the same flags",
   identical(flags_for(cur[rev(seq_len(nrow(cur))), ], sch2, old), fl))
later <- function(id) chart(paste0(days[5] + 6, "T07:00:00Z"), "KC", id)
ok("LQB-24 first-listed quarterback without an id: unknown, not the previous chart's quarterback",
   identical(got(flags_for(rbind(cur, later(NA_character_)), sch2, old), "KC"), NA))
no_team <- chart(paste0(days[1] - 1, "T07:00:00Z"), NA_character_, "z")
ok("LQB-25 a chart row without a team changes nothing",
   identical(flags_for(rbind(cur, no_team), sch2, old), fl))
r <- try_or(get_live_qb_backup_flags(sch = sch2, load_charts = function(s) if (s == S) cur else data.frame(club_code = "KC"), at = at))
ok("LQB-27 last season's file in the older layout: only the teams that need it are unknown",
   identical(got(r, "SF"), NA) && identical(got(r, "LA"), TRUE) && identical(got(r, "KC"), FALSE))
logged <- function(sch) {
  warned <<- character(0)
  f <- try_or(get_live_qb_backup_flags(sch = sch, load_charts = loader(), at = at))
  is.logical(f) && all(is.na(f)) && length(warned) == 1L && grepl("schedule lacks", warned)
}
ok("LQB-28 a schedule that is missing or lacks a column is logged as such, with every flag unknown",
   logged(NULL) && all(vapply(c("home_score", "gametime", "game_type", "gameday"), function(k) logged(sch2[setdiff(names(sch2), k)]), logical(1))))
one_score <- sch2; one_score$away_score[one_score$week == 5] <- NA
ok("LQB-29 a game with only one score is not finished", identical(got(flags_for(cur, one_score, old), "DEN"), TRUE))
half <- all_played; half$away_score[1] <- NA
cur <- rbind(cur_all, do.call(rbind, lapply(names(NFL_TEAMS), function(t) chart(paste0(days[1] - 3, "T07:00:00Z"), t, paste0("q_", t)))))
run(half); ok("LQB-30 and its teams still need last season's file", setequal(asked, c(S, S - 1L)))
# DEN is level at 2-2 in `no_scores`: one more counted start would make e its usual starter, unflagged.
wc <- rbind(no_scores, game(S, 19, as.character(days[5] + 5), "KC", "DEN", game_type = "WC"))
cur <- cur_all
ok("LQB-31 a finished playoff game is not an earlier week", identical(got(flags_for(cur, wc, old), "DEN"), TRUE))

soon <- flags_for(cur, sch2, old, now = as.POSIXct(paste(days[5] + 5, "06:59"), tz = "UTC"))
ok("LQB-32 a chart published after the forecast is made is not used", identical(got(soon, "LA"), FALSE))
sec <- flags_for(cur, sch2, old, now = as.POSIXct(paste(days[5] + 5, "07:00:20"), tz = "UTC"))
ok("LQB-36 a chart published seconds before the forecast is used", identical(got(sec, "LA"), TRUE))
warned <- character(0)
stale <- flags_for(cur, sch2, old, now = at + QB_DEPTH_SNAPSHOT_MAX_AGE_DAYS * 86400)
ok("LQB-33 a chart older than the limit gives no current starter: unknown, not FALSE", is.logical(stale) && all(is.na(stale)))
no_starter <- function() grep("names a starting quarterback for", warned, value = TRUE)
ok("LQB-34 and the log says which teams get no adjustment", length(no_starter()) == 1L && grepl("KC", no_starter()) && grepl("LV", no_starter()))
warned <- character(0)
flags_for(cur[cur$team != "LA", ], sch2, old)
ok("LQB-35 one team without charts: that team is named",
   length(no_starter()) == 1L && grepl("\\bLA\\b", no_starter()) && !any(grepl("\\bKC\\b", warned)))

warned <- character(0)
flags_for(cur, sch2, old[old$team != "SF", ])
ok("LQB-38 a team missing from last season's file is named", any(grepl("compare.*\\bSF\\b", warned)) && !any(grepl("\\bKC\\b", warned)))
eve <- flags_for(rbind(cur, later("z")), sch2, old, now = as.POSIXct(paste(days[5] + 6, "01:00"), tz = "UTC"))
ok("LQB-39 an evening forecast (next day in UTC) does not use the next morning's chart", identical(got(eve, "KC"), FALSE))

# ---- 4. one bad row costs one team, not the league ----------------------------------------------
# `f` has the flags of `fl`, apart from `team`'s, which is `flag`; a warning matches `log`.
only <- function(f, team, flag, log) {
  want <- fl; want[team] <- flag
  is.logical(f) && identical(f, want) && any(grepl(log, warned))
}
warned <- character(0)
r <- flags_for(rbind(cur, later("a"), later("z")), sch2, old)
ok("LQB-40 two starting quarterbacks in KC's latest chart: KC is unknown and logged, the other 31 keep their flags",
   only(r, "KC", NA, "two different.*\\bKC\\b"))
warned <- character(0)
r <- flags_for(rbind(cur, wk(1, "KC", "z")), sch2, old)
ok("LQB-41 the same in an earlier week: that week is left out and logged, all flags stand", only(r, "KC", FALSE, "KC week 1\\b"))
warned <- character(0)
no_time <- sch2; no_time$gametime[no_time$season == S & no_time$week == 1 & no_time$home_team == "KC"] <- NA
r <- flags_for(cur, no_time, old)
ok("LQB-42 a finished game without a kickoff time is left out and logged, all flags stand", only(r, "KC", FALSE, "kickoff time.*LA at KC"))
warned <- character(0)
r <- flags_for(rbind(cur, chart("not a time", "KC", "z")), sch2, old)
ok("LQB-43 a chart row with an unreadable time is left out and logged, all flags stand", only(r, "KC", FALSE, "no readable time.*\\bKC\\b"))
warned <- character(0)
r <- flags_for(rbind(cur, no_team, chart(no_team$dt, NA_character_, "y")), sch2, old)
ok("LQB-44 two chart rows without a team change nothing and are logged",
   identical(r, fl) && any(grepl(sprintf("2 starting-quarterback row.*%d.*no team", S), warned)))
warned <- character(0)
no_week <- sch2; no_week$week[no_week$season == S & no_week$week == 1 & no_week$home_team == "KC"] <- NA
r <- flags_for(cur, no_week, old)
ok("LQB-45 a finished game without a week is left out and logged, all flags stand", only(r, "KC", FALSE, "LA at KC"))

warned <- character(0)
gap <- cur[!(cur$team %in% "LA" & cur$dt %in% wk(2, "LA", "b")$dt), ]
r <- flags_for(gap, sch2, old)
ok("LQB-46 a finished game with no usable chart is logged by team and week", only(r, "LA", TRUE, "LA week 2\\b") && !any(grepl("\\bKC\\b", warned)))
# DEN has played five games, but its only chart this season is the current one (e). Last season it started d0.
den_now <- cur[!(cur$team %in% "DEN" & !cur$dt %in% now("DEN", "e")$dt), ]
sch_den <- rbind(sch2, game(S - 1L, 1, sprintf("%d-09-07", S - 1L), "DEN", "LV"))
old_den <- function(id) rbind(old, chart(sprintf("%d-09-01T07:00:00Z", S - 1L), "DEN", id))
warned <- character(0)
r <- flags_for(den_now, sch_den, old_den("d0"))
ok("LQB-47 a team that has played but has no usable chart for any game is compared with last season, and logged",
   only(r, "DEN", TRUE, "DEN weeks 1, 2, 3, 4, 5\\b") && only(r, "DEN", TRUE, "last season's usual starter.*\\bDEN\\b"))
ok("LQB-48 and is not flagged if last season's usual starter still starts", identical(got(flags_for(den_now, sch_den, old_den("e")), "DEN"), FALSE))
warned <- character(0)
none <- sch2; none$gametime[none$season == S & none$home_team == "KC"] <- NA
flags_for(cur, none, old)
ok("LQB-50 the same is logged when a team's finished games all lack a kickoff time, without naming a team yet to play (SF)",
   any(grepl("last season's usual starter.*\\bKC\\b", warned)) && !any(grepl("last season's usual starter.*\\bSF\\b", warned)))
warned <- character(0)
flags_for(cur, sch2, rbind(old, chart(old$dt[1], NA_character_, "z")))
ok("LQB-51 a row without a team in last season's file is logged, with that season", any(grepl(sprintf("%d.*no team", S - 1L), warned)))
warned <- character(0)
many <- cur[cur$team %in% "KC", ]; many$gsis_id <- "z"
flags_for(rbind(cur, many), sch2, old)
ok("LQB-52 many charts with two starters give one short line: the team, how many, and the latest",
   any(grepl(sprintf("two different.*KC \\(6, latest %s\\)", now("KC", "a")$dt), warned)))
just <- flags_for(rbind(cur, chart(paste0(days[5] + 6, "T07:00:40Z"), "KC", "z")), sch2, old, now = as.POSIXct(paste(days[5] + 6, "07:00:20"), tz = "UTC"))
ok("LQB-49 a chart published seconds after the forecast is not used", identical(got(just, "KC"), FALSE))

cat(sprintf("\n%s\n", if (failures == 0L) "All live quarterback-backup rule tests passed." else sprintf("%d test(s) FAILED.", failures)))
if (failures > 0L) quit(status = 1L)
