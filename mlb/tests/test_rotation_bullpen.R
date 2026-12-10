# tests/test_rotation_bullpen.R
# Offline tests for mlb_rotation_bullpen.R (front-office#290) on synthetic games: extraction of
# pitchers (entry inning, score at entry) and lineups (opposing starter hand) from a box score and
# play-by-play, the season-end rotation turn, days of rest, bullpen role rules, lineup platoons,
# and the stage wrapper with fake fetchers (cache reuse, a failed game listed as missing).
# Usage: Rscript tests/test_rotation_bullpen.R
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
args_all <- commandArgs(trailingOnly = FALSE)
f <- sub("^--file=", "", args_all[grepl("^--file=", args_all)])
if (length(f) == 1 && nzchar(f) && file.exists(f)) {
  cand <- normalizePath(dirname(dirname(f)), winslash = "/", mustWork = FALSE)
  if (file.exists(file.path(cand, "config.R"))) setwd(cand)
}
# Constants the stage reads from config.R, set here so the test needs no cache or network.
WEB_JSON_ROTATION_BULLPEN <- tempfile(fileext = ".json")
ROTATION_BULLPEN_SEASON <- 2026L
ROTATION_MIN_STARTS <- 2L
ROTATION_LONG_BREAK_DAYS <- 14L
BULLPEN_MIN_APPEARANCES <- 1L
BULLPEN_CLOSER_MIN_SAVES <- 1L
BULLPEN_SETUP_MIN_HOLDS <- 1L
BULLPEN_SETUP_MAX <- 2L
LINEUP_TOP_N <- 3L
source("mlb_rotation_bullpen.R")

# ---- synthetic game -----------------------------------------------------------------------------
pl <- function(id, name, pos, bo = NULL, outs = 0, sv = 0, hd = 0, bs = 0) {
  p <- list(person = list(id = id, fullName = name), allPositions = list(list(abbreviation = pos)),
            stats = list(pitching = list(outs = outs, saves = sv, holds = hd, blownSaves = bs)))
  if (!is.null(bo)) p$battingOrder <- bo
  p
}
mk_side <- function(id, abbr, prefix, pitchers, extra = list()) {
  players <- list()
  for (s in 1:9) {
    pos <- c("C", "1B", "2B", "3B", "SS", "LF", "CF", "RF", "DH")[s]
    players[[sprintf("ID%d", prefix + s)]] <- pl(prefix + s, sprintf("%s Bat %d", abbr, s), pos, sprintf("%d00", s))
  }
  for (p in pitchers) players[[sprintf("ID%d", p$id)]] <- p$pl
  for (n in names(extra)) players[[n]] <- extra[[n]]
  list(team = list(id = id, abbreviation = abbr),
       battingOrder = as.list(prefix + 1:9),
       pitchers = lapply(pitchers, `[[`, "id"),
       players = players)
}
play <- function(top, inning, pitcher, hand, away, home) {
  list(about = list(isTopInning = top, inning = inning),
       matchup = list(pitcher = list(id = pitcher), pitchHand = list(code = hand)),
       result = list(awayScore = away, homeScore = home))
}
# Away AZ (normalised to ARI): starter 901 (L), reliever 902 enters in the 8th. Home SFG (-> SF):
# starter 951 (R), closer 952 enters in the 9th with a 3-run lead and saves it.
box <- list(teams = list(
  away = mk_side(109, "AZ", 100, list(
    list(id = 901, pl = pl(901, "Away Starter", "P", outs = 21)),
    list(id = 902, pl = pl(902, "Away Reliever", "P", outs = 3)))),
  home = mk_side(137, "SFG", 200, list(
    list(id = 951, pl = pl(951, "Home Starter", "P", outs = 24)),
    list(id = 952, pl = pl(952, "Home Closer", "P", outs = 3, sv = 1))))
))
pbp <- list(allPlays = list(
  play(TRUE, 1, 951, "R", 0, 0),
  play(FALSE, 1, 901, "L", 0, 2),
  play(TRUE, 5, 951, "R", 1, 2),
  play(FALSE, 7, 901, "L", 1, 4),
  play(FALSE, 8, 902, "R", 1, 4),
  play(TRUE, 9, 952, "R", 1, 4)
))
ex <- rb_extract_game(box, pbp, "1", "2026-04-01")
p <- ex$pitching; l <- ex$lineup
ok("extract: four pitchers, two per club", nrow(p) == 4L && all(table(p$team) == 2L))
ok("extract: abbreviations normalised (AZ -> ARI, SFG -> SF)", setequal(unique(p$team), c("ARI", "SF")))
ok("extract: starter is order 1, last pitcher flagged",
   p$order[p$pitcher_id == "901"] == 1L && isTRUE(p$last[p$pitcher_id == "952"]))
ok("extract: away reliever entered in the 8th trailing by 3",
   p$entry_inning[p$pitcher_id == "902"] == 8L && p$entry_score_diff[p$pitcher_id == "902"] == -3)
ok("extract: home closer entered in the 9th leading by 3 with a save",
   p$entry_inning[p$pitcher_id == "952"] == 9L && p$entry_score_diff[p$pitcher_id == "952"] == 3 &&
     p$saves[p$pitcher_id == "952"] == 1)
ok("extract: 18 lineup rows with positions", nrow(l) == 18L && l$position[l$team == "ARI" & l$slot == 1] == "C")
ok("extract: lineup records the opposing starter's hand",
   all(l$opp_starter_hand[l$team == "ARI"] == "R") && all(l$opp_starter_hand[l$team == "SF"] == "L"))

# ---- helpers ------------------------------------------------------------------------------------
ok("rest days: date gap minus one", identical(rb_rest_days(c("2026-04-01", "2026-04-06", "2026-04-11")), c(4L, 4L)))
ok("entry bucket", identical(rb_entry_bucket(as.numeric(c("3", "6", "7", "8", "10", NA))), c("1-5", "6", "7", "8", "9+", NA)))
ok("score state", identical(rb_score_state(as.numeric(c("5", "2", "0", "-1", "-6"))),
                            c("lead_4plus", "lead_1_3", "tied", "trail_1_3", "trail_4plus")))
st <- data.frame(game_pk = as.character(1:7), pitcher_id = c("a", "b", "c", "a", "b", "c", "d"),
                 game_date = sprintf("2026-04-%02d", 1:7), stringsAsFactors = FALSE)
ok("last turn: walks back until a starter repeats, oldest first", identical(rb_last_turn(st), c("a", "b", "c", "d")))

# ---- builder on a small season --------------------------------------------------------------------
mk_pit <- function(pk, date, team, id, order, outs, sv = 0, hd = 0, bs = 0, inn = NA, diff = NA, last = FALSE) {
  data.frame(game_pk = pk, game_date = date, team = team, team_id = "1", opp = "OPP", pitcher_id = id,
             pitcher = paste("P", id), order = order, last = last, outs = outs, saves = sv, holds = hd,
             blown_saves = bs, entry_inning = inn, entry_score_diff = diff, stringsAsFactors = FALSE)
}
dates <- sprintf("2026-05-%02d", 1:6)
pit <- do.call(rbind, c(
  lapply(1:6, function(i) mk_pit(as.character(i), dates[i], "KC", c("s1", "s2", "s3")[(i - 1) %% 3 + 1], 1L, 18)),
  lapply(1:6, function(i) mk_pit(as.character(i), dates[i], "KC", "cl", 3L, 3, sv = 1, inn = 9, diff = 2, last = TRUE)),
  lapply(1:4, function(i) mk_pit(as.character(i), dates[i], "KC", "su", 2L, 3, hd = 1, inn = 8, diff = 1)),
  lapply(5:6, function(i) mk_pit(as.character(i), dates[i], "KC", "mr", 2L, 6, inn = 6, diff = -2))
))
lu <- do.call(rbind, lapply(1:6, function(i) {
  hand <- if (i <= 4) "R" else "L"
  first <- if (hand == "R") "lefty" else "righty"
  data.frame(game_pk = as.character(i), game_date = dates[i], team = "KC", slot = 1:9,
             player_id = c(first, paste0("b", 2:9)), player = c(first, paste0("B", 2:9)),
             position = c("1B", "C", "2B", "3B", "SS", "LF", "CF", "RF", "DH"),
             opp_starter_hand = hand, stringsAsFactors = FALSE)
}))
fg <- data.frame(mlbam_id = c("cl", "su"), gmLI = c(1.91, 1.4), stringsAsFactors = FALSE)
out <- build_rotation_bullpen(pit, lu, fg, c(KC = "Kansas City Royals"), 2026L, "2026-12-10T00:00:00Z",
                              games_expected = 7L, games_missing = "7")
tm <- out$teams[[1]]
ok("payload: season label and through date", out$season_label == "2026 regular season" && out$through_date == "2026-05-06")
ok("payload: missing game listed", out$games == 6L && identical(unlist(out$games_missing), "7"))
ok("rotation: three starters, two starts each, 6 IP per start",
   length(tm$rotation$starters) == 3L && all(vapply(tm$rotation$starters, `[[`, 0L, "starts") == 2L) &&
     tm$rotation$starters[[1]]$ip_per_start == 6)
ok("rotation: rest of two days between starts", tm$rotation$starters[[1]]$median_rest_days == 2)
ok("rotation: last turn is s1, s2, s3", identical(vapply(tm$rotation$turn, `[[`, "", "pitcher_id"), c("s1", "s2", "s3")))
roles <- setNames(vapply(tm$bullpen, `[[`, "", "role"), vapply(tm$bullpen, `[[`, "", "pitcher_id"))
ok("bullpen: closer, setup, middle relief by rule",
   identical(unname(roles[c("cl", "su", "mr")]), c("closer", "setup", "middle")) && names(roles)[1] == "cl")
cl <- tm$bullpen[[1]]
ok("bullpen: closer entered in the 9th six times, all with a 1-3 run lead, gmLI joined",
   cl$entry_inning[["9+"]] == 6L && cl$entry_score[["lead_1_3"]] == 6L && cl$gm_li == 1.91 && cl$games_finished == 6L)
mr <- tm$bullpen[[which(names(roles) == "mr")]]
ok("bullpen: no FanGraphs row gives a null gmLI", is.null(mr$gm_li))
lz <- tm$lineups
ok("lineups: games split by opposing starter hand", lz$games == 6L && lz$games_vs_rhp == 4L && lz$games_vs_lhp == 2L)
ok("lineups: leadoff vs RHP is the lefty, vs LHP the righty",
   lz$batting_order_vs_rhp[[1]]$players[[1]]$player_id == "lefty" &&
     lz$batting_order_vs_lhp[[1]]$players[[1]]$player_id == "righty")
first_base <- Filter(function(x) x$position == "1B", lz$positions)[[1]]
catcher <- Filter(function(x) x$position == "C", lz$positions)[[1]]
ok("lineups: 1B is a platoon, C is not", isTRUE(first_base$platoon) && !isTRUE(catcher$platoon))
ok("lineups: two distinct lineups", lz$distinct_lineups == 2L)

# ---- stage wrapper with fake fetchers -----------------------------------------------------------
sched <- data.frame(game_pk = 1:3, game_type = c("R", "R", "S"),
                    status_detailed_state = c("Final", "Final", "Final"),
                    official_date = c("2026-04-01", "2026-04-02", "2026-03-01"),
                    teams_home_team_id = rep(137L, 3), teams_home_team_name = "San Francisco Giants",
                    teams_away_team_id = rep(109L, 3), teams_away_team_name = "Arizona Diamondbacks",
                    stringsAsFactors = FALSE)
sf <- tempfile(fileext = ".rds"); saveRDS(sched, sf)
cache <- tempfile(fileext = ".rds")
calls <- 0L
fb <- function(pk) { calls <<- calls + 1L; if (pk == "2") NULL else box }
fp <- function(pk) pbp
res <- run_export_rotation_bullpen(schedule_file = sf, fg_pitchers_file = tempfile(), extract_cache_file = cache,
                                   output_json = WEB_JSON_ROTATION_BULLPEN, fetch_box = fb, fetch_pbp = fp,
                                   now = as.POSIXct("2026-12-10 08:00:00", tz = "UTC"))
j <- jsonlite::fromJSON(WEB_JSON_ROTATION_BULLPEN, simplifyVector = FALSE)
ok("stage: spring game ignored, failed game listed as missing",
   j$games == 1L && j$games_expected == 2L && identical(unlist(j$games_missing), "2"))
ok("stage: team names from the schedule", setequal(vapply(j$teams, `[[`, "", "team_name"),
                                                    c("Arizona Diamondbacks", "San Francisco Giants")))
ok("stage: generated_at stamped", j$generated_at == "2026-12-10T08:00:00Z")
calls <- 0L
run_export_rotation_bullpen(schedule_file = sf, fg_pitchers_file = tempfile(), extract_cache_file = cache,
                            output_json = WEB_JSON_ROTATION_BULLPEN, fetch_box = fb, fetch_pbp = fp)
ok("stage: cached game not fetched again (only the missing one is retried)", calls == 1L)

txt <- tolower(paste(readLines("mlb_rotation_bullpen.R", warn = FALSE), collapse = "\n"))
# The policy's words, hyphen-split so this file does not trip the plain-text diff check itself.
words <- gsub("-", "", c("b-et", "b-ets", "b-etting", "wa-ger", "money-line", "par-lay", "sports-book",
                         "book-maker", "v-ig", "spr-eads?", "gamb-ling"))
pat <- sprintf("\\b(%s)\\b|%s", paste(words, collapse = "|"), paste(c("over", "under"), collapse = "/"))
ok("no forbidden terms (CLAUDE.md term policy) in the stage script", !grepl(pat, txt, perl = TRUE))

cat(sprintf("\n%d failures\n", failures))
if (failures > 0L) quit(status = 1L)
