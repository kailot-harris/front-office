# ==============================================================================
# tests/test_team_shot_defence.R - team defensive shot chart (front-office#337
# DS-1, team level). Synthetic data for the helpers; the committed
# web/public/data/team_shot_defence/ files for the published contract.
#
# Usage: Rscript tests/test_team_shot_defence.R
# ==============================================================================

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
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label)) else {
    failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label))
  }
}

source(file.path(REPO_ROOT, "R", "defensive_onoff.R"))
source(file.path(REPO_ROOT, "R", "team_shot_defence.R"))
set.seed(337)

# 1. Coordinates: ESPN raw (hoop at 25, 1.25) -> legacy (hoop at 0, 0) -> RS-1 zones
leg <- espn_raw_to_legacy(c(25, 25, 25, 2, 25), c(1.25, 4, 12, 3, 30))
ok("hoop maps to the legacy origin", leg$x[1] == 0 && leg$y[1] == 0)
z <- classify_shot_zone(leg$x, leg$y, c(2, 2, 2, 3, 3))
ok("zones: rim, rim, paint, corner 3, above the break", identical(z, c("rim", "rim", "paint", "corner_3", "above_break_3")))

# 2. Opponent shots: the defence is the other team; free throws and non-shots dropped
pbp <- data.frame(
  game_id = "g1", game_date = "2026-12-01", team_id = c("1", "2", "1", "1", "2"),
  home_team_id = "1", away_team_id = "2", shooting_play = c(TRUE, TRUE, TRUE, FALSE, TRUE),
  type_text = c("Jump Shot", "Layup", "Free Throw - 1 of 2", "Rebound", "Jump Shot"),
  scoring_play = c(TRUE, FALSE, TRUE, FALSE, TRUE), points_attempted = c(3, 2, 1, NA, 2),
  coordinate_x_raw = c(25, 25, 25, 25, 25), coordinate_y_raw = c(30, 2, 15, 0, 12),
  season_type = 2, stringsAsFactors = FALSE)
sh <- tsd_opponent_shots(pbp)
ok("three field-goal attempts kept", nrow(sh) == 3)
ok("home shot is against the away defence", sh$defense_team_id[1] == "2" && sh$defense_team_id[2] == "1")

# 3. Empirical Bayes = the shot-charts rule; interval contains the estimate
eb <- tsd_eb_rate(30, 100, 0.25)
ok("shrunk rate = (k + 15 x prior) / (n + 15)", isTRUE(all.equal(eb$shrunk, (30 + 15 * 0.25) / 115)))
ok("interval brackets the estimate", eb$lo < eb$shrunk && eb$shrunk < eb$hi)
ok("prior weight is the shot-charts constant 15", TSD_EB_PRIOR_WEIGHT == 15)

# 4. Tiers follow the minimums; NULL minimum = never reached
m <- list(early_read = 1100, ranked = 2500)
ok("tier ranked at the ranked minimum", tsd_tier(2500, m) == "ranked")
ok("tier early read between the minimums", tsd_tier(1100, m) == "early_read")
ok("tier hidden below the early-read minimum", tsd_tier(1099, m) == "hidden")
ok("no ranked minimum caps at early read", tsd_tier(1e6, list(early_read = 1500, ranked = NULL)) == "early_read")
ok("no minimums at all hides", tsd_tier(1e6, list(early_read = NULL, ranked = NULL)) == "hidden")
ok("lower tier of two", tsd_lower_tier("ranked", "early_read") == "early_read" && tsd_lower_tier("hidden", "ranked") == "hidden")

# 5. Percentile and correlation test
p <- tsd_percentile(c(1, 2, 3))
ok("percentile 0 / 50 / 100", identical(p, c(0, 50, 100)))
ct <- tsd_cor_test(1:10, -(1:10) + c(0.1, -0.1))
ok("Fisher interval brackets r", ct$r < 0 && ct$lo <= ct$r && ct$r <= ct$hi)
ok("correlation needs four points", is.null(tsd_cor_test(1:3, 1:3)$r))

# 6. Full build on a synthetic league with RS-1-shaped minimums
defensive <- list(recommended_minimums = unlist(lapply(TSD_ZONES, function(z) list(
  list(key = paste0("det_team_", z), unit = "opp_shots",
       early_read = list(recommended_minimum = 100), ranked = list(recommended_minimum = 300, status = "recommended")),
  list(key = paste0("con_team_", z), unit = "opp_shots",
       early_read = list(recommended_minimum = if (z == "rim") 100), ranked = list(recommended_minimum = NULL, status = "recommended")))),
  recursive = FALSE),
  stats = list(det_team_rim = list(split_half = list(list(n = 100, r = 0.4), list(n = 200, r = 0.6)))))
shots <- data.frame(game_id = rep(c("g1", "g2"), length.out = 1200),
  defense_team_id = rep(c("A", "B", "C"), times = c(400, 200, 600)),
  zone = sample(TSD_ZONES, 1200, replace = TRUE), made = runif(1200) < 0.45, stringsAsFactors = FALSE)
counts <- tsd_team_counts(shots)
built <- tsd_build(counts, tsd_league(shots), defensive, holds = list())
rimA <- built$per_zone$rim$share[[1]]
ok("A (400 shots) is ranked on rim share", rimA$tier == "ranked")
ok("B (200 shots) is an early read with no percentile", built$per_zone$rim$share[[2]]$tier == "early_read" &&
     is.null(built$per_zone$rim$share[[2]]$percentile))
ok("contest with no RS-1 minimum is hidden and unpublished", all(vapply(built$per_zone$paint$contest, function(x)
  x$tier == "hidden" && is.null(x$value) && is.null(x$interval_lo), logical(1))))
ok("agreement read at the largest grid point not above the sample", rimA$agreement$n == 200 && rimA$agreement$r == 0.6)
ok("shift interval brackets the shift", rimA$interval_lo <= rimA$value && rimA$value <= rimA$interval_hi)
held <- tsd_build(counts, tsd_league(shots), defensive)
gone <- c("value", "raw", "team_rate", "interval_lo", "interval_hi", "se", "percentile", "z_league", "agreement")
ok("the unheld rim accuracy has a value, so the hold below is what removes it",
   !is.null(built$per_zone$rim$contest[[1]]$value) && is.null(built$per_zone$rim$contest[[1]]$hold))
ok("rim and paint shares and rim accuracy are held by default: hidden, reason set, every value null but still a key",
   identical(lapply(TSD_HOLDS, function(h) sort(names(h))), list(share = c("paint", "rim"), contest = "rim")) &&
   all(vapply(c(held$per_zone$rim$share, held$per_zone$paint$share, held$per_zone$rim$contest), function(x)
     x$tier == "hidden" && identical(x$hold, "arena_recording") && all(gone %in% names(x)) &&
       all(vapply(x[gone], is.null, logical(1))), logical(1))))
ok("a hold touches nothing else", identical(held$per_zone$paint$contest, built$per_zone$paint$contest) &&
     identical(held$per_zone[c("mid_range", "corner_3", "above_break_3")], built$per_zone[c("mid_range", "corner_3", "above_break_3")]) &&
     identical(held$three, built$three))
ht <- tsd_hypothesis_test(held, counts$team_id)
ok("with the rim share held, the rim test has no result", ht$idea_rim_pushes_out$n == 0 && is.null(ht$idea_rim_pushes_out$r) &&
     length(ht$teams_in_test) == 0)
tc <- tsd_tier_counts(built)
ok("tier counts add up to the defences", sum(unlist(tc$rim$share)) == 3)
shares <- vapply(TSD_ZONES, function(z) tsd_league(shots)[[z]]$share, numeric(1))
ok("league shares sum to 1", isTRUE(all.equal(sum(shares), 1)))

# 7. Committed published files
dir <- file.path(REPO_ROOT, "web", "public", "data", "team_shot_defence")
if (dir.exists(dir)) {
  idx <- jsonlite::fromJSON(file.path(dir, "index.json"), simplifyVector = FALSE)
  files <- list.files(dir, pattern = "^[a-z]{3}\\.json$")
  ok("30 team files plus the index", length(files) == 30 && length(idx$teams) == 30)
  meth <- jsonlite::fromJSON(file.path(REPO_ROOT, "web", "public", "data", "leader_methodology.json"), simplifyVector = FALSE)$defensive
  mins <- tsd_minimums(meth)
  bad <- 0L
  for (f in files) {
    t <- jsonlite::fromJSON(file.path(dir, f), simplifyVector = FALSE)
    for (zz in t$zones) for (ms in c("share", "contest")) {
      x <- zz[[ms]]
      key <- paste0(if (ms == "share") "det_team_" else "con_team_", zz$zone)
      is_held <- zz$zone %in% names(TSD_HOLDS[[ms]])
      if (!identical(x$tier, if (is_held) "hidden" else tsd_tier(t$opponent_shots, mins[[key]]))) bad <- bad + 1L
      if (is_held != !is.null(x$hold)) bad <- bad + 1L
      if (identical(x$tier, "hidden") && !is.null(x$value)) bad <- bad + 1L
      if (!identical(x$tier, "ranked") && !is.null(x$percentile)) bad <- bad + 1L
    }
  }
  ok("every published tier matches RS-1's minimums; hidden values unpublished", bad == 0L)
  txt <- paste(readLines(file.path(dir, "index.json"), warn = FALSE), collapse = "")
  ok("no betting terms in the index", !grepl("\\b(bet|bets|betting|wager|stake|moneyline|parlay|spread|sportsbook|bookmaker|vig|gambling)\\b", txt, ignore.case = TRUE))
  ok("no causal wording in the index", !grepl("\\b(caused|causes|forced|forces)\\b", txt, ignore.case = TRUE))
}

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L) quit(status = 1L)
