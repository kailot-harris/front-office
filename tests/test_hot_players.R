# ==============================================================================
# tests/test_hot_players.R - the shared window, score and board-file helpers in
# R/hot_players.R (offline, made-up players). The Hot Players board itself was
# retired into the League Leaders windows; the Change board and R/leaders_windows.R
# still use these helpers.
# Usage: Rscript tests/test_hot_players.R
# ==============================================================================
f <- sub("^--file=", "", commandArgs(FALSE)[grepl("^--file=", commandArgs(FALSE))])
if (length(f) == 1L) setwd(file.path(dirname(normalizePath(f)), ".."))
passes <- 0L; failures <- 0L
ok <- function(label, cond) if (isTRUE(cond)) { passes <<- passes + 1L; cat("  PASS ", label, "\n") } else { failures <<- failures + 1L; cat("  FAIL ", label, "\n") }
fails <- function(expr) inherits(try(expr, silent = TRUE), "try-error")
suppressPackageStartupMessages(library(jsonlite))
source("R/standard_scores.R"); source("R/hot_players.R")

D0 <- as.Date("2026-10-20")
games <- function(id, n, pts, team = "LAL", min = 30, pos = "G", start = 0, name = paste("Player", id), stl = 1) data.frame(
  game_id = sprintf("%s-%03d", id, start + seq_len(n)), season = 2027L, season_type = 2L, game_date = as.character(D0 + start + seq_len(n)),
  athlete_id = id, athlete_display_name = name, team_abbreviation = team, opponent_team_abbreviation = "BOS",
  athlete_position_abbreviation = pos, minutes = min, did_not_play = FALSE, points = pts, rebounds = 5, assists = seq_len(n) %% 3 + 1,
  steals = stl, blocks = 0, three_point_field_goals_made = 2, stringsAsFactors = FALSE)

cat("\n[1] Cleaning\n")
b <- games("5000001", 12, 10)
x <- rbind(b, transform(b[1, ], game_id = "allstar", team_abbreviation = "EAST"), transform(b[1, ], game_id = "dnp", did_not_play = TRUE, minutes = NA),
           transform(b[1, ], game_id = "pre", season_type = 1L))
ok("All-Star, did-not-play and preseason rows are left out", nrow(hp_clean_box(x)) == 12)
ok("an exact copy under a second id is dropped", nrow(hp_clean_box(rbind(b, transform(b, athlete_id = "5000999")))) == 12)
ok("a same-name pair with different stats stops the run", fails(hp_clean_box(rbind(b, transform(b, athlete_id = "5000999", points = 1)))))
ok("missing points among played rows stops the run", fails(hp_clean_box(transform(b, points = NA_real_))))
ok("rows without a name are not treated as copies", nrow(hp_clean_box(rbind(transform(b, athlete_display_name = NA), transform(b, athlete_id = "5000999", athlete_display_name = NA)))) == 24)

cat("\n[2] Windows\n")
d <- hp_clean_box(games("5000001", 19, c(rep(10, 10), rep(30, 9))))
r <- hp_window_rows(d, 9L, max(d$date))
ok("last 9 average uses only the last 9", r$now_pts == 30)
ok("usual uses only the games before the window", r$usual_pts == 10 && r$earlier_games == 10)
r <- hp_window_rows(d[-1, ], 9L, max(d$date))
ok("usual is blank with 9 earlier games", is.na(r$usual_pts) && r$now_pts == 30)
ok("under 15 minutes over the window is left out", is.null(hp_window_rows(hp_clean_box(games("5000001", 9, 10, min = 14.9)), 9L, D0 + 9)))
ok("minutes are averaged over the window, not the season", is.null(hp_window_rows(hp_clean_box(games("5000001", 19, 10, min = c(rep(40, 10), rep(10, 9)))), 9L, D0 + 19)))
ok("15 minutes exactly counts", nrow(hp_window_rows(hp_clean_box(games("5000001", 9, 10, min = 15)), 9L, D0 + 9)) == 1)
ok("a last game 14 days ago counts, 15 does not", !is.null(hp_window_rows(d, 9L, max(d$date) + 14)) && is.null(hp_window_rows(d, 9L, max(d$date) + 15)))
tr <- hp_clean_box(rbind(games("5000001", 5, 10, "LAL"), games("5000001", 4, 28, "GS", start = 5)))
r <- hp_window_rows(tr, 9L, max(tr$date))
ok("a traded player keeps both teams' games and shows the newest team", r$now_pts == 18 && r$team == "GS")
ok("later games never change an earlier date's rows", identical(hp_window_rows(d, 9L, D0 + 12), hp_window_rows(d[d$date <= D0 + 12, ], 9L, D0 + 12)))

cat("\n[3] Scores\n")
now <- as.numeric(1:11)                                   # mean 6, SD sqrt(11)
s <- hp_score(now, rep(6, 11), "plain")
ok("z by hand: (11 - 6) / sqrt(11) = 1.51", s$z[11] == 1.51 && s$usual_z[11] == 0 && s$diff[11] == 1.51)
s <- hp_score(now, c(rep(NA, 10), 4), "sqrt")
ok("square-root scale by hand", s$z[11] == round((sqrt(11) - mean(sqrt(1:11))) / sd(sqrt(1:11)), 2) && s$usual_z[11] == round((2 - mean(sqrt(1:11))) / sd(sqrt(1:11)), 2))
ok("a blank usual gives a blank difference, not 0", all(is.na(s$usual_z[1:10])) && all(is.na(s$diff[1:10])))
ok("the difference is the two shown scores subtracted", s$diff[11] == round(s$z[11] - s$usual_z[11], 2))
ok("fewer than 10 players: no scores", all(is.na(hp_score(1:9, 1:9, "plain")$z)))
ok("everyone equal: no scores", all(is.na(hp_score(rep(3, 12), rep(3, 12), "plain")$z)))

cat("\n[4] Board file guards\n")
tmp <- tempfile("hpb"); dir.create(tmp); fp <- function(x) file.path(tmp, x)
# a board file on disk with the board's own parts (a season alone is not a board)
B <- function(season, date) sprintf('{"season":"%s","through_date":%s,"windows":[],"boards":[]}', season, if (is.na(date)) "null" else sprintf('"%s"', date))
w <- function(txt, name = "out.json") { writeLines(txt, fp(name)); fp(name) }
ok("a whole board reads; unreadable, season-less and part-less files do not",
   !is.null(hp_read_board(w(B("2026-27", "2026-12-20")))) && is.null(hp_read_board(w("{"))) && is.null(hp_read_board(w('{"season":2027}'))) &&
     is.null(hp_read_board(w('{"season":"2026-27"}'))) && is.null(hp_read_board(w('{"season":"2026-27","windows":[]}'))) && is.null(hp_read_board(fp("none.json"))))
ok("a board's own check can refuse it", is.null(hp_read_board(w(B("2026-27", NA)), check = function(j) FALSE)) && !is.null(hp_read_board(w(B("2026-27", NA)), check = function(j) TRUE)))
ok("no board yet: an empty one may be written", hp_may_write_empty(fp("none.json"), "2026-27"))
ok("another season's board may be replaced by an empty one", hp_may_write_empty(w(B("2025-26", "2026-04-12")), "2026-27"))
ok("this season's empty board may be rewritten", hp_may_write_empty(w(B("2026-27", NA)), "2026-27"))
ok("this season's open board is never emptied", !hp_may_write_empty(w(B("2026-27", "2026-12-20")), "2026-27"))
for (bad in c("", '{"season":"2026-27"', '{"through_date":null}', '{"season":2027}', '{"season":"2026-27"}', '{"season":"2026-27","through_date":null}', '{"season":"2026-27","through_date":null,"windows":[]}')) {
  if (nzchar(bad)) w(bad) else { unlink(fp("out.json")); file.create(fp("out.json")) }
  ok(sprintf("an unreadable or partial file is not replaced by an empty board (%s)", if (nzchar(bad)) bad else "0 bytes"), !hp_may_write_empty(fp("out.json"), "2026-27")) }
ok("a shorter input never rolls an open board back to an older date", hp_board_is_newer(w(B("2026-27", "2026-12-20")), "2026-27", as.Date("2026-11-02")))
ok("the same date again (a rerun) writes", !hp_board_is_newer(w(B("2026-27", "2026-11-02")), "2026-27", as.Date("2026-11-02")))
ok("last season's later board does not stop this season's", !hp_board_is_newer(w(B("2025-26", "2027-04-12")), "2026-27", D0 + 13))
ok("an empty board (null date) does not stop it", !hp_board_is_newer(w(B("2026-27", NA)), "2026-27", D0))
ok("a through_date that is not a date does not error and does not stop the run", !fails(hp_board_is_newer(w(B("2026-27", "junk")), "2026-27", D0)) && !hp_board_is_newer(fp("out.json"), "2026-27", D0))
ok("a missing file is never newer", !hp_board_is_newer(fp("none.json"), "2026-27", D0))
box <- do.call(rbind, lapply(1:12, function(i) games(as.character(5000000 + i), 19, i, team = if (i %% 2) "LAL" else "BOS", pos = c("G", "F", "C")[i %% 3 + 1])))
ok("a team missing after two weeks stops the run", fails(hp_check_teams(hp_clean_box(box))) && !fails(hp_check_teams(hp_clean_box(box[box$game_date <= as.character(D0 + 10), ]))))
ok("the team check names the stage that asked", grepl("^change board: only", tryCatch(hp_check_teams(hp_clean_box(box), "change board"), error = conditionMessage)))
ok("a game both teams played counts once", length(unique(hp_clean_box(rbind(games("5000001", 1, 10), transform(games("5000002", 1, 10, team = "BOS"), game_id = "5000001-001", opponent_team_abbreviation = "LAL")))$game_id)) == 1)
ok("a blank name falls back to an earlier one, else says so", {
  bn <- box; bn$athlete_display_name[bn$athlete_id == "5000012" & bn$game_id == "5000012-019"] <- NA; bn$athlete_display_name[bn$athlete_id == "5000011"] <- NA
  dn <- hp_clean_box(bn); wr <- hp_window_rows(dn, 9L, max(dn$date)); nm <- wr$name; "Player 5000012" %in% nm && "Name not listed" %in% nm && !anyNA(nm) })
ok("team codes are mapped to the site's", identical(hp_site_team(c("GS", "NY", "LAL")), c("GSW", "NYK", "LAL")))
ok("the difference is off (owner 2026-12-21)", identical(HP_SHOW_DIFF, FALSE))

cat("\n[5] Rookies\n")
prior <- data.frame(player_id = c("5000001", "5000002"), last_season = 2026L)
ok("known id FALSE, new id TRUE, old unlisted id unknown", identical(hp_rookie(c("5000001", "5000003", "2500000"), prior, 2027L), c(FALSE, TRUE, NA)))
ok("a list that stops before last season gives unknown", all(is.na(hp_rookie(c("5000001", "5000003"), prior, 2028L))))
pr <- read.csv("data/nba_prior_player_ids.csv", colClasses = c("character", "integer"))
ok("committed list: unique ids, reaches 2025-26, holds LeBron James and Mario Hezonja", !anyDuplicated(pr$player_id) && max(pr$last_season) == 2026 && all(c("1966", "2991282") %in% pr$player_id))

cat("\n[6] Prior ids and the reliability file\n")
up <- new.env(); sys.source("tools/update_prior_player_ids.R", envir = up)
u <- up$merge_prior_ids(prior, c("5000002", "5000007"), 2027L)
ok("the yearly update adds new ids and moves known ones on", identical(u$player_id, c("5000001", "5000002", "5000007")) && identical(u$last_season, c(2026L, 2027L, 2027L)))
R <- jsonlite::fromJSON("docs/research/hot_players_reliability.json")
ok("committed reliability result covers every stat and window at the bars", nrow(R$results) == 21 && all(R$results$status == ifelse(R$results$r >= .7, "ranked", ifelse(R$results$r >= .5, "early_read", "hidden"))))

cat(sprintf("\n%d passed, %d failed\n", passes, failures)); if (failures) quit(status = 1)
