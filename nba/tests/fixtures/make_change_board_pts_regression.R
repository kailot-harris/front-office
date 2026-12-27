# ==============================================================================
# tests/fixtures/make_change_board_pts_regression.R - how
# tests/fixtures/change_board_pts_regression.rds was made (run once; not a test).
#
# It runs the per-minute Change board code of origin/main (before the
# numerator/denominator test) on the two synthetic seasons of
# tests/test_change_board.R (minutes vary 24 / 31.5 / 36.2 so unweighted rates would differ), for pts over 9 and 18 games, and saves the inputs
# with the outputs. tests/test_change_board_stats.R checks that the current
# cb_test_view() gives the same p, listed and change (== old change36).
#
# Usage (from the worktree root; OLD_DIR gets main's files via git show, no
# checkout switch):
#   OLD=$(mktemp -d); mkdir -p "$OLD/R"
#   git show origin/main:R/hot_players.R  > "$OLD/R/hot_players.R"
#   git show origin/main:R/change_board.R > "$OLD/R/change_board.R"
#   Rscript tests/fixtures/make_change_board_pts_regression.R "$OLD" <main sha>
# ==============================================================================
a <- commandArgs(TRUE); old_dir <- a[1]; main_sha <- a[2]
f <- sub("^--file=", "", commandArgs(FALSE)[grepl("^--file=", commandArgs(FALSE))])
setwd(file.path(dirname(normalizePath(f)), "..", ".."))
old <- new.env(parent = globalenv())
sys.source(file.path(old_dir, "R", "hot_players.R"), envir = old)
sys.source(file.path(old_dir, "R", "change_board.R"), envir = old)

# The two synthetic seasons, built exactly as tests/test_change_board.R builds them.
D0 <- as.Date("2026-10-20")
pg <- function(id, stat, min = c(24, 31.5, 36.2), team = "LAL", start = 0) {
  n <- length(stat)
  data.frame(season = 2027L, game_id = sprintf("%s-%03d", id, start + seq_len(n)), date = D0 + start + seq_len(n), id = id,
             name = paste("Player", id), team = team, position = "G", min = rep_len(min, n), pts = stat, reb = 0, ast = 0,
             fg3m = 0, stl = 0, blk = 0, pra = stat, stringsAsFactors = FALSE)
}
flat <- do.call(rbind, lapply(1:40, function(i) pg(sprintf("f%02d", i), rep(c(8, 10, 12), length.out = 31 + i %% 3)[(i %% 3 + 1):(31 + i %% 3)])))
box <- rbind(flat, pg("jump", c(rep(5, 22), rep(15, 9))))          # section [4]
rg <- function(i, pts, n = length(pts), start = 0) {
  tm <- old$HP_NBA_TEAMS[i]; id <- as.character(5000000 + i)
  data.frame(game_id = sprintf("%s-%03d", id, start + seq_len(n)), season = 2027L, season_type = 2L, game_date = as.character(D0 + start + seq_len(n)),
             athlete_id = id, athlete_display_name = paste("Player", id), team_abbreviation = tm, opponent_team_abbreviation = old$HP_NBA_TEAMS[i %% 30 + 1],
             athlete_position_abbreviation = c("G", "F", "C")[i %% 3 + 1], minutes = rep_len(c(24, 31.5, 36.2), n), did_not_play = FALSE, points = pts, rebounds = 5,
             assists = 3, steals = 1, blocks = 0, three_point_field_goals_made = 2, field_goals_made = 4, field_goals_attempted = 9,
             free_throws_made = 2, free_throws_attempted = 3, offensive_rebounds = 1, defensive_rebounds = 4, turnovers = 2, stringsAsFactors = FALSE)
}
steady <- function(i) rep(c(8, 10, 12), length.out = 31 + i %% 3)[(i %% 3 + 1):(31 + i %% 3)]
raw <- do.call(rbind, c(list(rg(1, c(rep(5, 22), rep(15, 9))), rg(2, c(rep(15, 13), rep(5, 18))), rg(3, c(rep(5, 22), rep(25, 9)))),
                        lapply(4:30, function(i) rg(i, steady(i)))))
season <- old$hp_clean_box(raw)                                     # section [7], as main cleaned it

cases <- list()
for (s in list(list(name = "box", d = box, through = D0 + 40, seed = 11L),
               list(name = "season", d = season, through = D0 + 31, seed = as.integer(format(D0 + 31, "%Y%m%d"))))) {
  for (n in c(9L, 18L)) {
    v <- old$cb_test_view(s$d, "pts", n, s$through, s$seed)
    cases[[sprintf("%s_%d", s$name, n)]] <- list(data = s$name, n = n, through = s$through, seed = s$seed,
                                                 id = v$id, p = v$p, listed = v$listed, change36 = v$change36)
  }
}
fx <- list(made_from = main_sha, made_on = format(Sys.Date()), inputs = list(box = box, season = season), cases = cases)
saveRDS(fx, "tests/fixtures/change_board_pts_regression.rds")
for (k in names(cases)) cat(sprintf("%s: %d tested, %d listed\n", k, length(cases[[k]]$id), sum(cases[[k]]$listed)))
