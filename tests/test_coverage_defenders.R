# ==============================================================================
# tests/test_coverage_defenders.R
# Offline tests for build_coverage_defenders.R and coverage/ (front-office#341).
#   1. Position groups: snap-count CB / S; a generic DB takes the players table position;
#      an unresolved DB is left out and counted.
#   2. Preparation: a game with snaps and no PFR row is 0 targets; an empty yards field with no
#      completion is 0 yards; a PFR row with no snap row is dropped and counted; estimated pass
#      snaps = defensive snaps x the game's opponent dropback share.
#   3. Norms are pooled per group (sum over sum); differences are player minus norm.
#   4. First-reach rule: the shortest run of whole games reaching n units; NA when never reached.
#   5. Split-half curve: perfectly consistent players give Spearman-Brown 1 and a minimum at
#      the first grid point; fewer than the per-point guard gives no point.
#   6. Tier rule: sample against the two minimums; NULL minimum never reached.
#   6b. The published-minimum check agrees by value on numbers read back from JSON (#442).
#   7. The published files (when present): one file per index row, every figure with a tier,
#      sample and norm, withheld values null, minimums "proposed" with curves, the charting
#      judgement limit, no betting terms.
# Runs via:  Rscript tests/test_coverage_defenders.R
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))
root_dir <- if (file.exists("config.R")) getwd() else if (file.exists("../config.R")) normalizePath("..", winslash = "/") else getwd()
setwd(root_dir)
source("config.R")
source("build_coverage_defenders.R")

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  pass <- isTRUE(cond)
  cat(sprintf("[%s] %s%s\n", if (pass) "PASS" else "FAIL", label, if (!is.null(detail)) paste0("  -- ", detail) else ""))
  if (!pass) failures <<- failures + 1L
}
near <- function(a, b, tol = 1e-9) isTRUE(all(abs(a - b) < tol))

# ---- Synthetic inputs ----------------------------------------------------------
snap_row <- function(pid, game, week, pos, team, snaps) {
  data.frame(season = 2026L, game_type = "REG", game_id = game, week = week, player = pid, pfr_player_id = pid,
             position = pos, team = team, defense_snaps = snaps, stringsAsFactors = FALSE)
}
pfr_row <- function(pid, game, week, tg, cmp, yds) {
  data.frame(season = 2026L, game_type = "REG", game_id = game, week = week, pfr_player_id = pid,
             def_targets = tg, def_completions_allowed = cmp, def_yards_allowed = yds, stringsAsFactors = FALSE)
}
pbp_rows <- function(game, defteam, dropbacks, runs) {
  data.frame(season = 2026L, season_type = "REG", game_id = game, defteam = defteam,
             play_type = c(rep("pass", dropbacks), rep("run", runs)),
             qb_dropback = c(rep(1, dropbacks), rep(0, runs)), stringsAsFactors = FALSE)
}
snaps <- rbind(
  snap_row("CB1", "G1", 1, "CB", "AAA", 60), snap_row("CB1", "G2", 2, "CB", "AAA", 50),
  snap_row("S1", "G1", 1, "S", "AAA", 40),
  snap_row("DB1", "G1", 1, "DB", "AAA", 20),   # players table: CB
  snap_row("DB2", "G1", 1, "DB", "AAA", 10),   # players table: DB (unresolved)
  snap_row("LB1", "G1", 1, "LB", "AAA", 60))
players <- data.frame(pfr_id = c("CB1", "S1", "DB1", "DB2", "LB1"), gsis_id = c("00-1", "00-2", "00-3", "00-4", "00-5"),
                      position = c("CB", "SAF", "CB", "DB", "LB"), stringsAsFactors = FALSE)
pfr <- rbind(pfr_row("CB1", "G1", 1, 6, 3, 40), pfr_row("S1", "G1", 1, 2, 0, NA),
             pfr_row("DB1", "G1", 1, 1, 1, 9), pfr_row("CB1", "G3", 3, 4, 2, 20))   # G3: no snap row
pbp <- rbind(pbp_rows("G1", "AAA", 30, 30), pbp_rows("G2", "AAA", 40, 10))

# ---- 1. Position groups ---------------------------------------------------------
grp <- cov_position_groups(snaps, players)
ok("CB and S from snap counts", identical(unname(grp[c("CB1", "S1")]), c("CB", "S")))
ok("generic DB takes the players table position", identical(unname(grp["DB1"]), "CB"))
ok("unresolved DB and non-coverage positions are NA", all(is.na(grp[c("DB2", "LB1")])))
ok("unresolved DB counted", identical(attr(grp, "unresolved_db"), "DB2"))

# ---- 2. Preparation -------------------------------------------------------------
g <- cov_prepare(pfr, snaps, players, pbp, 2026L)
ok("only coverage defenders kept", setequal(unique(g$pfr_player_id), c("CB1", "S1", "DB1")))
cb2 <- g[g$pfr_player_id == "CB1" & g$game_id == "G2", ]
ok("snaps with no PFR row = 0 targets", cb2$targets == 0 && cb2$completions == 0 && cb2$yards == 0)
s1 <- g[g$pfr_player_id == "S1", ]
ok("empty yards with no completion = 0 yards", identical(s1$yards, 0))
ok("pass share from opponent dropbacks", near(g$pass_share[g$game_id == "G1"][1], 0.5) && near(cb2$pass_share, 0.8))
ok("estimated pass snaps = defensive snaps x share", near(cb2$pass_snaps, 40) && near(s1$pass_snaps, 20))
d <- attr(g, "dropped")
ok("PFR row with no snap row dropped and counted", d$pfr_rows_without_snaps == 1 && d$pfr_targets_without_snaps == 4)
ok("gsis link from the players table", identical(sort(unique(g$gsis_id)), c("00-1", "00-2", "00-3")))
pfr_bad <- pfr; pfr_bad$def_yards_allowed[pfr_bad$pfr_player_id == "DB1"] <- NA
gb <- cov_prepare(pfr_bad, snaps, players, pbp, 2026L)
ok("completions with no yards stay missing (not imputed)", is.na(gb$yards[gb$pfr_player_id == "DB1"]) &&
     attr(gb, "dropped")$games_missing_yards == 1)
ok("a game with missing yards leaves yards per target only", {
  p <- cov_parts(gb[gb$pfr_player_id == "DB1", ], "yards_per_target"); length(p$num) == 0 })

# ---- 3. Norms and differences -----------------------------------------------------
nm <- cov_norms(g)
# CB group: CB1 (G1 6 tg / 30 ps, G2 0 / 40) + DB1 (G1 1 tg / 10 ps): 7 targets / 80 pass snaps.
ok("pooled CB deterrence norm", near(nm$CB$targets_per_100_pass_snaps, 100 * 7 / 80))
ok("pooled CB completion norm", near(nm$CB$completion_rate, 100 * 4 / 7))
ok("pooled CB yards per target norm", near(nm$CB$yards_per_target, 49 / 7))
r1 <- cov_player_raw(g[g$pfr_player_id == "CB1", ], nm$CB)
ok("player figure and difference", near(r1$targets_per_100_pass_snaps$value, 100 * 6 / 70) &&
     near(r1$targets_per_100_pass_snaps$difference, 100 * 6 / 70 - 100 * 7 / 80) && r1$completion_rate$sample == 6)

# ---- 4. First-reach rule ----------------------------------------------------------
cum <- list(cnum = cumsum(c(10, 20, 30)), cden = cumsum(c(5, 5, 10)), cu = cumsum(c(5, 5, 10)), norm = 1)
ok("first reach at the first game reaching n", near(cov_first_reach_value(cum, 6), 30 / 10 - 1))
ok("exact reach uses that game", near(cov_first_reach_value(cum, 5), 2 - 1))
ok("never reached is NA", is.na(cov_first_reach_value(cum, 21)))
ok("Inf = the whole half", near(cov_first_reach_value(cum, Inf), 60 / 20 - 1))

# ---- 5. Split-half curve on consistent players --------------------------------------
mk_player <- function(i, rate) {
  do.call(rbind, lapply(1:8, function(w) data.frame(pfr_player_id = sprintf("P%02d", i), game_id = sprintf("G%d", w), week = w,
                                                    group = "CB", targets = rate, completions = rate / 2, yards = 7 * rate,
                                                    pass_snaps = 40, stringsAsFactors = FALSE)))
}
cons <- do.call(rbind, lapply(1:40, function(i) mk_player(i, 1 + i %% 7)))
groups <- as.list(setNames(rep("CB", 40), sprintf("P%02d", 1:40)))
W1 <- matrix(1, 40, 20)
cv <- cov_reliability_curve(cov_halves(cons), groups, cov_norms(cons), "targets_per_100_pass_snaps", c(25, 50, 100), 30L, W1)
ok("consistent players: Spearman-Brown 1 at every reachable point", near(cv$curve[[1]]$r_sb, 1) && near(cv$curve[[2]]$r_sb, 1))
ok("minimum = 2n at the first grid point reaching the bar", identical(cv$early$min_sample, 50) && identical(cv$ranked$min_sample, 50))
ok("full-season agreement reported", near(cv$full_season$r_sb, 1))
cv_small <- cov_reliability_curve(cov_halves(cons[cons$pfr_player_id %in% sprintf("P%02d", 1:20), ]), groups,
                                  cov_norms(cons), "targets_per_100_pass_snaps", c(25, 50), 30L, matrix(1, 20, 5))
ok("fewer players than the guard: no curve point, no minimum", is.na(cv_small$curve[[1]]$r) && is.null(cv_small$early$min_sample))

# ---- 6. Tier rule ----------------------------------------------------------------
ok("tier: ranked at the 0.7 minimum", cov_tier(100, 40, 100) == "ranked")
ok("tier: early read between minimums", cov_tier(60, 40, 100) == "early_read")
ok("tier: hidden below the early minimum", cov_tier(39, 40, 100) == "hidden")
ok("tier: hidden when no curve reached the bar", cov_tier(1e6, NULL, NULL) == "hidden")
ok("tier bars are the owner's", DETERRENCE_RANK_AT == 0.7 && DETERRENCE_EARLY_AT == 0.5)

# ---- 6b. The published-minimum check itself (NFL_analytics#442) -------------------
# One entry of the index's minimums against its own curve: each minimum must be the sample of
# the first curve point whose Spearman-Brown reaches the bar, or null when none does. Compared
# by value: read back from JSON a whole number is an integer and the curve side is a double,
# so identical() called 300 and 300L different and failed the first time a minimum was reached.
same_minimum <- function(a, b) {
  if (is.null(a) || is.null(b)) return(is.null(a) && is.null(b))
  isTRUE(as.numeric(a) == as.numeric(b))
}
minimum_agrees_with_curve <- function(m) {
  rsb <- vapply(m$curve, function(p) if (is.null(p$r_sb)) NA_real_ else p$r_sb, numeric(1))
  smp <- vapply(m$curve, function(p) p$sample, numeric(1))
  first <- function(bar) { i <- which(!is.na(rsb) & rsb >= bar); if (length(i)) smp[i[1]] else NULL }
  same_minimum(first(DETERRENCE_EARLY_AT), m$min_early_read) && same_minimum(first(DETERRENCE_RANK_AT), m$min_ranked)
}
# Through JSON, as the published index is read: written and parsed the way the builder and
# section 7 do it.
via_json <- function(early, ranked, r_sb = list(0.117, 0.349, 0.501, 0.31, NULL)) {
  m <- list(min_early_read = early, min_ranked = ranked,
            curve = Map(function(s, r) list(sample = s, r_sb = r), c(50, 100, 300, 400, 500), r_sb))
  fromJSON(toJSON(m, auto_unbox = TRUE, null = "null", na = "null", digits = NA), simplifyVector = FALSE)
}
ok("check: a reached minimum read from JSON agrees with its curve", minimum_agrees_with_curve(via_json(300, NULL)))
ok("check: both minimums reached", minimum_agrees_with_curve(via_json(100, 300, list(0.2, 0.55, 0.72, 0.6, NULL))))
ok("check: no minimum and no crossing agree", minimum_agrees_with_curve(via_json(NULL, NULL, list(0.1, 0.2, 0.3, 0.4, NULL))))
ok("check: a minimum at the wrong grid point is caught", !minimum_agrees_with_curve(via_json(400, NULL)))
ok("check: a missing minimum under a crossing is caught", !minimum_agrees_with_curve(via_json(NULL, NULL)))
ok("check: a minimum with no crossing is caught", !minimum_agrees_with_curve(via_json(300, NULL, list(0.1, 0.2, 0.3, 0.4, NULL))))
ok("check: a ranked minimum with no 0.7 crossing is caught", !minimum_agrees_with_curve(via_json(300, 300)))

# ---- 7. Published files ----------------------------------------------------------
if (file.exists(WEB_JSON_COVERAGE_INDEX)) {
  ix <- fromJSON(WEB_JSON_COVERAGE_INDEX, simplifyVector = FALSE)
  ok("index: season is the current season", ix$season == CURRENT_SEASON)
  ok("index: has players", length(ix$players) > 0)
  ok("index: only corners and safeties", all(vapply(ix$players, function(p) p$position %in% c("CB", "S"), logical(1))))
  ok("index: minimums are proposed, one per figure, with curves",
     length(ix$minimums) == 3 && all(vapply(ix$minimums, function(m) m$status == "proposed" && length(m$curve) > 0, logical(1))))
  ok("index: curve points obey the player guard",
     all(unlist(lapply(ix$minimums, function(m) vapply(m$curve, function(p) is.null(p$r) || p$players >= COVERAGE_MIN_PLAYERS_PER_POINT, logical(1))))))
  ok("index: minimums agree with the curves", all(vapply(ix$minimums, minimum_agrees_with_curve, logical(1))))
  ok("index: norms for CB and S", setequal(vapply(ix$norms, `[[`, "", "group"), c("CB", "S")))
  ok("index: charting judgment stated", any(grepl("charting judgment", unlist(ix$limits))))
  files <- list.files(WEB_COVERAGE_DIR, pattern = "^[0-9]{2}-[0-9]+[.]json$")
  ids <- vapply(ix$players, `[[`, "", "player_id")
  ok("one file per index row", setequal(sub("[.]json$", "", files), ids), sprintf("%d files, %d rows", length(files), length(ids)))
  bad <- 0L
  for (id in ids) {
    f <- fromJSON(file.path(WEB_COVERAGE_DIR, paste0(id, ".json")), simplifyVector = FALSE)
    m <- ix$minimums
    for (s in COV_STATS) {
      x <- f$figures[[s]]
      mm <- m[[which(vapply(m, `[[`, "", "stat") == s)]]
      want <- cov_tier(x$sample, mm$min_early_read, mm$min_ranked)
      fine <- !is.null(x$tier) && !is.null(x$norm) && is.numeric(x$sample) &&
        (x$tier == want || (x$tier == "hidden" && is.null(x$value))) &&
        (x$tier != "hidden" || (is.null(x$value) && is.null(x$difference) && is.null(x$percentile))) &&
        (x$tier == "ranked" || (is.null(x$percentile) && is.null(x$z) && is.null(x$rank)))
      if (!fine) bad <- bad + 1L
    }
    if (is.null(f$norm$group) || f$norm$group != f$position) bad <- bad + 1L
  }
  ok("every player file: tiers follow the rule, withheld values null, norm of his position", bad == 0L, sprintf("%d problems", bad))
  txt <- tolower(paste(readLines(WEB_JSON_COVERAGE_INDEX, warn = FALSE), collapse = " "))
  banned <- c("\\bbet\\b", "\\bbets\\b", "betting", "wager", "moneyline", "parlay", "sportsbook", "bookmaker",
              "\\bvig\\b", "over/under", "\\bspread\\b", "gambling", "implied_probability", "market_odds")
  ok("index: no betting terms", !any(vapply(banned, function(b) grepl(b, txt), logical(1))))
} else {
  cat("[SKIP] published coverage files not present\n")
}

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0) quit(status = 1)
