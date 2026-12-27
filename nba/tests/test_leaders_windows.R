# ==============================================================================
# tests/test_leaders_windows.R - Last 5 / 9 / 18 game windows on the league
# leaders cards (League Leaders game windows design, 2026-12-22)
#
# Offline (no cache, no network). Checks R/leaders_windows.R and its wiring in
# build_player_leaders.R against the retired Hot Players board's own functions
# (R/hot_players.R), so the reliability study still applies:
#   1. test_clean_matches_hot_players
#   2. test_window_pool_matches_hot_players
#   3. test_reliability_from_file
#   4. test_windows_wait
#   5. test_traded_player_window
#   6. test_recent_trim
#   7. test_size_limit
#   8. payload blocks (pl_read_recent, pl_read_players)
#   9. test_refresh_new_player
#  10. test_refresh_old_schema
#  11. test_refresh_rolls_window
#  12. test_refresh_returning_player
#  13. test_refresh_all_star_ignored
#  14. test_build_after_all_star (ruling R9)
#  15. test_window_failure_isolated (ruling R12)
#
# Usage: Rscript tests/test_leaders_windows.R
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

Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
ple <- new.env(parent = globalenv())
suppressMessages(sys.source(file.path(REPO_ROOT, "build_player_leaders.R"), envir = ple))
Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN")
REL_PATH <- file.path(REPO_ROOT, "docs", "research", "hot_players_reliability.json")
rel <- jsonlite::fromJSON(REL_PATH, simplifyVector = FALSE)
rel_of <- function(n, s) Filter(function(r) r$window == n && r$stat == s, rel$results)[[1]]

# ---------------------------------------------------------------------------
# Synthetic hoopR box (ESPN codes): GS v LAL (West), NY v BOS (East), 20 dates.
# Plus an All-Star game (EAST v WEST), an exhibition with one NBA side (NO v
# PERTH), a 0-minute row, a player listed twice under two ids, a player traded
# from LAL to BOS after 3 games, a player inactive for the last 15 days and a
# low-minutes player.
set.seed(20261222)
D0 <- as.Date("2026-10-20")
TEAM_ID <- c(GS = "9", LAL = "13", NY = "18", BOS = "2", EAST = "31", WEST = "32", NO = "3", PERTH = "99")
roster <- data.frame(id = as.character(4100001:4100024), team = rep(c("GS", "LAL", "NY", "BOS"), each = 6L),
                     pos = rep(c("PG", "SG", "SF", "PF", "C", "G"), 4L), stringsAsFactors = FALSE)
roster$name <- sprintf("Player %02d", seq_len(nrow(roster)))
TRADED <- "4100099"; INACTIVE <- roster$id[3]; LOWMIN <- roster$id[9]; DUP_KEEP <- roster$id[20]; DUP_COPY <- "4100500"
box_rows <- function(gid, date, tm, opp, who, min = NULL) {
  n <- nrow(who)
  fga <- sample(5:20, n, TRUE); fgm <- pmin(fga, sample(2:10, n, TRUE))
  fg3a <- pmin(fga, sample(0:8, n, TRUE)); fg3m <- pmin(fg3a, fgm, sample(0:4, n, TRUE))
  fta <- sample(0:8, n, TRUE); ftm <- pmin(fta, sample(0:7, n, TRUE))
  oreb <- sample(0:4, n, TRUE); dreb <- sample(1:9, n, TRUE)
  data.frame(game_id = gid, season = 2027L, season_type = 2L, game_date = as.character(date),
             athlete_id = who$id, athlete_display_name = who$name, team_id = TEAM_ID[[tm]],
             team_abbreviation = tm, opponent_team_abbreviation = opp, athlete_position_abbreviation = who$pos,
             minutes = if (is.null(min)) sample(16:38, n, TRUE) else min, did_not_play = FALSE,
             field_goals_made = fgm, field_goals_attempted = fga, three_point_field_goals_made = fg3m,
             three_point_field_goals_attempted = fg3a, free_throws_made = ftm, free_throws_attempted = fta,
             offensive_rebounds = oreb, defensive_rebounds = dreb, rebounds = oreb + dreb,
             assists = sample(0:10, n, TRUE), steals = sample(0:3, n, TRUE), blocks = sample(0:3, n, TRUE),
             turnovers = sample(0:5, n, TRUE), points = 2 * fgm + fg3m + ftm, stringsAsFactors = FALSE)
}
traded <- data.frame(id = TRADED, team = NA, pos = "SF", name = "Traded Guy", stringsAsFactors = FALSE)
rows <- list()
for (k in 1:20) {
  for (pair in list(c("GS", "LAL", "a"), c("NY", "BOS", "b"))) {
    gid <- sprintf("4019%02d%s", k, pair[3])
    for (s in 1:2) {
      tm <- pair[s]; opp <- pair[3 - s]
      who <- roster[roster$team == tm, , drop = FALSE]
      if (k > 5) who <- who[who$id != INACTIVE, , drop = FALSE]
      if (tm == "LAL" && k %in% 12:14) who <- rbind(who, traded)
      if (tm == "BOS" && k %in% 15:20) who <- rbind(who, traded)
      mins <- ifelse(who$id == LOWMIN, 10, sample(16:38, nrow(who), TRUE))
      rows[[length(rows) + 1L]] <- box_rows(gid, D0 + k, tm, opp, who, mins)
    }
  }
}
pb <- do.call(rbind, rows)
# All-Star (both sides non-NBA), exhibition (one side non-NBA): filed as regular season.
asg <- rbind(box_rows("allstar", D0 + 10, "EAST", "WEST", roster[roster$team %in% c("NY", "BOS"), ][1:5, ]),
             box_rows("allstar", D0 + 10, "WEST", "EAST", roster[roster$team %in% c("GS", "LAL"), ][1:5, ]))
exh <- rbind(box_rows("exhib", D0 + 11, "NO", "PERTH", data.frame(id = "4100700", team = "NO", pos = "C", name = "Pel Man")),
             box_rows("exhib", D0 + 11, "PERTH", "NO", data.frame(id = "4100701", team = "PERTH", pos = "G", name = "Perth Man")))
pb <- rbind(pb, asg, exh)
# 0-minute row (not did-not-play): out of the windows.
zero <- which(pb$athlete_id == roster$id[1] & pb$game_id == "401901a")
pb$minutes[zero] <- 0
# Duplicate id: an exact copy of DUP_KEEP's rows under a second id.
dup <- pb[pb$athlete_id == DUP_KEEP, , drop = FALSE]; dup$athlete_id <- DUP_COPY
pb <- rbind(pb, dup)
tb <- stats::aggregate(cbind(field_goals_made, field_goals_attempted, free_throws_attempted, turnovers,
                             offensive_rebounds, defensive_rebounds) ~ game_id + team_id + team_abbreviation +
                         opponent_team_abbreviation + game_date + season_type, data = pb, FUN = sum)

g <- ple$pl_game_rows_from_box(pb, tb)
clean <- ple$lw_clean_rows(g)
d <- ple$hp_clean_box(pb)
AS_OF <- max(d$date)
totals <- ple$pl_add_games(ple$pl_empty_totals(), clean)
CONF <- c(GSW = "West", LAL = "West", NYK = "East", BOS = "East")
players <- ple$pl_player_table(totals, CONF, NULL, 2027L)
recent <- ple$lw_recent(clean, AS_OF)

# ---------------------------------------------------------------------------
cat("1. test_clean_matches_hot_players\n")
key <- function(gid, pid) sort(paste(gid, pid))
ok("the fixture has an All-Star game, an exhibition, a 0-minute row and a duplicate id in the leaders rows",
   all(c("allstar", "exhib") %in% g$game_id) && any(g$min == 0) && DUP_COPY %in% g$player_id)
ok("(game_id, player_id) set from lw_clean_rows() equals hp_clean_box()'s",
   identical(key(clean$game_id, clean$player_id), key(d$game_id, d$id)))
ok("All-Star, exhibition, 0-minute and duplicate rows are out",
   !any(clean$game_id %in% c("allstar", "exhib")) && all(clean$min > 0) && !(DUP_COPY %in% clean$player_id) &&
     DUP_KEEP %in% clean$player_id)
ok("opp is the other team in the same game (site codes)",
   all(clean$opp[clean$team == "GSW"] == "LAL") && all(clean$opp[clean$team == "NYK"] == "BOS"))
bad <- g; bad$pts[bad$player_id == DUP_COPY][1] <- 99
ok("a same-name pair with different stats stops", inherits(try(ple$lw_clean_rows(bad), silent = TRUE), "try-error"))

# ---------------------------------------------------------------------------
cat("2. test_window_pool_matches_hot_players\n")
for (n in ple$HP_WINDOWS) {
  fr <- ple$lw_window_frame(recent, n, AS_OF)
  hp_ids <- sort(names(ple$hp_eligible(d, n, AS_OF)))
  ok(sprintf("last %d: qualifying players equal hp_eligible() (%d players)", n, length(hp_ids)),
     length(hp_ids) > 0L && identical(sort(fr$player_id), hp_ids))
  hr <- ple$hp_window_rows(d, n, AS_OF)
  m <- match(hr$id, fr$player_id)
  ok(sprintf("last %d: window pts average equals hp_window_rows() now_pts to 1e-9", n),
     !anyNA(m) && all(abs(fr$pts[m] - hr$now_pts) < 1e-9))
  w <- ple$lw_window(recent, n, AS_OF, rel, players)
  ok(sprintf("last %d: pts card counts every qualifier", n), w$cards$pts$views$all.all.all$count == nrow(fr))
  if (identical(rel_of(n, "pts")$status, "ranked")) {
    hs <- ple$hp_score(hr$now_pts, hr$usual_pts, rel$scales$pts$z_type)
    top <- w$cards$pts$views$all.all.all$rows[[1]]
    tid <- players$player_id[top[[1]] + 1L]
    ok(sprintf("last %d: league percentile and z of the top scorer equal hp_score()", n),
       isTRUE(all.equal(top[[8]], hs$percentile[hr$id == tid])) && isTRUE(all.equal(top[[9]], hs$z[hr$id == tid])))
  }
}

# ---------------------------------------------------------------------------
cat("3. test_reliability_from_file\n")
w5 <- ple$lw_window(recent, 5L, AS_OF, rel, players)
w9 <- ple$lw_window(recent, 9L, AS_OF, rel, players)
w18 <- ple$lw_window(recent, 18L, AS_OF, rel, players)
ok("window shape: games, through_date, six cards keyed by stat",
   w9$games == 9L && identical(w9$through_date, as.character(AS_OF)) &&
     identical(names(w9$cards), ple$LW_STATS) && identical(w9$cards$blk$key, "blk"))
ok("stl at 5 is hidden with no rows and a note",
   identical(w5$cards$stl$reliability_status, "hidden") && length(w5$cards$stl$views) == 0L &&
     grepl("Not stable enough over the last 5 games", w5$cards$stl$note, fixed = TRUE))
ok("hidden note quotes the file's figure",
   grepl(sprintf("%.2f", rel_of(5, "stl")$r), w5$cards$stl$note, fixed = TRUE))
blk <- w9$cards$blk
ok("blk at 9 is early_read with rows whose rank is NA",
   identical(blk$reliability_status, "early_read") && length(blk$views$all.all.all$rows) > 0L &&
     all(vapply(blk$views$all.all.all$rows, function(r) is.na(r[[2]]), logical(1))))
ok("early read note quotes the file's figure and bar",
   grepl(sprintf("%.2f", rel_of(9, "blk")$r), blk$note, fixed = TRUE) &&
     grepl(sprintf("%.2f", rel$bars$ranked), blk$note, fixed = TRUE))
ok("early read rows publish no percentile or z",
   all(vapply(blk$views$all.all.all$rows, function(r) all(is.na(unlist(r[6:9]))), logical(1))))
pts18 <- w18$cards$pts
ok("pts at 18 is ranked, reliability read from the file",
   identical(pts18$reliability_status, "ranked") && identical(pts18$reliability, rel_of(18, "pts")$r) &&
     is.null(pts18$note))
ok("ranked rows rank from 1 and carry 24 views",
   identical(as.integer(pts18$views$all.all.all$rows[[1]][[2]]), 1L) && length(pts18$views) == 24L)
v18 <- vapply(pts18$views$all.all.all$rows, function(r) r[[3]], 0)
ok("ranked by window average, highest first", !is.unsorted(rev(v18)))
z_pos <- vapply(pts18$views$all.all.all$rows, function(r) r[[7]], 0)
pg <- players$position_group[vapply(pts18$views$all.all.all$rows, function(r) r[[1]], 0L) + 1L]
fr18 <- ple$lw_window_frame(recent, 18L, AS_OF)
small <- names(which(table(players$position_group[match(fr18$player_id, players$player_id)]) < ple$SS_MIN_GROUP))
ok("position z is null when the group has fewer than SS_MIN_GROUP players",
   length(small) > 0L && all(is.na(z_pos[pg %in% small | is.na(pg)])))
ok("window rows: sample and required are the window's games",
   all(vapply(pts18$views$all.all.all$rows, function(r) r[[4]] == 18 && r[[5]] == 18, logical(1))))
stop_msg <- tryCatch(ple$lw_window(recent, 9L, AS_OF, rel, players[players$player_id != roster$id[1], ]),
                     error = function(e) conditionMessage(e))
ok("a window player missing from the player table stops with a message",
   is.character(stop_msg) && grepl(roster$id[1], stop_msg, fixed = TRUE))
ok("every window card carries z_type read from the file's scales (hidden cards too)",
   all(vapply(list(w5, w9, w18), function(w) all(vapply(ple$LW_STATS, function(s)
     identical(w$cards[[s]]$z_type, rel$scales[[s]]$z_type), logical(1))), logical(1))))

# ---------------------------------------------------------------------------
cat("4. test_windows_wait\n")
ww <- ple$lw_windows(recent, 149L, AS_OF, rel, players)
ok("149 league games: three windows, all waiting, no cards",
   length(ww) == 3L && all(vapply(ww, function(w) identical(w$status, "waiting") && is.null(w$cards), logical(1))))
ok("waiting windows say when they open and how many games there are",
   all(vapply(ww, function(w) w$opens_after_league_games == ple$HP_MIN_LEAGUE_GAMES && w$league_games == 149L, logical(1))) &&
     identical(vapply(ww, `[[`, 0L, "games"), ple$HP_WINDOWS))
ok("waiting windows carry through_date null (the contract's strict window schema needs the key)",
   all(vapply(ww, function(w) "through_date" %in% names(w) && identical(w$through_date, NA_character_), logical(1))))
wo <- ple$lw_windows(recent, 150L, AS_OF, rel, players)
ok("150 league games: open with cards",
   all(vapply(wo, function(w) identical(w$status, "open") && length(w$cards) == 6L, logical(1))))

# ---------------------------------------------------------------------------
cat("5. test_traded_player_window\n")
fr9 <- ple$lw_window_frame(recent, 9L, AS_OF)
tg <- clean[clean$player_id == TRADED, , drop = FALSE]
ok("traded player: 3 LAL then 6 BOS games in the rows",
   sum(tg$team == "LAL") == 3L && sum(tg$team == "BOS") == 6L)
ok("traded player qualifies for the last 9 with all 9 games counted",
   TRADED %in% fr9$player_id && abs(fr9$pts[fr9$player_id == TRADED] - mean(tg$pts)) < 1e-9)
ok("traded player: conference East", players$conference[players$player_id == TRADED] == "East")
ok("traded player is not in the last 18", !(TRADED %in% ple$lw_window_frame(recent, 18L, AS_OF)$player_id))

# ---------------------------------------------------------------------------
cat("6. test_recent_trim\n")
per <- table(recent$player_id)
ok("recent_games fields", identical(names(recent), ple$LW_RECENT_FIELDS))
ok("no player has more than 18 rows, and a 20-game player has 18", max(per) <= 18L && per[[roster$id[2]]] == 18L)
ok("the newest 18 are kept", min(recent$game_date[recent$player_id == roster$id[2]]) == as.character(D0 + 3))
last <- tapply(as.Date(clean$game_date), clean$player_id, max)
ok("every player with a game this season is in it (ruling R8), however old his last game",
   setequal(names(per), unique(clean$player_id)))
ok("a player whose last game is 15 days old is still present, with all his games",
   as.integer(AS_OF - last[[INACTIVE]]) == 15L && per[[INACTIVE]] == sum(clean$player_id == INACTIVE))

# ---------------------------------------------------------------------------
cat("7. test_size_limit\n")
tmpd <- tempfile("lw_"); dir.create(tmpd)
big <- file.path(tmpd, "big.json")
e <- tryCatch(ple$pl_write_payload(list(pad = strrep("a", ple$LW_MAX_BYTES)), big), error = function(e) conditionMessage(e))
ok("over LW_MAX_BYTES stops with 'over the 1.5 MB limit' and writes nothing",
   is.character(e) && grepl("over the 1.5 MB limit", e, fixed = TRUE) &&
     grepl("player_leaders.json is [0-9]+ bytes", e) && !file.exists(big))
ok("LW_MAX_BYTES is 1.5 MB", ple$LW_MAX_BYTES == 1572864)
# The limit is on the file as written (writeLines adds the line ending), not the JSON text alone.
pad_for <- function(bytes) list(pad = strrep("a", bytes - nchar('{"pad":""}', type = "bytes")))
edge <- file.path(tmpd, "edge.json")
e_edge <- tryCatch(ple$pl_write_payload(pad_for(ple$LW_MAX_BYTES), edge), error = function(e) conditionMessage(e))
ok("JSON text of exactly LW_MAX_BYTES bytes is over the limit once written; nothing written",
   is.character(e_edge) && grepl("over the 1.5 MB limit", e_edge, fixed = TRUE) && !file.exists(edge))
fits <- file.path(tmpd, "fits.json")
ple$pl_write_payload(pad_for(ple$LW_MAX_BYTES - 2L), fits)
ok("a file that fits once written (line ending included) is written",
   file.exists(fits) && file.size(fits) <= ple$LW_MAX_BYTES)

# ---------------------------------------------------------------------------
cat("8. payload blocks\n")
team_games <- ple$pl_team_games_from_rows(g[, c("game_id", "team_id", "team")])
# Team-conference fixture in projections_season_teams.json's shape (team,
# conference): all 30 NBA teams, written to tempdir() so the test never reads the
# published data folder (which the morning run rewrites).
TEAM_CONF_EAST <- c("ATL", "BOS", "BKN", "CHA", "CHI", "CLE", "DET", "IND", "MIA", "MIL", "NYK", "ORL", "PHI", "TOR", "WAS")
TEAM_CONF_WEST <- c("DAL", "DEN", "GSW", "HOU", "LAC", "LAL", "MEM", "MIN", "NOP", "OKC", "PHX", "POR", "SAC", "SAS", "UTA")
teams_json <- file.path(tempdir(), "lw_team_conferences.json")
writeLines(jsonlite::toJSON(data.frame(team = c(TEAM_CONF_EAST, TEAM_CONF_WEST),
                                       conference = rep(c("East", "West"), each = 15L), stringsAsFactors = FALSE)),
           teams_json)
real_conf <- ple$pl_team_conferences(teams_json)
wi <- list(recent = recent, league_games = 150L, as_of = AS_OF, reliability = rel)
payload <- suppressMessages(ple$pl_build_payload(totals, team_games, unique(clean$game_id), list(),
                                                 list(player_box = "fixture"), season = 2027L,
                                                 players = ple$pl_player_table(totals, real_conf, NULL, 2027L),
                                                 team_conferences = real_conf, windows_input = wi))
lp <- file.path(tmpd, "player_leaders.json")
ple$pl_write_payload(payload, lp)
before <- jsonlite::fromJSON(lp, simplifyVector = FALSE)
ok("payload: three windows, open", length(before$windows) == 3L &&
     all(vapply(before$windows, function(w) identical(w$status, "open"), logical(1))))
ok("payload: recent_games {fields, rows}",
   identical(unlist(before$recent_games$fields), ple$LW_RECENT_FIELDS) && length(before$recent_games$rows) == nrow(recent))
ok("payload: hidden card writes views as an empty object",
   grepl('"views":{}', ple$pl_json_text(payload), fixed = TRUE))
ok("pl_read_recent() reads the block back as written",
   isTRUE(all.equal(ple$pl_read_recent(before), recent, check.attributes = FALSE)))
ok("pl_read_recent() is NULL without recent_games", is.null(ple$pl_read_recent(list(season_totals = list()))))
pw <- payload$methods$windows
ok("payload methods.windows: early_read_text from the file's bars",
   is.character(pw$early_read_text) && grepl(sprintf("%.2f", rel$bars$early_read), pw$early_read_text, fixed = TRUE) &&
     grepl(sprintf("%.2f", rel$bars$ranked), pw$early_read_text, fixed = TRUE) &&
     identical(pw$ranked_bar, rel$bars$ranked) && identical(pw$early_read_bar, rel$bars$early_read))
ok("early_read_text names the game-window study, not the season one",
   grepl("game-window reliability study", pw$early_read_text, fixed = TRUE) &&
     !grepl("season sample", pw$early_read_text, fixed = TRUE))
ok("written payload: window cards carry z_type",
   identical(before$windows[[2]]$cards$pts$z_type, rel$scales$pts$z_type) &&
     identical(before$windows[[2]]$cards$blk$z_type, rel$scales$blk$z_type))
wait_lp <- file.path(tmpd, "waiting.json")
ple$pl_write_payload(suppressMessages(ple$pl_build_payload(
  totals, team_games, unique(clean$game_id), list(), list(player_box = "fixture"), season = 2027L,
  players = ple$pl_player_table(totals, real_conf, NULL, 2027L), team_conferences = real_conf,
  windows_input = modifyList(wi, list(league_games = 149L)))), wait_lp)
wait_txt <- paste(readLines(wait_lp, warn = FALSE), collapse = "")
wait_js <- jsonlite::fromJSON(wait_lp, simplifyVector = FALSE)
ok("written waiting windows: through_date key present and null",
   length(gregexpr('"status":"waiting"', wait_txt, fixed = TRUE)[[1]]) == 3L &&
     all(vapply(wait_js$windows, function(w) "through_date" %in% names(w) && is.null(w$through_date), logical(1))))
# pl_json_text()'s fast path writes the same bytes as plain jsonlite (speed fix, 2026-12-25).
plain_json <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, pretty = FALSE, null = "null", na = "null", digits = NA))
ok("pl_json_text: the same bytes as plain jsonlite on the built payload, as read back, and with the waiting windows",
   identical(ple$pl_json_text(payload), plain_json(payload)) && identical(ple$pl_json_text(before), plain_json(before)) &&
     identical(ple$pl_json_text(wait_js), plain_json(wait_js)))
edge <- list(
  list(rows = list(list(1L, "a", TRUE), list(2.5, "b\"q", FALSE), list(NULL, NULL, NULL))),
  list(rows = list(list(1, "x"), list(2, NA))), list(rows = list(list(1, "x"), list(2, 3))),
  list(rows = list(list(1e-20, 123456789012345678), list(-0.1, 1/3), list(1e15, 2^53))),
  list(rows = list(list("caf\u00e9", "\u2014", "\\back"), list("tab\there", "nl\nx", "<>&"))),
  list(rows = list()), list(rows = list(list())), list(a = list(list(1, 2), list(3)), b = NULL, c = NA),
  list(rows = list(list(c(1, 2), 3))), list(nested = list(list(list(1), 2))),
  list(df = data.frame(x = 1:2, y = c("a", "b")), rows = list(list(1, 2))),
  list(rows = list(list(TRUE, NULL), list(NULL, 0L))), list(rows = list(list(Inf, 1), list(NaN, 2))),
  list(rows = list(list(1L, 2L), list(3L, NULL))), list(rows = list(list(1L), list(2.5))),
  list(rows = list(list(NA_real_, NA_character_, NA_integer_), list(1.5, "s", 2L), list(NaN, NULL, NA_integer_))),
  list(rows = list(list(NA, 1), list(2, NA))), list(rows = list(list(NA), list(NA))), list(rows = list(list(NA, TRUE))),
  list(rows = list(list(character(0), 1), list("a", 2))), list(rows = list(list(list(), 1), list(NULL, 2))),
  list(rows = list(list(integer(0)), list(1L))),
  list(note = jsonlite::toJSON(list(a = 1)), rows = list(list(1, 2))), list(rows = list(list(structure("[1]", class = "json"), 2))),
  list(rows = list(list(numeric(0), 1), list(2, 3))), list(rows = list(list(logical(0), "a"), list(TRUE, "b"))),
  list(m = matrix(list(list(list(1, 2), list(3, 4)), list(list(5, 6))), nrow = 1)),
  list(when = as.POSIXlt("2026-12-25 12:00:00", tz = "UTC"), rows = list(list(1, 2))))
# One check per case: an error or a mismatch names its case, and the other cases still run.
for (i in seq_along(edge)) {
  same <- tryCatch(identical(ple$pl_json_text(edge[[i]]), plain_json(edge[[i]])),
                   error = function(e) { cat(sprintf("    edge case %d: error: %s\n", i, conditionMessage(e))); FALSE })
  ok(sprintf("pl_json_text: the same bytes as plain jsonlite on edge case %d of %d", i, length(edge)), same)
}
ok("pl_json_text: blocks of short rows take the fast path (the built cards' rows included); a column mixing types or an empty cell does not",
   !is.null(ple$pl_json_rows_df(list(list(1, "a"), list(2, "b")))) && !is.null(ple$pl_json_rows_df(payload$cards[[1]]$views[[1]]$rows)) &&
     is.null(ple$pl_json_rows_df(list(list(1, "a"), list("b", 2)))) && is.null(ple$pl_json_rows_df(list(list(character(0), 1)))))
ok("pl_read_players() reads the player table back",
   identical(ple$pl_read_players(before)$player_id, ple$pl_player_table(totals, real_conf, NULL, 2027L)$player_id))

# ---------------------------------------------------------------------------
cat("9. test_refresh_new_player (a real ESPN summary: MEM v CHA, every player new)\n")
fx <- jsonlite::fromJSON(file.path(REPO_ROOT, "tests", "fixtures", "espn_summary_401910036.json"), simplifyVector = FALSE)
m <- data.frame(game_id = "401910036", game_date = "2026-11-23", is_completed = TRUE, stringsAsFactors = FALSE)
pfield <- function(p, id, f) { k <- match(f, unlist(p$players$fields)); i <- match("player_id", unlist(p$players$fields))
  hit <- Filter(function(r) identical(r[[i]], id), p$players$rows); if (length(hit)) hit[[1]][[k]] else "absent" }
ids_rows <- function(p, rows) { f <- match("player_id", unlist(p$players$fields))
  vapply(rows, function(x) p$players$rows[[x[[1]] + 1L]][[f]], "") }
card_in <- function(p, key) Filter(function(cd) cd$key == key, p$cards)[[1]]
r <- ple$pl_refresh_leaders(lp, m, fetch_summary = function(id) fx)
after <- jsonlite::fromJSON(lp, simplifyVector = FALSE)
ok("refresh updated the file and the windows", identical(r$status, "updated") && identical(r$windows, "updated"))
ok("the player table grew", length(after$players$rows) > length(before$players$rows))
JEROME <- "4065733"; ANDERSON <- "5060701"   # MEM (West) and CHA (East)
ok("a player first seen tonight: rookie null and his team's conference",
   is.null(pfield(after, JEROME, "rookie")) && identical(pfield(after, JEROME, "conference"), "West") &&
     identical(pfield(after, ANDERSON, "conference"), "East"))
pts_after <- card_in(after, "pts")
ok("he is listed where he qualifies: points, all.all.all and his conference, never under Rookies",
   JEROME %in% ids_rows(after, pts_after$views$all.all.all$rows) &&
     JEROME %in% ids_rows(after, pts_after$views$West.all.all$rows) &&
     !(JEROME %in% ids_rows(after, pts_after$views$East.all.all$rows)) &&
     !(JEROME %in% ids_rows(after, pts_after$views$all.rookies.all$rows)))
rec_after <- ple$pl_read_recent(after)
ok("tonight's played rows join recent_games; the earlier rows stay",
   sum(rec_after$game_id == "401910036") == 22L && JEROME %in% rec_after$player_id &&
     nrow(rec_after) == nrow(recent) + 22L)
ok("windows now run through tonight, one more league game",
   all(vapply(after$windows, function(w) identical(w$through_date, "2026-11-23") && w$league_games == 151L, logical(1))))
ok("windows' player indices point into the new table (named players are window qualifiers)",
   all(ids_rows(after, after$windows[[2]]$cards$pts$views$all.all.all$rows) %in%
         ple$lw_window_frame(rec_after, 9L, as.Date("2026-11-23"))$player_id))
# His team has no conference: the whole refresh stops and the file is unchanged.
lp_nc <- file.path(tmpd, "noconf.json")
nc <- before; nc$team_conferences[["MEM"]] <- NULL
ple$pl_write_payload(nc, lp_nc)
md5_nc <- unname(tools::md5sum(lp_nc))
e_nc <- tryCatch(ple$pl_refresh_leaders(lp_nc, m, fetch_summary = function(id) fx), error = function(e) conditionMessage(e))
ok("a new player whose team has no conference stops the refresh, naming the team; file unchanged",
   is.character(e_nc) && grepl("MEM", e_nc, fixed = TRUE) && identical(unname(tools::md5sum(lp_nc)), md5_nc))

# ---------------------------------------------------------------------------
cat("10. test_refresh_old_schema\n")
old <- before; old$schema_version <- 1L
for (k in c("players", "team_conferences", "filters", "windows", "recent_games")) old[[k]] <- NULL
old$cards <- lapply(old$cards, function(cd) { cd$views <- NULL; cd })
lp1 <- file.path(tmpd, "schema1.json")
writeLines(ple$pl_json_text(old), lp1, useBytes = TRUE)
r1 <- ple$pl_refresh_leaders(lp1, m, fetch_summary = function(id) fx)
after1 <- jsonlite::fromJSON(lp1, simplifyVector = FALSE)
ok("schema 1: season cards patched, status updated, windows skipped_old_schema",
   identical(r1$status, "updated") && identical(r1$windows, "skipped_old_schema") &&
     "401910036" %in% unlist(after1$season_totals$game_ids) && is.null(after1$windows) && is.null(after1$recent_games))
ok("schema 1 in, schema 1 out: no players, views or windows written, so the file keeps schema_version 1",
   identical(as.integer(after1$schema_version), 1L) && is.null(after1$players) &&
     all(vapply(after1$cards, function(cd) is.null(cd$views), logical(1))))
# Schema 2 with windows but no player table: windows are dropped, with a message.
nt <- before; nt$team_conferences <- NULL
lp2 <- file.path(tmpd, "notable.json")
writeLines(ple$pl_json_text(nt), lp2, useBytes = TRUE)
msgs <- character(0)
r2 <- withCallingHandlers(ple$pl_refresh_leaders(lp2, m, fetch_summary = function(id) fx),
                          message = function(e) { msgs <<- c(msgs, conditionMessage(e)); invokeRestart("muffleMessage") })
ok("windows without team conferences: dropped, skipped_old_schema, and a message says so",
   identical(r2$windows, "skipped_old_schema") && is.null(jsonlite::fromJSON(lp2, simplifyVector = FALSE)$windows) &&
     any(grepl("windows", msgs, fixed = TRUE)))
ok("schema 2 in with no player table out: the input's schema_version (2) is kept",
   identical(as.integer(jsonlite::fromJSON(lp2, simplifyVector = FALSE)$schema_version), 2L))

# ---------------------------------------------------------------------------
# Fixture for the evening refresh against the 09:00 build: 80 days of GS v LAL
# and NY v BOS (160 games, so the windows are open), an All-Star game on day 10,
# a player back from a layoff (RET: days 57-60, then day 80) and a dormant
# player (last game day 59). The build runs on days 1-79; the refresh adds day 80.
set.seed(80)
RET <- "4100801"; DORM <- roster$id[15]
rows2 <- list()
for (k in 1:80) for (pair in list(c("GS", "LAL", "a"), c("NY", "BOS", "b"))) {
  for (s in 1:2) {
    tm <- pair[s]; opp <- pair[3 - s]
    who <- roster[roster$team == tm, , drop = FALSE]
    if (k > 59) who <- who[who$id != DORM, , drop = FALSE]
    if (tm == "GS" && k %in% c(57:60, 80))
      who <- rbind(who, data.frame(id = RET, team = "GS", pos = "PG", name = "Back Again", stringsAsFactors = FALSE))
    rows2[[length(rows2) + 1L]] <- box_rows(sprintf("4029%02d%s", k, pair[3]), D0 + k, tm, opp, who)
  }
}
asg2 <- function(gid, day) rbind(
  box_rows(gid, D0 + day, "EAST", "WEST", roster[roster$team %in% c("NY", "BOS"), ][1:5, ]),
  box_rows(gid, D0 + day, "WEST", "EAST", roster[roster$team %in% c("GS", "LAL"), ][1:5, ]))
pb2 <- rbind(do.call(rbind, rows2), asg2("allstar10", 10))
team_box_of <- function(p) stats::aggregate(cbind(field_goals_made, field_goals_attempted, free_throws_attempted, turnovers,
                                                  offensive_rebounds, defensive_rebounds) ~ game_id + team_id + team_abbreviation +
                                              opponent_team_abbreviation + game_date + season_type, data = p, FUN = sum)
prior_csv <- file.path(tmpd, "prior.csv")
writeLines(c("player_id,last_season", paste0(roster$id[1:12], ",2026")), prior_csv)
teams_fx <- file.path(tmpd, "teams.json")
writeLines(jsonlite::toJSON(data.frame(team = c("GSW", "LAL", "NYK", "BOS"), conference = c("West", "West", "East", "East"))),
           teams_fx)
build_on <- function(p, out) {
  pbp <- paste0(out, ".pb.rds"); tbp <- paste0(out, ".tb.rds")
  saveRDS(p, pbp); saveRDS(team_box_of(p), tbp)
  invisible(utils::capture.output(suppressMessages(ple$build_player_leaders(
    season = 2027L, player_box_path = pbp, team_box_path = tbp, rapm_path = file.path(tmpd, "no_rapm.rds"),
    output_json = out, fit_rapm = FALSE, prior_path = prior_csv, teams_path = teams_fx, reliability_path = REL_PATH,
    now = as.POSIXct("2026-12-22 09:00:00", tz = "UTC")))))
  jsonlite::fromJSON(out, simplifyVector = FALSE)
}
# A game's rows -> an ESPN game summary with the fields pl_game_rows_from_espn() reads.
ESPN_KEYS <- c("minutes", "points", "fieldGoalsMade-fieldGoalsAttempted", "threePointFieldGoalsMade-threePointFieldGoalsAttempted",
               "freeThrowsMade-freeThrowsAttempted", "rebounds", "assists", "turnovers", "steals", "blocks",
               "offensiveRebounds", "defensiveRebounds", "fouls", "plusMinus")
espn_summary <- function(rows) {
  sides <- split(rows, rows$team_abbreviation)[unique(rows$team_abbreviation)]
  ma <- function(a, b) sprintf("%d-%d", as.integer(a), as.integer(b))
  stat <- function(name, value) list(name = name, displayValue = value)
  team_side <- function(s) list(
    team = list(id = s$team_id[1], abbreviation = s$team_abbreviation[1]),
    statistics = list(
      stat("fieldGoalsMade-fieldGoalsAttempted", ma(sum(s$field_goals_made), sum(s$field_goals_attempted))),
      stat("freeThrowsMade-freeThrowsAttempted", ma(sum(s$free_throws_made), sum(s$free_throws_attempted))),
      stat("turnovers", as.character(sum(s$turnovers))),
      stat("offensiveRebounds", as.character(sum(s$offensive_rebounds))),
      stat("defensiveRebounds", as.character(sum(s$defensive_rebounds)))))
  athlete <- function(s, i) list(
    athlete = list(id = s$athlete_id[i], displayName = s$athlete_display_name[i],
                   position = list(abbreviation = s$athlete_position_abbreviation[i])),
    didNotPlay = FALSE,
    stats = as.list(c(as.character(s$minutes[i]), as.character(s$points[i]),
                      ma(s$field_goals_made[i], s$field_goals_attempted[i]),
                      ma(s$three_point_field_goals_made[i], s$three_point_field_goals_attempted[i]),
                      ma(s$free_throws_made[i], s$free_throws_attempted[i]),
                      as.character(s$rebounds[i]), as.character(s$assists[i]), as.character(s$turnovers[i]),
                      as.character(s$steals[i]), as.character(s$blocks[i]), as.character(s$offensive_rebounds[i]),
                      as.character(s$defensive_rebounds[i]), "0", "+0")))
  player_side <- function(s) list(team = list(id = s$team_id[1]), statistics = list(list(
    keys = as.list(ESPN_KEYS), athletes = lapply(seq_len(nrow(s)), function(i) athlete(s, i)))))
  list(boxscore = list(teams = unname(lapply(sides, team_side)), players = unname(lapply(sides, player_side))))
}
refresh_with <- function(path, p, ids) {
  m2 <- data.frame(game_id = ids, game_date = as.character(p$game_date[match(ids, p$game_id)]), is_completed = TRUE,
                   stringsAsFactors = FALSE)
  ple$pl_refresh_leaders(path, m2, fetch_summary = function(id) espn_summary(p[p$game_id == id, , drop = FALSE]),
                         now = as.POSIXct("2026-12-22 21:00:00", tz = "UTC"))
}
DAY80 <- c("402980a", "402980b")
pb79 <- pb2[!(pb2$game_id %in% DAY80), , drop = FALSE]
b79_path <- file.path(tmpd, "b79.json")
b79 <- build_on(pb79, b79_path)
b80 <- build_on(pb2, file.path(tmpd, "b80.json"))
rec79 <- ple$pl_read_recent(b79)

cat("11. test_refresh_rolls_window\n")
ok("the 09:00 build on days 1-79: windows open through day 79, 158 league games (All-Star not counted), 159 game ids",
   all(vapply(b79$windows, function(w) identical(w$status, "open") && identical(w$through_date, as.character(D0 + 79)) &&
                w$league_games == 158L, logical(1))) && length(b79$season_totals$game_ids) == 159L)
ok("a player whose last game is 20 days old is still in recent_games (ruling R8)",
   max(rec79$game_date[rec79$player_id == DORM]) == as.character(D0 + 59) && sum(rec79$player_id == DORM) == 18L)
lp80 <- file.path(tmpd, "r80.json"); invisible(file.copy(b79_path, lp80))
r80 <- refresh_with(lp80, pb2, DAY80)
a80 <- jsonlite::fromJSON(lp80, simplifyVector = FALSE)
rec80 <- ple$pl_read_recent(a80)
P2 <- roster$id[2]
ok("refresh: status updated, windows updated", identical(r80$status, "updated") && identical(r80$windows, "updated"))
ok("refresh: windows now through day 80, 160 league games",
   all(vapply(a80$windows, function(w) identical(w$through_date, as.character(D0 + 80)) && w$league_games == 160L, logical(1))))
f79 <- ple$lw_window_frame(rec79, 9L, D0 + 79); f80 <- ple$lw_window_frame(rec80, 9L, D0 + 80)
p2_games <- pb2[pb2$athlete_id == P2 & pb2$game_id != "allstar10", , drop = FALSE]
p2_games <- p2_games[order(p2_games$game_date), , drop = FALSE]
ok("a player's last-9 window ends on tonight's game and drops his oldest",
   f80$last_game[f80$player_id == P2] == as.character(D0 + 80) &&
     abs(f80$pts[f80$player_id == P2] - mean(utils::tail(p2_games$points, 9))) < 1e-9 &&
     abs(f79$pts[f79$player_id == P2] - mean(utils::tail(p2_games$points, 10)[1:9])) < 1e-9)
ok("recent_games still holds at most 18 per player, the newest 18",
   max(table(rec80$player_id)) <= 18L && min(rec80$game_date[rec80$player_id == P2]) == as.character(D0 + 63))
ok("refresh equals the 09:00 build on days 1-80: windows, recent_games, player table, game ids",
   identical(a80$windows, b80$windows) && identical(a80$recent_games, b80$recent_games) &&
     identical(a80$players, b80$players) && identical(a80$season_totals$game_ids, b80$season_totals$game_ids))

cat("12. test_refresh_returning_player\n")
d80 <- ple$hp_clean_box(pb2)
ok("before the refresh he has his 4 earlier games in recent_games (20 days before tonight)",
   sum(rec79$player_id == RET) == 4L && max(rec79$game_date[rec79$player_id == RET]) == as.character(D0 + 60))
f5 <- ple$lw_window_frame(rec80, 5L, D0 + 80)
hr5 <- ple$hp_window_rows(d80, 5L, D0 + 80)
ok("after the refresh he qualifies for the last 5 with his 4 earlier games and tonight's",
   RET %in% f5$player_id && RET %in% names(ple$hp_eligible(d80, 5L, D0 + 80)) &&
     abs(f5$pts[f5$player_id == RET] - hr5$now_pts[hr5$id == RET]) < 1e-9)
for (n in ple$HP_WINDOWS) {
  fr <- ple$lw_window_frame(rec80, n, D0 + 80); hr <- ple$hp_window_rows(d80, n, D0 + 80)
  ok(sprintf("last %d after the refresh: pool and pts averages equal hp_eligible()/hp_window_rows() on the full data", n),
     identical(sort(fr$player_id), sort(hr$id)) && all(abs(fr$pts[match(hr$id, fr$player_id)] - hr$now_pts) < 1e-9))
}

cat("13. test_refresh_all_star_ignored\n")
lpas <- file.path(tmpd, "ras.json"); invisible(file.copy(b79_path, lpas))
pas <- rbind(pb79, asg2("allstar80", 80))
ras <- refresh_with(lpas, pas, "allstar80")
aas <- jsonlite::fromJSON(lpas, simplifyVector = FALSE)
ok("an All-Star-only night: season totals take the game id, status updated",
   identical(ras$status, "updated") && "allstar80" %in% unlist(aas$season_totals$game_ids))
ok("an All-Star-only night adds nothing to recent_games and leaves the windows as they were",
   identical(aas$recent_games, b79$recent_games) && identical(aas$windows, b79$windows))
ok("All-Star players keep their NBA team and conference in the player table",
   identical(pfield(aas, roster$id[13], "conference"), "East") && identical(pfield(aas, roster$id[13], "team"), "NYK"))
lpas2 <- file.path(tmpd, "ras2.json"); invisible(file.copy(lpas, lpas2))
r81 <- refresh_with(lpas2, pb2, DAY80)
ok("the next NBA night after an All-Star night counts one league game each (160), as the build does",
   identical(r81$status, "updated") &&
     all(vapply(jsonlite::fromJSON(lpas2, simplifyVector = FALSE)$windows, function(w) w$league_games == 160L, logical(1))))

cat("14. test_build_after_all_star (ruling R9)\n")
# Day 80 holds only All-Star games (STARS / STRIPES / WORLD), the newest game of
# the players in them, plus OUTSIDER, whose only game is one of them.
TEAM_ID <- c(TEAM_ID, STARS = "41", STRIPES = "42", WORLD = "43")
OUTSIDER <- "4100900"
outsider <- data.frame(id = OUTSIDER, team = "WORLD", pos = "G", name = "Only Allstar", stringsAsFactors = FALSE)
asg_night <- rbind(
  box_rows("asgA", D0 + 80, "STARS", "WORLD", roster[roster$id %in% roster$id[c(1:3, 13:14)], ]),
  box_rows("asgA", D0 + 80, "WORLD", "STARS", rbind(roster[roster$id %in% roster$id[7:8], ], outsider)),
  box_rows("asgB", D0 + 80, "STRIPES", "WORLD", roster[roster$id %in% roster$id[19:21], ]),
  box_rows("asgB", D0 + 80, "WORLD", "STRIPES", roster[roster$id %in% roster$id[9:10], ]))
pbA <- rbind(pb79, asg_night)
NBA_SITE <- ple$pl_norm_abbr(ple$HP_NBA_TEAMS)
view_ids <- function(p) unique(c(
  unlist(lapply(p$cards, function(cd) lapply(cd$views, function(v) ids_rows(p, v$rows)))),
  unlist(lapply(p$windows, function(w) lapply(w$cards, function(cd) lapply(cd$views, function(v) ids_rows(p, v$rows)))))))
conf_view_ids <- function(p) unique(c(
  unlist(lapply(p$cards, function(cd) lapply(cd$views[grepl("^(East|West)\\.", names(cd$views))], function(v) ids_rows(p, v$rows)))),
  unlist(lapply(p$windows, function(w) lapply(w$cards, function(cd)
    lapply(cd$views[grepl("^(East|West)\\.", names(cd$views))], function(v) ids_rows(p, v$rows)))))))
teams_ok <- function(p) all(vapply(view_ids(p), function(id) { t <- pfield(p, id, "team"); is.null(t) || t %in% NBA_SITE }, logical(1)))
bA_path <- file.path(tmpd, "bA.json")
bA <- tryCatch(build_on(pbA, bA_path), error = function(e) conditionMessage(e))
ok("the build completes when an All-Star game is some players' newest game", is.list(bA))
if (is.list(bA)) {
  ok("All-Star players keep their NBA team and conference",
     identical(pfield(bA, roster$id[1], "team"), "GSW") && identical(pfield(bA, roster$id[1], "conference"), "West") &&
       identical(pfield(bA, roster$id[13], "team"), "NYK") && identical(pfield(bA, roster$id[13], "conference"), "East") &&
       identical(pfield(bA, roster$id[19], "conference"), "East"))
  ok("no view (season cards or windows) lists a player under a non-NBA team", teams_ok(bA))
  prior_df <- utils::read.csv(prior_csv, colClasses = c("character", "integer"))
  ok("only-non-NBA player (build): in the table with team and conference null, rookie as hp_rookie() says",
     is.null(pfield(bA, OUTSIDER, "team")) && is.null(pfield(bA, OUTSIDER, "conference")) &&
       identical(pfield(bA, OUTSIDER, "rookie"), as.logical(ple$hp_rookie(OUTSIDER, prior_df, 2027L))))
  ok("only-non-NBA player (build): never in an East or West list", !(OUTSIDER %in% conf_view_ids(bA)))
  ok("All-Star games are not league games in the windows (158)",
     all(vapply(bA$windows, function(w) w$league_games == 158L, logical(1))))
  # Refresh: the All-Star night added to the days 1-79 build (OUTSIDER new to the table).
  lpA <- file.path(tmpd, "rA.json"); invisible(file.copy(b79_path, lpA))
  rA <- tryCatch(refresh_with(lpA, pbA, c("asgA", "asgB")), error = function(e) conditionMessage(e))
  aA <- jsonlite::fromJSON(lpA, simplifyVector = FALSE)
  ok("refresh of an All-Star night with a player new to the table: no stop, windows updated",
     is.list(rA) && identical(rA$status, "updated") && identical(rA$windows, "updated"))
  ok("only-non-NBA player (refresh): in the table, team, conference and rookie null, in no East/West list",
     is.null(pfield(aA, OUTSIDER, "team")) && is.null(pfield(aA, OUTSIDER, "conference")) &&
       is.null(pfield(aA, OUTSIDER, "rookie")) && !(OUTSIDER %in% conf_view_ids(aA)))
  ok("refresh: All-Star players keep their NBA team and conference; no view lists a non-NBA team",
     identical(pfield(aA, roster$id[1], "team"), "GSW") && identical(pfield(aA, roster$id[13], "conference"), "East") &&
       teams_ok(aA))
  no_rookie <- function(p) { k <- match("rookie", unlist(p$players$fields)); lapply(p$players$rows, function(r) r[-k]) }
  ok("refresh of an All-Star night equals the build on the same games (player table but rookie, windows)",
     identical(no_rookie(aA), no_rookie(bA)) && identical(aA$windows, bA$windows))
  ok("OUTSIDER is listed somewhere (so the list checks above bite)", OUTSIDER %in% view_ids(bA) && OUTSIDER %in% view_ids(aA))
  # Refresh of an NBA night on a file whose table already holds OUTSIDER.
  lpB <- file.path(tmpd, "rB.json"); invisible(file.copy(bA_path, lpB))
  rB <- tryCatch(refresh_with(lpB, rbind(pbA, pb2[pb2$game_id %in% DAY80, ]), DAY80), error = function(e) conditionMessage(e))
  aB <- jsonlite::fromJSON(lpB, simplifyVector = FALSE)
  ok("the next NBA night: no stop, OUTSIDER still has team null, 160 league games",
     is.list(rB) && identical(rB$status, "updated") && is.null(pfield(aB, OUTSIDER, "team")) &&
       all(vapply(aB$windows, function(w) w$league_games == 160L, logical(1))) && teams_ok(aB))
}

cat("15. test_window_failure_isolated (ruling R12)\n")
# A reliability file missing one stat's scale breaks the windows only.
bad_rel <- rel; bad_rel$scales$blk <- NULL
bad_rel_path <- file.path(tmpd, "bad_reliability.json")
writeLines(jsonlite::toJSON(bad_rel, auto_unbox = TRUE, null = "null", digits = NA), bad_rel_path)
collect_msgs <- function(expr) {
  msgs <- character(0); val <- NULL
  out <- utils::capture.output(val <- withCallingHandlers(tryCatch(expr, error = function(e) e),
    message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") }))
  list(value = val, msgs = msgs, out = out)
}
# The run-log line publish check D lists (as isolated, never fatal).
skip_line_ok <- function(out, what = NULL) {
  hit <- grep("^>>> \\[LEADERS\\] game windows skipped: ", out, value = TRUE)
  length(hit) == 1L && (is.null(what) || grepl(what, hit, fixed = TRUE))
}
skip_ok <- function(p) is.null(p$windows) && is.null(p$recent_games) && length(p$players$rows) > 0L &&
  all(vapply(p$cards, function(cd) length(cd$views) == 24L, logical(1))) && identical(as.integer(p$schema_version), 2L)
warn_ok <- function(msgs) sum(grepl("^\\[WARN\\] leaders windows skipped: ", msgs)) == 1L
be_path <- file.path(tmpd, "build_err.json")
be <- collect_msgs(ple$build_player_leaders(
  season = 2027L, player_box_path = paste0(b79_path, ".pb.rds"), team_box_path = paste0(b79_path, ".tb.rds"),
  rapm_path = file.path(tmpd, "no_rapm.rds"), output_json = be_path, fit_rapm = FALSE, prior_path = prior_csv,
  teams_path = teams_fx, reliability_path = bad_rel_path, now = as.POSIXct("2026-12-22 09:00:00", tz = "UTC")))
ok("build: a window error does not stop the stage", !inherits(be$value, "error") && file.exists(be_path))
if (file.exists(be_path)) {
  bej <- jsonlite::fromJSON(be_path, simplifyVector = FALSE)
  ok("build: the file has season cards, players and views, and no windows or recent_games", skip_ok(bej))
  ok("build: season cards equal the normal build's", identical(bej$cards, b79$cards) && identical(bej$players, b79$players))
}
ok("build: one [WARN] leaders windows skipped line naming the error",
   warn_ok(be$msgs) && any(grepl("no scale for blk", be$msgs, fixed = TRUE)))
ok("build: one '>>> [LEADERS] game windows skipped: <msg>' run-log line, and no Last-n-games lines",
   skip_line_ok(be$out, "no scale for blk") && !any(grepl(">>> [LEADERS] Last", be$out, fixed = TRUE)))
bm_path <- file.path(tmpd, "build_missing_rel.json")
bm <- collect_msgs(invisible(utils::capture.output(ple$build_player_leaders(
  season = 2027L, player_box_path = paste0(b79_path, ".pb.rds"), team_box_path = paste0(b79_path, ".tb.rds"),
  rapm_path = file.path(tmpd, "no_rapm.rds"), output_json = bm_path, fit_rapm = FALSE, prior_path = prior_csv,
  teams_path = teams_fx, reliability_path = file.path(tmpd, "absent.json"),
  now = as.POSIXct("2026-12-22 09:00:00", tz = "UTC")))))
ok("build: a missing reliability file skips the windows only (WARN), the file is written",
   !inherits(bm$value, "error") && file.exists(bm_path) && warn_ok(bm$msgs) &&
     skip_ok(jsonlite::fromJSON(bm_path, simplifyVector = FALSE)))
bs <- collect_msgs(invisible(utils::capture.output(ple$build_player_leaders(
  season = 2027L, player_box_path = file.path(tmpd, "absent_pb.rds"), team_box_path = paste0(b79_path, ".tb.rds"),
  rapm_path = file.path(tmpd, "no_rapm.rds"), output_json = file.path(tmpd, "never.json"), fit_rapm = FALSE,
  prior_path = prior_csv, teams_path = teams_fx, reliability_path = REL_PATH))))
ok("build: a missing season input still stops the stage", inherits(bs$value, "error") &&
     grepl("missing current-season input", conditionMessage(bs$value), fixed = TRUE))
lpe <- file.path(tmpd, "refresh_err.json"); invisible(file.copy(b79_path, lpe))
old_rel_file <- ple$PL_RELIABILITY_FILE
assign("PL_RELIABILITY_FILE", bad_rel_path, envir = ple)
re <- collect_msgs(refresh_with(lpe, pb2, DAY80))
assign("PL_RELIABILITY_FILE", old_rel_file, envir = ple)
ok("refresh: a window error does not stop it; status updated, windows skipped_error",
   is.list(re$value) && !inherits(re$value, "error") && identical(re$value$status, "updated") &&
     identical(re$value$windows, "skipped_error"))
rej <- jsonlite::fromJSON(lpe, simplifyVector = FALSE)
ok("refresh: tonight's games are in the season totals; no windows or recent_games; players and views kept",
   all(DAY80 %in% unlist(rej$season_totals$game_ids)) && skip_ok(rej))
ok("refresh: season cards equal a normal refresh's", identical(rej$cards, a80$cards))
ok("refresh: one [WARN] leaders windows skipped line", warn_ok(re$msgs))
ok("refresh: one '>>> [LEADERS] game windows skipped: <msg>' line", skip_line_ok(re$out, "no scale for blk"))
# A later normal refresh on that file has no recent_games: skipped_old_schema until the 09:00 build.
lpe2 <- file.path(tmpd, "refresh_err_next.json"); invisible(file.copy(be_path, lpe2))
re2 <- collect_msgs(refresh_with(lpe2, pb2, DAY80))
ok("refresh on a file whose windows were skipped: updated, skipped_old_schema, schema 2 kept",
   identical(re2$value$status, "updated") && identical(re2$value$windows, "skipped_old_schema") &&
     identical(as.integer(jsonlite::fromJSON(lpe2, simplifyVector = FALSE)$schema_version), 2L))
ok("a refresh with no window error prints no skipped line",
   !any(grepl("game windows skipped", re2$out, fixed = TRUE)) && !any(grepl("windows skipped", re2$msgs, fixed = TRUE)))
CONTRACT_OUT <- Sys.getenv("LW_CONTRACT_OUT", "")
if (nzchar(CONTRACT_OUT)) {
  dir.create(CONTRACT_OUT, recursive = TRUE, showWarnings = FALSE)
  invisible(file.copy(c(be_path, lpe, lp1, lp2, wait_lp), file.path(CONTRACT_OUT,
    c("build_window_error.json", "refresh_window_error.json", "refresh_schema1.json", "refresh_no_table.json",
      "waiting.json")), overwrite = TRUE))
  cat(sprintf("  (copied the written files to %s for the web contract)\n", CONTRACT_OUT))
}

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
