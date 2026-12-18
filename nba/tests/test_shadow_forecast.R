# ==============================================================================
# tests/test_shadow_forecast.R  (NBA_analytics#515)
#
# The game-day shadow test: refuses an unset or in-checkout NBA_SHADOW_DIR,
# writes only there, records one day once, grades later, computes the paired
# comparison correctly, and the report fails on a missed day.
#
# Usage: Rscript tests/test_shadow_forecast.R
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
err_msg <- function(expr) tryCatch({ force(expr); "" }, error = function(e) conditionMessage(e))
utc <- function(x) as.POSIXct(x, tz = "UTC")

sh <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "shadow_daily_forecast.R"), envir = sh)
rp <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "shadow_daily_report.R"), envir = rp)
lib <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "shadow_forecast_lib.R"), envir = lib)

git_status <- function() system2("git", c("-C", shQuote(REPO_ROOT), "status", "--porcelain", "--ignored"), stdout = TRUE)
status_before <- git_status()

# ---- location guard -------------------------------------------------------------
cat("where the record may live\n")
ok("unset NBA_SHADOW_DIR is refused", grepl("not set", err_msg(lib$shadow_dir(""))))
inside <- file.path(REPO_ROOT, "tmp-shadow-should-not-exist")
ok("a folder inside this checkout is refused", grepl("inside a git work tree", err_msg(lib$shadow_dir(inside))))
ok("the refused folder was not created", !dir.exists(inside))
outside <- normalizePath(tempfile("shadow-"), winslash = "/", mustWork = FALSE)
ok("temp dir is accepted", identical(lib$shadow_dir(outside), outside))
ok("refused when git cannot run", grepl("could not confirm",
   err_msg(lib$shadow_dir(tempfile("shadow-nogit-"), git = "git-command-that-does-not-exist"))))
fake <- normalizePath(tempfile("shadow-fakerepo-"), winslash = "/", mustWork = FALSE)
dir.create(file.path(fake, ".git", "objects"), recursive = TRUE)
ok("refused under a folder holding a .git entry", lib$.shadow_in_git(file.path(fake, "sub")))
ok("refused inside a .git folder", lib$.shadow_in_git(file.path(fake, ".git", "objects")))
# A link into a (throwaway) repository: never into a real checkout.
target <- normalizePath(tempfile("shadow-linkrepo-"), winslash = "/", mustWork = FALSE)
dir.create(target); system2("git", c("init", "-q", shQuote(target)))
link <- normalizePath(tempfile("shadow-link-"), winslash = "/", mustWork = FALSE)
made <- if (.Platform$OS.type == "windows") {
  system2("cmd", c("/c", "mklink", "/J", shQuote(gsub("/", "\\\\", link)), shQuote(gsub("/", "\\\\", target))),
          stdout = FALSE, stderr = FALSE) == 0L
} else file.symlink(target, link)
ok("a link to a test repository was created", isTRUE(made))
if (isTRUE(made)) {
  ok("refused when reached through a junction or symlink", lib$.shadow_in_git(file.path(link, "rec")))
  if (.Platform$OS.type == "windows") system2("cmd", c("/c", "rmdir", shQuote(gsub("/", "\\\\", link)))) else unlink(link)
}

# ---- fixtures -------------------------------------------------------------------
teams <- c("Celtics", "Knicks", "Heat", "Lakers")
spine <- data.frame(
  game_id = c("1", "2", "3"),
  game_date = as.Date(c("2026-12-13", "2026-12-13", "2026-12-14")),
  start_date = c("2026-12-13T20:30Z", "2026-12-14T00:30Z", "2026-12-15T00:30Z"),
  home_short_display_name = c("Knicks", "Heat", "Celtics"),
  away_short_display_name = c("Celtics", "Lakers", "Heat"),
  home_abbreviation = c("NY", "MIA", "BOS"), away_abbreviation = c("BOS", "LAL", "MIA"),
  status_type_completed = c(FALSE, FALSE, FALSE), home_winner = NA,
  stringsAsFactors = FALSE)
ratings <- local({
  v <- c(Celtics = 4, Knicks = 2, Heat = -1, Lakers = 1)
  ab <- c(Celtics = "BOS", Knicks = "NYK", Heat = "MIA", Lakers = "LAL")
  by <- function(x) c(x, setNames(unname(x), ab))
  list(rating = by(v), sd = by(v * 0 + 1), bottom_up = by(v), rapm = by(v), shot_fatigue = by(v),
       embeddings = by(v), abbr = c(ab, setNames(ab, ab)), n = 4L)
})
log_df <- data.frame(game_id = c("1", "2"), game_date = as.Date("2026-12-13"),
                     home_team = c("Knicks", "Heat"), away_team = c("Celtics", "Lakers"),
                     prediction_timestamp = utc(c("2026-12-08 05:39:44", "2026-12-08 05:39:44")),
                     predicted_home_win_prob = c(0.40, 0.55),
                     log_source = c("LOGGED_PREGAME", "LOGGED_PREGAME"), stringsAsFactors = FALSE)
now <- utc("2026-12-13 15:00:00")   # 10:00 ET

# ---- a day's run ------------------------------------------------------------------
cat("daily run\n")
r1 <- sh$shadow_run(REPO_ROOT, now = now, dir = outside, spine = spine, ratings = ratings,
                    ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df)
rec_path <- file.path(outside, "records", "2026-12-13.json")
ok("record for 2026-12-13 written", file.exists(rec_path))
rec <- fromJSON(rec_path)
ok("two games today, both priced", rec$n_games == 2L && rec$n_priced == 2L)
ok("tomorrow's game is not in today's record", !"3" %in% rec$games$game_id)
g <- lib$read_shadow_games(outside)
ok("weekly forecast attached", identical(as.numeric(g$weekly_prob), c(0.40, 0.55)))
ok("diff = shadow - weekly", isTRUE(all.equal(as.numeric(g$diff),
                                              round(as.numeric(g$shadow_prob) - c(0.40, 0.55), 4))))
rec_bytes <- readBin(rec_path, "raw", file.info(rec_path)$size)
r2 <- sh$shadow_run(REPO_ROOT, now = now + 3600, dir = outside, spine = spine, ratings = ratings,
                    ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df)
ok("a second run the same day does not rewrite the record",
   !r2$new && identical(rec_bytes, readBin(rec_path, "raw", file.info(rec_path)$size)))

# late run: 15:20 ET is 10 min before game 1's 15:30 ET tip
late_dir <- normalizePath(tempfile("shadow-late-"), winslash = "/", mustWork = FALSE)
sh$shadow_run(REPO_ROOT, now = utc("2026-12-13 20:20:00"), dir = late_dir, spine = spine, ratings = ratings,
              ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df)
lg <- lib$read_shadow_games(late_dir)
ok("a game inside the cut-off is recorded as too_late, unpriced",
   lg$decision[lg$game_id == "1"] == "too_late" && is.na(lg$shadow_prob[lg$game_id == "1"]))
stale_dir <- normalizePath(tempfile("shadow-stale-"), winslash = "/", mustWork = FALSE)
stale_err <- err_msg(sh$shadow_run(REPO_ROOT, now = now, dir = stale_dir, spine = spine, ratings = ratings,
                                   ratings_mtime = utc("2026-12-12 14:30:00"), log_df = log_df))
ok("stale ratings: run fails and writes no record", grepl("stale", stale_err) &&
     !file.exists(file.path(stale_dir, "records", "2026-12-13.json")))
sh$shadow_run(REPO_ROOT, now = now + 3 * 3600, dir = stale_dir, spine = spine, ratings = ratings,
              ratings_mtime = utc("2026-12-13 16:00:00"), log_df = log_df)
ok("stale then fresh: the fresh run records the day with both games priced",
   fromJSON(file.path(stale_dir, "records", "2026-12-13.json"))$n_priced == 2L)
fresh_first <- normalizePath(tempfile("shadow-ff-"), winslash = "/", mustWork = FALSE)
sh$shadow_run(REPO_ROOT, now = now, dir = fresh_first, spine = spine, ratings = ratings,
              ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df)
ff_bytes <- readBin(file.path(fresh_first, "records", "2026-12-13.json"), "raw", 1e6)
err_msg(sh$shadow_run(REPO_ROOT, now = now + 3600, dir = fresh_first, spine = spine, ratings = ratings,
                      ratings_mtime = utc("2026-12-12 14:30:00"), log_df = log_df))
ok("fresh then stale: the recorded day is kept as it was",
   identical(ff_bytes, readBin(file.path(fresh_first, "records", "2026-12-13.json"), "raw", 1e6)))

# no-game day: 2026-12-24 has no games
xmas <- normalizePath(tempfile("shadow-xmas-"), winslash = "/", mustWork = FALSE)
for (d in c("2026-12-23", "2026-12-24", "2026-12-25")) {
  sh$shadow_run(REPO_ROOT, now = utc(paste(d, "15:00:00")), dir = xmas, spine = spine, ratings = ratings,
                ratings_mtime = utc(paste(d, "14:30:00")), log_df = log_df)
}
x <- fromJSON(file.path(xmas, "records", "2026-12-24.json"))
ok("a no-game day writes a valid zero-game record", x$n_games == 0L && x$n_priced == 0L)
ok("the report has no missed day across a no-game day",
   rp$shadow_report(REPO_ROOT, now = utc("2026-12-26 15:00:00"), dir = xmas, n_boot = 50L)$status == 0L)

# ---- grading and comparison ---------------------------------------------------------
cat("grading\n")
spine2 <- spine; spine2$status_type_completed[1:2] <- TRUE; spine2$home_winner[1:2] <- c(FALSE, TRUE)
sh$shadow_run(REPO_ROOT, now = utc("2026-12-14 15:00:00"), dir = outside, spine = spine2, ratings = ratings,
              ratings_mtime = utc("2026-12-14 14:30:00"), log_df = log_df)
g <- lib$read_shadow_games(outside)
ok("finished games graded", identical(g$home_won[g$game_id %in% c("1", "2")], c("FALSE", "TRUE")))
cmp <- lib$shadow_compare(g, n_boot = 200L)
y <- c(0, 1); ps <- as.numeric(g$shadow_prob[1:2]); pw <- c(0.40, 0.55)
ok("n = 2 finished paired games", cmp$n == 2L)
ok("Brier by hand (shadow)", isTRUE(all.equal(cmp$brier_shadow, mean((ps - y)^2))))
ok("Brier by hand (weekly)", isTRUE(all.equal(cmp$brier_weekly, mean((pw - y)^2))))
ok("weekly picked both winners", cmp$weekly_correct == 2L)
late_g <- g; late_g$shadow_logged_at <- "2026-12-14T01:25:00Z"   # 20:25 ET
lc <- lib$shadow_compare(late_g, n_boot = 50L)
ok("games priced outside the morning window are excluded and counted",
   lc$n == 0L && lc$n_outside_window == 3L && identical(lc$outside_days, c("2026-12-13", "2026-12-14")))
ok("weekly row logged at/after tip is not used",
   is.na(lib$weekly_forecast_for(transform(log_df, prediction_timestamp = utc("2026-12-13 21:00:00")),
                                 "1", "2026-12-13 Knicks Celtics", utc("2026-12-13 20:30:00"))$weekly_prob))

# ---- report and missed days ------------------------------------------------------------
cat("report\n")
rep_ok <- rp$shadow_report(REPO_ROOT, now = utc("2026-12-15 15:00:00"), dir = outside, n_boot = 200L)
ok("no missed day through yesterday", rep_ok$status == 0L)
rep_today <- rp$shadow_report(REPO_ROOT, now = utc("2026-12-15 15:00:00"), require_today = TRUE,
                              dir = outside, n_boot = 200L)
ok("--require-today fails before today's run", rep_today$status == 1L)
rep_gap <- rp$shadow_report(REPO_ROOT, now = utc("2026-12-18 15:00:00"), dir = outside, n_boot = 200L)
ok("a three-day gap fails and names the days", rep_gap$status == 1L &&
     identical(format(rep_gap$missed), c("2026-12-15", "2026-12-16", "2026-12-17")))

# ---- morning injury shadow arms (#515 x #547) ------------------------------------------
cat("injury shadow arms\n")

bu_env <- sh$.sh_load_bu(REPO_ROOT, file.path(REPO_ROOT, "cache"))

# Fixture rosters & player ratings for Celtics and Knicks (9 players each so rotation is full)
fix_rosters <- data.frame(
  team_name = c(rep("Knicks", 9), rep("Celtics", 9)),
  team_id = c(rep(18L, 9), rep(2L, 9)),
  player_id = c(101:109, 201:209),
  player_name = c(
    "Jalen Brunson", "Mikal Bridges", "OG Anunoby", "Karl-Anthony Towns", "Josh Hart",
    "Miles McBride", "Mitchell Robinson", "P.J. Tucker", "Nikola Joki\u0107",
    "Jayson Tatum", "Jaylen Brown", "Derrick White", "Jrue Holiday", "Kristaps Porzingis",
    "Al Horford", "Payton Pritchard", "Sam Hauser", "Luke Kornet"
  ),
  position = rep("F", 18),
  stringsAsFactors = FALSE
)
fix_pr <- data.frame(
  athlete_id = c(101:109, 201:209),
  player_name = fix_rosters$player_name,
  games_played = rep(50L, 18),
  total_min = rep(1500, 18),
  avg_min = c(36, 34, 34, 34, 32, 22, 20, 14, 14,
              36, 34, 32, 30, 30, 22, 22, 18, 16),
  bpm = c(6.0, 2.0, 2.5, 4.5, 1.5, 0.5, 0.5, 3.5, 4.0,
          7.0, 4.0, 3.5, 2.0, 3.5, 1.0, 1.5, 0.5, -0.5),
  stringsAsFactors = FALSE
)

# 1. ID-first matching + normalized name fallback in compute_team_live_rating()
knicks_base <- bu_env$compute_team_live_rating("Knicks", fix_rosters, fix_pr)
inj_id_mismatch_name <- data.frame(
  team_name = "Knicks", player_id = 101L, player_name = "J. Brunson",
  status = "Out", stringsAsFactors = FALSE
)
knicks_id_out <- bu_env$compute_team_live_rating("Knicks", fix_rosters, fix_pr, inj_id_mismatch_name)
brunson_min <- knicks_id_out$rotation$allocated_min[knicks_id_out$rotation$player_name == "Jalen Brunson"]
ok("compute_team_live_rating matches player_id first even when player_name differs",
   knicks_id_out$net_rating < knicks_base$net_rating &&
     (length(brunson_min) == 0L || identical(brunson_min, 0)))

inj_name_fallback <- data.frame(
  team_name = c("Knicks", "Knicks"),
  player_id = c(NA_integer_, 999999L),
  player_name = c("Nikola Jokic", "PJ Tucker"),
  status = c("Out", "Out"),
  stringsAsFactors = FALSE
)
knicks_nm_out <- bu_env$compute_team_live_rating("Knicks", fix_rosters, fix_pr, inj_name_fallback)
jokic_min <- knicks_nm_out$rotation$allocated_min[knicks_nm_out$rotation$player_name == "Nikola Joki\u0107"]
tucker_min <- knicks_nm_out$rotation$allocated_min[knicks_nm_out$rotation$player_name == "P.J. Tucker"]
ok("compute_team_live_rating falls back to normalized player_name when player_id is NA or unmatched",
   knicks_nm_out$net_rating < knicks_base$net_rating &&
     (length(jokic_min) == 0L || identical(jokic_min, 0)) &&
     (length(tucker_min) == 0L || identical(tucker_min, 0)))

inj_dup <- data.frame(
  team_name = c("Knicks", "Knicks"), player_id = c(101L, 101L),
  player_name = c("Jalen Brunson", "Jalen Brunson"),
  status = c("Questionable", "Out"), stringsAsFactors = FALSE
)
knicks_dup <- bu_env$compute_team_live_rating("Knicks", fix_rosters, fix_pr, inj_dup)
ok("duplicate injury rows deduplicate to most severe status without duplicating rotation rows",
   identical(knicks_dup$net_rating, knicks_id_out$net_rating) && nrow(knicks_dup$rotation) == 9L)

# 2. Stale injury cache fails open to NA while still recording shadow_prob
inj_stale_dir <- normalizePath(tempfile("shadow-inj-stale-"), winslash = "/", mustWork = FALSE)
inj_celts <- data.frame(
  team_name = "Celtics", player_id = 201L, player_name = "Jayson Tatum",
  status = "Out", stringsAsFactors = FALSE
)
r_stale_inj <- sh$shadow_run(
  REPO_ROOT, now = now, dir = inj_stale_dir, spine = spine, ratings = ratings,
  ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df,
  injury_df = inj_celts, injury_mtime = utc("2026-12-12 14:00:00"),
  active_rosters = fix_rosters, player_ratings = fix_pr
)
rec_stale_inj <- fromJSON(file.path(inj_stale_dir, "records", "2026-12-13.json"))
g_stale_inj <- lib$read_shadow_games(inj_stale_dir)
ok("stale injury cache fails open: injury_ok=FALSE, base shadow_prob written, injury arms NA",
   !isTRUE(rec_stale_inj$injury_ok) &&
     all(!is.na(g_stale_inj$shadow_prob)) &&
     all(is.na(g_stale_inj$shadow_inj_offset_prob)) &&
     all(is.na(g_stale_inj$shadow_inj_bu_prob)))

# 3. Fresh injury cache computes deterministic Option A & Option B side-by-side
inj_fresh_dir <- normalizePath(tempfile("shadow-inj-fresh-"), winslash = "/", mustWork = FALSE)
r_fresh_inj <- sh$shadow_run(
  REPO_ROOT, now = now, dir = inj_fresh_dir, spine = spine, ratings = ratings,
  ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df,
  injury_df = inj_celts, injury_mtime = utc("2026-12-13 14:00:00"),
  active_rosters = fix_rosters, player_ratings = fix_pr
)
rec_fresh_inj <- fromJSON(file.path(inj_fresh_dir, "records", "2026-12-13.json"))
g_fresh_inj <- lib$read_shadow_games(inj_fresh_dir)
g1 <- g_fresh_inj[g_fresh_inj$game_id == "1", ]  # Celtics @ Knicks (Tatum Out -> favors Knicks)
p_base1 <- as.numeric(g1$shadow_prob)
# Hand calculation Option A: Tatum bpm=7.0, avg_min=36 -> imp=(7+2)*(36/36)=9.0
# p_excess = 0.972 - 0.0987 = 0.8733 -> delta_rep_pts = +9.0 * 0.8733 = +7.8597
expected_opt_a <- round(plogis(qlogis(pmin(pmax(p_base1, 1e-5), 1 - 1e-5)) + 0.04320 * (9.0 * (0.972 - 0.0987))), 4)
# Hand calculation Option B: Celtics nrtg drops when Tatum Out -> bu_delta = 0 - (nrtg_inj - nrtg_base) > 0
c_base <- bu_env$compute_team_live_rating("Celtics", fix_rosters, fix_pr)$net_rating
c_inj  <- bu_env$compute_team_live_rating("Celtics", fix_rosters, fix_pr, inj_celts)$net_rating
bu_delta1 <- -(c_inj - c_base)
ok("fresh injury cache sets injury_ok=TRUE and records injury_written",
   isTRUE(rec_fresh_inj$injury_ok) && identical(rec_fresh_inj$injury_written, "2026-12-13T14:00:00Z"))
ok("Option A (shadow_inj_offset_prob) matches frozen #547 formula by hand",
   isTRUE(all.equal(as.numeric(g1$shadow_inj_offset_prob), expected_opt_a)) &&
     as.numeric(g1$shadow_inj_offset_prob) > p_base1)
ok("Option B (shadow_inj_bu_prob) moves home prob up when away star is Out",
   bu_delta1 > 0 && !is.na(as.numeric(g1$shadow_inj_bu_prob)) &&
     as.numeric(g1$shadow_inj_bu_prob) > p_base1)

# 4. Backward-compatible games.csv migration (legacy 12-col CSV -> 14-col CSV)
legacy_dir <- normalizePath(tempfile("shadow-legacy-"), winslash = "/", mustWork = FALSE)
dir.create(file.path(legacy_dir, "records"), recursive = TRUE)
legacy_cols <- setdiff(lib$SHADOW_GAME_COLS, c("shadow_inj_offset_prob", "shadow_inj_bu_prob"))
legacy_row <- data.frame(
  game_id = "999", game_day = "2026-12-10", game_start = "2026-12-11T00:00:00Z",
  home_team = "Knicks", away_team = "Celtics", decision = "log",
  shadow_logged_at = "2026-12-10T15:00:00Z", shadow_prob = "0.52",
  weekly_logged_at = "2026-12-08T05:39:44Z", weekly_prob = "0.50",
  diff = "0.02", home_won = "TRUE", stringsAsFactors = FALSE
)
utils::write.csv(legacy_row[, legacy_cols, drop = FALSE], file.path(legacy_dir, "games.csv"),
                 row.names = FALSE, na = "")
migrated <- lib$read_shadow_games(legacy_dir)
ok("legacy games.csv migrates cleanly with NA in new injury columns",
   nrow(migrated) == 1L && identical(names(migrated), lib$SHADOW_GAME_COLS) &&
     migrated$game_id[1] == "999" &&
     is.na(migrated$shadow_inj_offset_prob[1]) && is.na(migrated$shadow_inj_bu_prob[1]))

# 5. shadow_compare_injury() threshold gate (n < 20 vs n >= 20)
cmp_inj_small <- lib$shadow_compare_injury(g_fresh_inj, n_boot = 50L)
ok("shadow_compare_injury stays not-ready below n=20", !isTRUE(cmp_inj_small$ready) && cmp_inj_small$n == 0L)
syn_20 <- data.frame(
  game_id = as.character(1:20), game_day = rep("2026-12-13", 20),
  game_start = rep("2026-12-14T00:00:00Z", 20),
  home_team = rep("Knicks", 20), away_team = rep("Celtics", 20),
  decision = rep("log", 20), shadow_logged_at = rep("2026-12-13T15:00:00Z", 20),
  shadow_prob = rep("0.55", 20),
  shadow_inj_offset_prob = rep("0.62", 20),
  shadow_inj_bu_prob = rep("0.60", 20),
  weekly_logged_at = rep("2026-12-08T05:39:44Z", 20), weekly_prob = rep("0.50", 20),
  diff = rep("0.05", 20), home_won = rep(c("TRUE", "TRUE", "FALSE", "TRUE"), 5),
  stringsAsFactors = FALSE
)
cmp_inj_20 <- lib$shadow_compare_injury(syn_20, n_boot = 100L)
ok("shadow_compare_injury activates at n=20 and computes Brier diffs",
   isTRUE(cmp_inj_20$ready) && cmp_inj_20$n == 20L &&
     cmp_inj_20$brier_offset < cmp_inj_20$brier_base &&
     cmp_inj_20$brier_bu < cmp_inj_20$brier_base)

# ---- nothing written in the checkout ----------------------------------------------------
ok("the checkout is unchanged (git status, ignored files included)", identical(git_status(), status_before))

cat(sprintf("\n%d checks, %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
