# ==============================================================================
# tests/test_player_leaders_filters.R - conference and rookie lists on the
# league leaders cards (League Leaders game windows design, 2026-12-22)
#
# Offline (no cache, no network). Checks R/leaders_filters.R and its wiring in
# build_player_leaders.R:
#   1. 24 view keys, conference x player group x position
#   2. view all.all.<pos> lists exactly what cards[].leaders[[pos]] lists, and
#      cards[].leaders is the same with or without the player table
#   3. filtered lists rank from 1; unknown rookie status is never a rookie
#   4. conference follows the team of the newest game (traded player)
#   5. short lists keep their count; payload top-level blocks
#   6. a missing prior-ids or team-conference file stops the build
#   7. evening refresh keeps the views (player table rebuilt from the payload)
#   8. the real projections_season_teams.json covers every site team code
#
# Usage: Rscript tests/test_player_leaders_filters.R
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

# ---------------------------------------------------------------------------
# Synthetic season: BOS and NYK (East), LAL and GSW (West), 12 games each.
set.seed(20261222)
teams <- data.frame(team = c("BOS", "NYK", "LAL", "GSW"), team_id = c("10", "20", "30", "40"),
                    stringsAsFactors = FALSE)
CONF <- c(BOS = "East", NYK = "East", LAL = "West", GSW = "West")
roster <- data.frame(player_id = as.character(c(4100001:4100040)), stringsAsFactors = FALSE)
roster$player <- sprintf("Player %02d", seq_len(nrow(roster)))
roster$team <- rep(teams$team, each = 10L)
roster$position <- rep(c("PG", "SG", "G", "SF", "PF", "F", "C", "C", "G-F", "C"), 4L)
# Ids: first 25 have an earlier season (veterans), 26-39 are new ids (rookies),
# 40 is an old id with no earlier season on the list (rookie status not known).
roster$player_id[40] <- "1234"
prior <- data.frame(player_id = roster$player_id[1:25], last_season = 2026L, stringsAsFactors = FALSE)
UNKNOWN <- "1234"                       # on GSW (West): made the league's top scorer below
TRADED <- roster$player_id[21]          # LAL for games 1-6, BOS for games 7-12

rows <- list()
for (k in 1:12) {
  for (pair in list(c("BOS", "LAL", "a"), c("NYK", "GSW", "b"))) {
    gid <- sprintf("g%02d%s", k, pair[3])
    for (tm in pair[1:2]) {
      who <- roster[roster$team == tm, , drop = FALSE]
      if (tm == "LAL" && k >= 7) who <- who[who$player_id != TRADED, , drop = FALSE]
      if (tm == "BOS" && k >= 7) who <- rbind(who, roster[roster$player_id == TRADED, , drop = FALSE])
      n <- nrow(who)
      fga <- sample(5:20, n, TRUE); fgm <- pmin(fga, sample(2:10, n, TRUE))
      fg3a <- pmin(fga, sample(0:8, n, TRUE)); fg3m <- pmin(fg3a, fgm, sample(0:4, n, TRUE))
      fta <- sample(0:8, n, TRUE); ftm <- pmin(fta, sample(0:7, n, TRUE))
      oreb <- sample(0:4, n, TRUE); dreb <- sample(1:9, n, TRUE)
      rows[[length(rows) + 1L]] <- data.frame(
        game_id = gid, game_date = sprintf("2026-11-%02d", k), player_id = who$player_id, player = who$player,
        team_id = teams$team_id[match(tm, teams$team)], team = tm, position = who$position,
        min = round(runif(n, 18, 36), 1), fgm = fgm, fga = fga, fg3m = fg3m, fg3a = fg3a, ftm = ftm, fta = fta,
        oreb = oreb, dreb = dreb, reb = oreb + dreb, ast = sample(0:10, n, TRUE), stl = sample(0:3, n, TRUE),
        blk = sample(0:3, n, TRUE), tov = sample(0:5, n, TRUE),
        pts = 2 * fgm + fg3m + ftm + ifelse(who$player_id == UNKNOWN, 40, 0), stringsAsFactors = FALSE)
    }
  }
}
g <- do.call(rbind, rows)
team <- stats::aggregate(cbind(tm_fgm = fgm, tm_fga = fga, tm_fta = fta, tm_tov = tov, tm_oreb = oreb, tm_dreb = dreb) ~
                           game_id + team_id, data = g, FUN = sum)
g <- ple$pl_attach_team_context(g, team)
totals <- ple$pl_add_games(ple$pl_empty_totals(), g)
team_games <- ple$pl_team_games_from_rows(g[, c("game_id", "team_id", "team")])
ranked_rapm <- list(minimums = data.frame(key = c("orapm", "drapm", "total_rapm"), ranked_minimum = 1,
                                          early_read_minimum = 1, stringsAsFactors = FALSE), curves = list())
rapm <- data.frame(player_id = c("n1", "n2", "n3", "999"),
                   player_name = c("Player 01", "Player 12", "Player 33", "Nobody Here"),
                   team = c("BOS", "NYK", "LAL", "LAL"), off_possessions = 3000, def_possessions = 3000,
                   orapm = c(1, 2, 3, 4), drapm = c(0.5, 1, 2, 3), total_rapm = c(1.5, 3, 5, 7),
                   season = 2027L, season_label = "2026-27", stringsAsFactors = FALSE)
impact <- ple$pl_rapm_cards(rapm, team_games, totals, season = 2027L, ss_minimums = ranked_rapm)
players <- ple$pl_player_table(totals, CONF, prior, 2027L)
payload <- suppressMessages(ple$pl_build_payload(totals, team_games, unique(g$game_id), impact,
                                                 list(player_box = "fixture"), season = 2027L,
                                                 players = players, team_conferences = CONF))
js <- jsonlite::fromJSON(ple$pl_json_text(payload), simplifyVector = FALSE)
ptab <- js$players
pid <- function(row) ptab$rows[[row[[1]] + 1L]][[match("player_id", unlist(ptab$fields))]]
pfield <- function(row, f) ptab$rows[[row[[1]] + 1L]][[match(f, unlist(ptab$fields))]]
nz <- function(x) if (is.null(x)) NA else x
card_of <- function(key) Filter(function(cd) cd$key == key, js$cards)[[1]]

# ---------------------------------------------------------------------------
cat("1. test_view_keys\n")
keys <- unlist(lapply(ple$PL_CONFERENCES, function(cf) unlist(lapply(ple$PL_PLAYER_GROUPS, function(gr)
  vapply(ple$PL_POSITIONS, function(p) ple$pl_view_key(cf, gr, p), "")))))
ok("24 unique keys", length(keys) == 24L && !anyDuplicated(keys))
ok("pl_view_key(\"all\",\"all\",\"all\") == \"all.all.all\"", identical(ple$pl_view_key("all", "all", "all"), "all.all.all"))
ok("key order is conference, group, position", identical(ple$pl_view_key("East", "rookies", "G"), "East.rookies.G"))
ok("every card has the 24 views in that order",
   all(vapply(js$cards, function(cd) identical(names(cd$views), unname(keys)), logical(1))))

# ---------------------------------------------------------------------------
cat("2. test_all_view_matches_leaders\n")
same_list <- function(cd, p) {
  L <- cd$leaders[[p]]; V <- cd$views[[ple$pl_view_key("all", "all", p)]]$rows
  length(L) == length(V) &&
    identical(vapply(L, function(r) r$player_id, ""), vapply(V, pid, "")) &&
    identical(vapply(L, function(r) as.numeric(nz(r$rank)), 0), vapply(V, function(r) as.numeric(nz(r[[2]])), 0)) &&
    identical(vapply(L, function(r) as.numeric(nz(r$value)), 0), vapply(V, function(r) as.numeric(nz(r[[3]])), 0))
}
for (cd in js$cards) {
  ok(sprintf("%s: all.all.<pos> = leaders[[pos]] (players, ranks, values)", cd$key),
     all(vapply(ple$PL_POSITIONS, function(p) same_list(cd, p), logical(1))))
}
ok("some cards have rows (the check is not vacuous)",
   sum(vapply(js$cards, function(cd) length(cd$leaders$all) > 0L, logical(1))) >= 15L)
ok("RAPM card lists the unmatched fit player through the player table",
   "999" %in% vapply(card_of("total_rapm")$views$all.all.all$rows, pid, ""))
plain <- suppressMessages(ple$pl_build_payload(totals, team_games, unique(g$game_id), impact,
                                               list(player_box = "fixture"), season = 2027L))
ok("cards[].leaders identical with or without the player table",
   identical(lapply(plain$cards, `[[`, "leaders"), lapply(payload$cards, `[[`, "leaders")))
ok("view rows follow PL_VIEW_ROW_FIELDS (9 fields)",
   all(vapply(card_of("pts")$views$all.all.all$rows, length, 0L) == length(ple$PL_VIEW_ROW_FIELDS)) &&
     identical(ple$PL_VIEW_ROW_FIELDS, c("p", "rank", "value", "sample", "required", "percentile_position",
                                         "z_position", "percentile_league", "z_league")))
pts_all <- card_of("pts")$leaders$all[[1]]; pts_v <- card_of("pts")$views$all.all.all$rows[[1]]
ok("view row carries sample, required and the four standard scores as the leader row does",
   identical(nz(pts_v[[4]]), nz(pts_all$sample)) && identical(nz(pts_v[[5]]), nz(pts_all$required)) &&
     identical(nz(pts_v[[6]]), nz(pts_all$percentile_position)) && identical(nz(pts_v[[7]]), nz(pts_all$z_position)) &&
     identical(nz(pts_v[[8]]), nz(pts_all$percentile_league)) && identical(nz(pts_v[[9]]), nz(pts_all$z_league)))

# ---------------------------------------------------------------------------
cat("3. test_filtered_rank_restarts / test_unknown_rookie\n")
pts <- card_of("pts")
ok("league points leader is in the West", pfield(pts$views$all.all.all$rows[[1]], "conference") == "West")
east <- pts$views$East.all.all$rows
ok("East.all.all: first row rank 1, every row an East player",
   identical(as.integer(east[[1]][[2]]), 1L) && all(vapply(east, function(r) pfield(r, "conference") == "East", logical(1))))
ok("East.all.all ranks never fall within the list",
   !is.unsorted(vapply(east, function(r) as.integer(r[[2]]), 0L)))
ok("unknown rookie status: rookie null in the player table", is.null(pfield(pts$views$all.all.all$rows[[1]], "rookie")) &&
     identical(pid(pts$views$all.all.all$rows[[1]]), UNKNOWN))
ok("unknown rookie status: in all.all.all, in no *.rookies.* view of any card",
   !any(unlist(lapply(js$cards, function(cd) unlist(lapply(names(cd$views)[grepl("\\.rookies\\.", names(cd$views))],
     function(k) vapply(cd$views[[k]]$rows, pid, "") == UNKNOWN))))))
ok("rookies views list rookies only",
   all(unlist(lapply(js$cards, function(cd) unlist(lapply(names(cd$views)[grepl("\\.rookies\\.", names(cd$views))],
     function(k) vapply(cd$views[[k]]$rows, function(r) isTRUE(pfield(r, "rookie")), logical(1))))))))
ok("count is the filtered qualifier count",
   pts$views$all.all.all$count == pts$qualified_count$all &&
     pts$views$East.all.all$count == sum(players$conference[match(totals$player_id, players$player_id)] == "East" &
                                           totals$games >= 0.7 * 12))

# ---------------------------------------------------------------------------
cat("4. test_traded_player_conference\n")
ok("traded player (LAL then BOS): conference East, team BOS",
   players$conference[players$player_id == TRADED] == "East" && players$team[players$player_id == TRADED] == "BOS")
ok("player table: one row per player, ordered by player_id, fields as specified",
   nrow(players) == nrow(totals) && !anyDuplicated(players$player_id) &&
     identical(players$player_id, sort(players$player_id, method = "radix")) &&
     identical(names(players), c("player_id", "player", "team", "position", "position_group", "conference", "rookie")))
ok("rookie TRUE for new ids, FALSE for prior ids",
   isTRUE(players$rookie[players$player_id == "4100030"]) && identical(players$rookie[players$player_id == "4100001"], FALSE))
bad_conf <- tryCatch(ple$pl_player_table(totals, CONF[1:3], prior, 2027L), error = function(e) conditionMessage(e))
ok("a team with no conference stops with a message naming it", is.character(bad_conf) && grepl("GSW", bad_conf))

# ---------------------------------------------------------------------------
cat("5. test_short_list / payload blocks\n")
q <- data.frame(player_id = c("c1", "c2", "c3", "c4", "c5"), player = c("A", "B", "C", "D", "E"),
                team = "BOS", position = "C", position_group = "C", value = c(20, 18, 15, 12, 10),
                sample = 10, required = 8, stringsAsFactors = FALSE)
q <- ple$pl_rank_rows(q, FALSE)
pt <- data.frame(player_id = c("c1", "c2", "c3", "c4", "c5"), player = c("A", "B", "C", "D", "E"), team = "BOS",
                 position = "C", position_group = "C", conference = "East", rookie = c(TRUE, FALSE, TRUE, NA, TRUE),
                 stringsAsFactors = FALSE)
v <- ple$pl_card_views(q, pt, FALSE, list(gated = FALSE, status = NULL))
ok("3 qualifying rookie centers: all.rookies.C count 3 and 3 rows",
   v$all.rookies.C$count == 3L && length(v$all.rookies.C$rows) == 3L)
ok("short list ranks 1-3", identical(vapply(v$all.rookies.C$rows, function(r) as.integer(r[[2]]), 0L), 1:3))
ok("no West players: West views empty with count 0", v$West.all.all$count == 0L && length(v$West.all.all$rows) == 0L)
vh <- ple$pl_card_views(q, pt, FALSE, list(gated = TRUE, status = "hidden"))
ve <- ple$pl_card_views(q, pt, FALSE, list(gated = TRUE, status = "early_read"))
ok("gate: hidden lists no rows (count kept); early read lists unranked rows",
   vh$all.all.all$count == 5L && length(vh$all.all.all$rows) == 0L &&
     length(ve$all.all.all$rows) == 5L && all(vapply(ve$all.all.all$rows, function(r) is.na(r[[2]]), logical(1))))
ok("payload: schema_version 2 and default_window season",
   identical(js$schema_version, 2L) && identical(js$default_window, "season"))
ok("payload: players {fields, rows}", identical(unlist(ptab$fields), names(players)) && length(ptab$rows) >= nrow(players))
ok("payload: team_conferences", identical(js$team_conferences$GSW, "West") && identical(js$team_conferences$BOS, "East"))
lab <- function(x) vapply(x, function(f) f$label, "")
ok("payload: filters position, conference and players with their labels",
   identical(lab(js$filters$position), c("All", "Guards", "Forwards", "Centers")) &&
     identical(lab(js$filters$conference), c("All", "East", "West")) &&
     identical(lab(js$filters$players), c("All players", "Rookies")) &&
     identical(vapply(js$filters$players, function(f) f$key, ""), c("all", "rookies")))
ok("no internal fields left on cards",
   !any(vapply(payload$cards, function(cd) any(c("ss_meta", "view_source") %in% names(cd)), logical(1))))

# ---------------------------------------------------------------------------
cat("6. test_missing_input_stops\n")
tmpd <- tempfile("plf_"); dir.create(tmpd)
pb_rds <- file.path(tmpd, "pb.rds"); tb_rds <- file.path(tmpd, "tb.rds")
saveRDS(data.frame(x = 1), pb_rds); saveRDS(data.frame(x = 1), tb_rds)
# Team-conference fixture in projections_season_teams.json's shape (team,
# conference): all 30 NBA teams, written to tempdir() so the test never reads the
# published data folder (which the morning run rewrites).
TEAM_CONF_EAST <- c("ATL", "BOS", "BKN", "CHA", "CHI", "CLE", "DET", "IND", "MIA", "MIL", "NYK", "ORL", "PHI", "TOR", "WAS")
TEAM_CONF_WEST <- c("DAL", "DEN", "GSW", "HOU", "LAC", "LAL", "MEM", "MIN", "NOP", "OKC", "PHX", "POR", "SAC", "SAS", "UTA")
teams_json <- file.path(tempdir(), "plf_team_conferences.json")
writeLines(jsonlite::toJSON(data.frame(team = c(TEAM_CONF_EAST, TEAM_CONF_WEST),
                                       conference = rep(c("East", "West"), each = 15L), stringsAsFactors = FALSE)),
           teams_json)
e1 <- tryCatch(ple$build_player_leaders(player_box_path = pb_rds, team_box_path = tb_rds, prior_path = "nope.csv",
                                        teams_path = teams_json, output_json = file.path(tmpd, "out.json"),
                                        fit_rapm = FALSE), error = function(e) conditionMessage(e))
ok("missing prior ids file stops, naming nba_prior_player_ids.csv",
   is.character(e1) && grepl("nba_prior_player_ids.csv", e1, fixed = TRUE) && !file.exists(file.path(tmpd, "out.json")))
e2 <- tryCatch(ple$build_player_leaders(player_box_path = pb_rds, team_box_path = tb_rds,
                                        prior_path = file.path(REPO_ROOT, "data", "nba_prior_player_ids.csv"),
                                        teams_path = "nope.json", output_json = file.path(tmpd, "out.json"),
                                        fit_rapm = FALSE), error = function(e) conditionMessage(e))
ok("missing team conference file stops, naming projections_season_teams.json",
   is.character(e2) && grepl("projections_season_teams.json", e2, fixed = TRUE))

# ---------------------------------------------------------------------------
cat("7. evening refresh keeps the views\n")
real_conf <- ple$pl_team_conferences(teams_json)
payload2 <- suppressMessages(ple$pl_build_payload(totals, team_games, unique(g$game_id), impact,
                                                  list(player_box = "fixture"), season = 2027L,
                                                  players = ple$pl_player_table(totals, real_conf, prior, 2027L),
                                                  team_conferences = real_conf))
lp <- file.path(tmpd, "player_leaders.json")
ple$pl_write_payload(payload2, lp)
before <- jsonlite::fromJSON(lp, simplifyVector = FALSE)
fx <- jsonlite::fromJSON(file.path(REPO_ROOT, "tests", "fixtures", "espn_summary_401910036.json"), simplifyVector = FALSE)
m <- data.frame(game_id = "401910036", game_date = "2026-11-23", is_completed = TRUE, stringsAsFactors = FALSE)
r <- ple$pl_refresh_leaders(lp, m, fetch_summary = function(id) fx)
after <- jsonlite::fromJSON(lp, simplifyVector = FALSE)
ids_of <- function(pl, views_rows) { f <- match("player_id", unlist(pl$fields)); vapply(views_rows, function(r) pl$rows[[r[[1]] + 1L]][[f]], "") }
rook_of <- function(pl, id) { f <- match("player_id", unlist(pl$fields)); k <- match("rookie", unlist(pl$fields))
  hit <- Filter(function(r) identical(r[[f]], id), pl$rows); if (length(hit)) nz(hit[[1]][[k]]) else "absent" }
card_in <- function(p, key) Filter(function(cd) cd$key == key, p$cards)[[1]]
ok("refresh updated the file", identical(r$status, "updated"))
ok("refresh: every card keeps 24 views", all(vapply(after$cards, function(cd) length(cd$views) == 24L, logical(1))))
ok("refresh: rookie flags kept from the payload (rookie, veteran, unknown)",
   isTRUE(rook_of(after$players, "4100030")) && identical(rook_of(after$players, "4100001"), FALSE) &&
     is.na(rook_of(after$players, UNKNOWN)))
new_id <- setdiff(unique(unlist(after$season_totals$players$player_id)), unique(unlist(before$season_totals$players$player_id)))
ok("refresh: a player new to the table gets rookie null",
   length(new_id) > 0L && all(vapply(new_id, function(i) is.na(rook_of(after$players, i)), logical(1))))
ok("refresh: impact views name the same players after the table grows",
   identical(ids_of(before$players, card_in(before, "total_rapm")$views$all.all.all$rows),
             ids_of(after$players, card_in(after, "total_rapm")$views$all.all.all$rows)))
ok("refresh: all.all.all still matches leaders on the points card",
   identical(vapply(card_in(after, "pts")$leaders$all, function(x) x$player_id, ""),
             ids_of(after$players, card_in(after, "pts")$views$all.all.all$rows)))
old <- before; old$schema_version <- 1L; old$players <- NULL; old$team_conferences <- NULL; old$filters <- NULL
old$cards <- lapply(old$cards, function(cd) { cd$views <- NULL; cd })
lp1 <- file.path(tmpd, "schema1.json")
writeLines(ple$pl_json_text(old), lp1, useBytes = TRUE)
r1 <- ple$pl_refresh_leaders(lp1, m, fetch_summary = function(id) fx)
after1 <- jsonlite::fromJSON(lp1, simplifyVector = FALSE)
ok("schema 1 payload: refresh still updates and writes no views",
   identical(r1$status, "updated") && !any(vapply(after1$cards, function(cd) !is.null(cd$views), logical(1))))

# ---------------------------------------------------------------------------
cat("8. team conference fixture (pl_team_conferences on all 30 teams)\n")
ok("all 30 site codes have a conference (East or West, 15 each)",
   length(real_conf) == 30L && all(ple$pl_norm_abbr(ple$HP_NBA_TEAMS) %in% names(real_conf)) &&
     sum(real_conf == "East") == 15L && sum(real_conf == "West") == 15L)

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
