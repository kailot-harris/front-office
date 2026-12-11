# ==============================================================================
# tests/test_player_leaders_standard_scores.R - ZS-1 fields on the leader cards
# (front-office#384; ported from NBA_analytics#456)
#
# Offline, fixtures only (no cache, no network). Checks the attach step in
# build_player_leaders.R:
#   1. every leader row carries key, percentile_league, z_league,
#      percentile_position, z_position; same values in `all` and G/F/C lists
#   2. the peer pool is every candidate at or above the ranked minimum, not only
#      the card's top 10 or the card's own minimum; below it -> null
#   3. a position group under 10 qualified -> null for that group only
#   4. unranked stats (hidden, early_read) and missing minimums -> null
#   5. lower-is-better: the percentile follows the raw value (not flipped)
#   6. 0-100 rates enter the logit as fractions
#   7. the payload has one standard_scores block, one entry per card, and no
#      internal ss_meta left on the cards; JSON writes nulls
#
# Usage: Rscript tests/test_player_leaders_standard_scores.R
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

Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = "1")
ple <- new.env(parent = globalenv())
suppressMessages(sys.source(file.path(REPO_ROOT, "build_player_leaders.R"), envir = ple))
Sys.unsetenv("WNBA_SKIP_STAGE_AUTORUN")

FIELDS <- c("percentile_league", "z_league", "percentile_position", "z_position")

# Fixture minimums in the shape pl_ss_minimums() returns.
mins_fixture <- function(key, ranked, early, r_at = 0.75) {
  list(minimums = data.frame(key = key, ranked_minimum = ranked, early_read_minimum = early,
                             stringsAsFactors = FALSE),
       curves = setNames(list(data.frame(n = c(early, ranked), r = c(0.55, r_at))), key))
}

# 40 players: 16 G, 16 F, 8 C (C group under 10). Games 1..40 (sample in games).
set.seed(384)
n <- 40L
cand <- data.frame(
  player_id = sprintf("p%02d", seq_len(n)), player = sprintf("Player %02d", seq_len(n)),
  team = rep(c("NY", "CON", "LV", "MIN"), length.out = n),
  position = c(rep("G", 16), rep("F", 16), rep("C", 8)),
  value = round(runif(n, 2, 30), 1), sample = rep(c(20, 20, 20, 1), length.out = n),
  minutes = 600, team_games_played = 20, stringsAsFactors = FALSE)

st_pts <- ple$PL_STATS$pts
ss_pts <- mins_fixture("pts", ranked = 2, early = 1)
card <- ple$pl_card(st_pts, cand, "2026-09-24", ss_minimums = ss_pts)

cat("1. fields on every row, same values in all and position lists\n")
rows <- unlist(card$leaders, recursive = FALSE)
ok("every row has key and the four fields",
   all(vapply(rows, function(r) all(c("key", FIELDS) %in% names(r)) && identical(r$key, "pts"), logical(1))))
by_id <- setNames(card$leaders$all, vapply(card$leaders$all, `[[`, "", "player_id"))
same <- TRUE
for (p in c("G", "F", "C")) for (r in card$leaders[[p]]) {
  a <- by_id[[r$player_id]]
  if (!is.null(a)) for (f in FIELDS) same <- same && identical(a[[f]], r[[f]])
}
ok("rows in all and in G/F/C carry the same four values", same)

cat("2. peer pool = every candidate at or above the ranked minimum\n")
ss <- ple$pl_standard_scores(st_pts, cand, ss_pts)
qual <- cand$sample >= 2
ok("league pool counts all qualified candidates (30), not the top 10",
   identical(ss$meta$peer_groups$league, 30L))
ok("candidates below the ranked minimum get null",
   all(is.na(ss$scores$percentile_league[!qual])) && all(is.na(ss$scores$z_league[!qual])))
ok("qualified candidates get a league percentile and z",
   all(!is.na(ss$scores$percentile_league[qual])) && all(!is.na(ss$scores$z_league[qual])))
ok("league percentile equals the helper's mid-rank over the qualified pool",
   isTRUE(all.equal(ss$scores$percentile_league[qual],
                    ple$percentile_midrank(cand$value[qual], cand$value[qual]))))
ok("block entry: ranked, sqrt, games, minimum 2, split-half r at the minimum",
   identical(ss$meta$status, "ranked") && identical(ss$meta$z_type, "sqrt") &&
   identical(ss$meta$sample_unit, "games") && identical(ss$meta$sample_minimum, 2) &&
   identical(ss$meta$split_half_agreement, 0.75))

cat("3. position group under 10 -> null for that group\n")
isC <- cand$position == "C"
ok("C has 6 qualified (< 10): position fields null, league fields set",
   identical(ss$meta$peer_groups$position$C, 0L) &&
   all(is.na(ss$scores$percentile_position[isC])) && all(!is.na(ss$scores$z_league[isC & qual])))
ok("G and F groups (12 qualified each) get position values",
   identical(ss$meta$peer_groups$position$G, 12L) &&
   all(!is.na(ss$scores$z_position[!isC & qual])))
c_rows <- card$leaders$C
ok("C leader rows publish null position fields",
   length(c_rows) > 0 && all(vapply(c_rows, function(r) is.na(r$percentile_position) && is.na(r$z_position), logical(1))))

cat("4. unranked stats and missing minimums -> null\n")
st_fg3 <- ple$PL_STATS$fg3_pct
cand_f <- transform(cand, value = runif(n, 0.2, 0.5), sample = 300)
hid <- ple$pl_standard_scores(st_fg3, cand_f, mins_fixture("fg3_pct", NA_real_, NA_real_))
ok("hidden: status hidden, every field null, sample_minimum null",
   identical(hid$meta$status, "hidden") && all(is.na(unlist(hid$scores))) && is.na(hid$meta$sample_minimum))
er <- ple$pl_standard_scores(ple$PL_STATS$orapm, transform(cand, sample = 3000),
                             mins_fixture("orapm", NA_real_, 2250))
ok("early_read: status early_read, minimum = early-read minimum, every field null",
   identical(er$meta$status, "early_read") && identical(er$meta$sample_minimum, 2250) &&
   all(is.na(unlist(er$scores))))
pend <- ple$pl_standard_scores(st_pts, cand, NULL)
ok("no study file: pending_335, every field null",
   identical(pend$meta$status, "pending_335") && all(is.na(unlist(pend$scores))))
card_h <- ple$pl_card(st_fg3, cand_f, "2026-09-24", ss_minimums = mins_fixture("fg3_pct", NA_real_, NA_real_))
ok("hidden card rows carry the four keys as null",
   all(vapply(card_h$leaders$all, function(r) all(is.na(unlist(r[FIELDS]))), logical(1))))

cat("5. lower is better: percentile follows the raw value\n")
st_tov <- ple$PL_STATS$tov
tv <- ple$pl_standard_scores(st_tov, cand, mins_fixture("tov", 2, 1))
hi <- which(qual)[which.max(cand$value[qual])]
lo <- which(qual)[which.min(cand$value[qual])]
ok("most turnovers -> highest percentile and positive z; fewest -> lowest",
   tv$scores$percentile_league[hi] > 90 && tv$scores$z_league[hi] > 0 &&
   tv$scores$percentile_league[lo] < 10 && tv$scores$z_league[lo] < 0)
ok("block says lower_is_better", isTRUE(tv$meta$lower_is_better))

cat("6. 0-100 rates enter the logit as fractions\n")
st_usg <- ple$PL_STATS$usg_pct
cand_u <- transform(cand, value = runif(n, 10, 35), sample = 500)
us <- ple$pl_standard_scores(st_usg, cand_u, mins_fixture("usg_pct", 50, 25))
x <- cand_u$value / 100
t <- log((x * 500 + 0.5) / ((1 - x) * 500 + 0.5))
ok("usage rate: logit z on value / 100 with n = minutes",
   identical(us$meta$z_type, "logit") &&
   isTRUE(all.equal(us$scores$z_league, round((t - mean(t)) / sd(t), 2))))

cat("7. payload block\n")
totals <- ple$pl_empty_totals()
tg <- data.frame(team_id = character(0), team = character(0), games = numeric(0), stringsAsFactors = FALSE)
impact <- ple$pl_rapm_cards(NULL, tg, totals)
payload <- ple$pl_build_payload(totals, tg, character(0), impact, list(player_box = "fixture"))
blk <- payload$standard_scores
ok("one standard_scores block with one entry per card",
   !is.null(blk) && setequal(names(blk$stats), vapply(payload$cards, `[[`, "", "key")) &&
   length(blk$stats) == 21L)
ok("block season, convention version and outlier threshold",
   identical(blk$season, as.character(ple$CURRENT_SEASON)) &&
   identical(blk$convention_version, 1L) && identical(blk$outlier_abs_z, 2))
ok("no card keeps the internal ss_meta",
   !any(vapply(payload$cards, function(cd) "ss_meta" %in% names(cd), logical(1))))
js <- ple$pl_json_text(list(leaders = card_h$leaders["all"]))
ok("JSON writes the null fields as null",
   grepl('"percentile_league":null', js, fixed = TRUE) && grepl('"z_position":null', js, fixed = TRUE))
prev <- list(orapm = modifyList(er$meta, list(peer_groups = list(league = 0L))))
blk2 <- ple$pl_standard_scores_block(list(list(key = "orapm")), "2026", prev)
ok("copied-through card takes its entry from the previous block", identical(blk2$stats$orapm$status, "early_read"))
old_row <- list(rank = 1L, player_id = "p01", player = "Player 01", team = "NY", value = 1.2)
filled <- ple$pl_ss_fill_rows(list(key = "orapm", leaders = list(all = list(old_row))))
ok("copied-through rows written before ZS-1 get key and null fields",
   identical(filled$leaders$all[[1]]$key, "orapm") &&
   all(FIELDS %in% names(filled$leaders$all[[1]])) && all(is.na(unlist(filled$leaders$all[[1]][FIELDS]))))

cat("8. real study file: minimums derived from the curves, not by hand
")
real <- ple$pl_ss_minimums(refresh = TRUE)
ok("study file found and parsed", !is.null(real))
mm <- function(k) real$minimums[real$minimums$key == k, , drop = FALSE]
ok("pts ranked at 2 games, ft_pct at 70 FTA, stl at 12 games (WNBA_analytics#347 table)",
   identical(mm("pts")$ranked_minimum, 2) && identical(mm("ft_pct")$ranked_minimum, 70) &&
   identical(mm("stl")$ranked_minimum, 12))
ok("fg_pct early read at 90 FGA; fg3_pct and the three RAPM curves never reach 0.5",
   is.na(mm("fg_pct")$ranked_minimum) && identical(mm("fg_pct")$early_read_minimum, 90) &&
   all(is.na(c(mm("fg3_pct")$early_read_minimum, mm("orapm")$early_read_minimum,
               mm("drapm")$early_read_minimum, mm("total_rapm")$early_read_minimum))))

cat("9. published file: block and rows agree
")
pub_path <- file.path(REPO_ROOT, "web", "public", "data", "player_leaders.json")
if (file.exists(pub_path)) {
  pub <- jsonlite::fromJSON(pub_path, simplifyVector = FALSE)
  pss <- pub$standard_scores
  ok("published file has a block with 21 stats for its own season",
     !is.null(pss) && length(pss$stats) == 21L && identical(pss$season, pub$season))
  st_ok <- TRUE
  for (cd in pub$cards) for (p in names(cd$leaders)) for (r in cd$leaders[[p]]) {
    st_ok <- st_ok && identical(r$key, cd$key) && all(FIELDS %in% names(r))
    if (!identical(pss$stats[[cd$key]]$status, "ranked")) {
      st_ok <- st_ok && all(vapply(FIELDS, function(f) is.null(r[[f]]), logical(1)))
    }
  }
  ok("every published row names its card and is null unless the stat is ranked", st_ok)
  outl <- 0L
  for (cd in pub$cards) for (r in cd$leaders$all) {
    z <- r$z_position
    if (!is.null(z) && abs(round(z, 2)) >= 2) outl <- outl + 1L
  }
  ok("at least one top-10 row is an outlier on its position z", outl > 0L)
}

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
