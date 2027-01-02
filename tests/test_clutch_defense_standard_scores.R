# ==============================================================================
# tests/test_clutch_defense_standard_scores.R - ZS-1 fields on the Clutch and
# Defense files (front-office#383, fourth slice)
#
# Offline, fixtures only (no cache, no network, no published file). Checks
# R/clutch_defense_standard_scores.R and tools/attach_clutch_defense_standard_scores.R:
#   1. every profile gains the four fields per listed stat; the block lists
#      every stat (14 Clutch, 5 Defense)
#   2. a stat with no curve is pending_335 with null fields
#   3. a ranked curve: minimum = first grid n with r >= 0.7, split-half r at
#      that n, percentile and z match the ZS-1 helpers over the qualified pool
#      (league and G/F/C), players below the minimum or without a sample null
#   4. a curve between 0.5 and 0.7: early_read, sample_minimum = 0.5 crossing,
#      fields null; a curve below 0.5: hidden
#   5. a curve that needs a sample no file holds: pending_335
#   6. a position group under 10 -> null for that group only
#   7. existing keys keep their values and order; fields sit after their value
#      key (before it when it is the last key); the block sits before profiles
#   8. the step is idempotent
#   9. the tool rewrites published files with additions only (including -0
#      and null) and writes the builders' JSON form
#
# Usage: Rscript tests/test_clutch_defense_standard_scores.R
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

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

source(file.path(REPO_ROOT, "R", "standard_scores.R"))
source(file.path(REPO_ROOT, "R", "clutch_defense_standard_scores.R"))

# ---- Fixtures ----------------------------------------------------------------

grid_min <- c(25, 50, 75, 100, 125, 150)
curve <- function(r) lapply(seq_along(grid_min), function(i) list(n = grid_min[i], r = r[i]))
methodology <- list(
  settings = list(grid_games = 1:40, grid_attempts = c(10, 20), grid_minutes = grid_min,
                  rapm_thresholds_per_side_per_half = c(100, 200, 300)),
  stats = list(),
  rapm = list(available = TRUE,
              thresholds = list(list(measure = "drapm", lo = 100, r = 0.2),
                                list(measure = "drapm", lo = 200, r = 0.3),
                                list(measure = "drapm", lo = 300, r = 0.4)),
              crossings = list()),
  minimums = list(),
  defensive = list(
    settings = list(grid_minutes = grid_min, grid_shots = c(10, 20)),
    stats = list(
      rim_dfg_delta = list(label = "rim", unit = "minutes", unit_label = "minutes",
                           level = "player", split_half = curve(c(0.4, 0.55, 0.72, 0.8, 0.85, 0.9))),
      rim_deterrence_index = list(label = "det", unit = "minutes", unit_label = "minutes",
                                  level = "player", split_half = curve(c(0.3, 0.45, 0.52, 0.6, 0.65, 0.66))))))
rel <- cd_ss_reliability(methodology)

set.seed(383)
n <- 40L
pos <- c(rep("G", 18), rep("F", 15), rep("C", 7))   # C under the group minimum
ids <- as.character(5000 + seq_len(n))
def_profiles <- lapply(seq_len(n), function(i) list(
  playerId = ids[i], playerName = paste("P", i), team = "AAA", position = pos[i],
  projMpg = 20, defensiveRole = "x",
  versatilityScore = round(runif(1, 50, 95), 1),
  rimDfgDelta = if (i == 3) -0 else round(rnorm(1, -1, 2), 1),
  rimDeterrenceIndex = round(runif(1, 0.5, 6), 1),
  poaNavigation = round(runif(1, 50, 80), 1),
  dRapm = round(rnorm(1), 2),
  matchupDist = if (i == 5) NA else list(pgPct = 20, sgPct = 20, sfPct = 20, pfPct = 20, cPct = 20)))
def_payload <- list(season = "2026-27", throughDate = "2026-12-07",
                    generatedAt = "2026-12-08T00:00:00Z", rapmSeason = "2025-26",
                    profiles = def_profiles)
minutes <- setNames(c(rep(300, n - 4), 60, 74, 75, NA), ids)  # 37, 38 below; 40 missing
samples <- list(leaders_minutes = minutes)

dout <- attach_clutch_defense_standard_scores(def_payload, CD_SS_DEFENSE_STATS, rel, samples)
blk <- dout$standard_scores

# 1. fields and block
ok("1. defense block lists the 5 stats",
   identical(sort(names(blk$stats)), sort(names(CD_SS_DEFENSE_STATS))))
ok("1. every defense profile has all 20 fields",
   all(vapply(dout$profiles, function(p) all(cd_ss_new_keys(CD_SS_DEFENSE_STATS) %in% names(p)), logical(1))))
ok("1. clutch spec covers 14 stats", length(CD_SS_CLUTCH_STATS) == 14L)

# 2. no curve -> pending_335
ok("2. poaNavigation and versatilityScore pending_335",
   blk$stats$poaNavigation$status == "pending_335" && blk$stats$versatilityScore$status == "pending_335")
ok("2. pending fields are null",
   all(is.na(unlist(lapply(dout$profiles, function(p) p[cd_ss_field_names("poaNavigation")])))))

# 3. ranked
rs <- blk$stats$rimDfgDelta
ok("3. rimDfgDelta ranked, minimum 75 minutes, r 0.72",
   rs$status == "ranked" && rs$sample_minimum == 75 && isTRUE(all.equal(rs$split_half_agreement, 0.72)) &&
   rs$sample_unit == "minutes" && isTRUE(rs$lower_is_better))
x <- vapply(def_profiles, function(p) as.numeric(p$rimDfgDelta), numeric(1))
qual <- !is.na(minutes) & minutes >= 75
exp <- standard_scores(x, position = pos, sample = unname(minutes), sample_minimum = 75,
                       declared = "plain", skew_transform = "normal_score")
got <- function(f) vapply(dout$profiles, function(p) as.numeric(p[[f]]), numeric(1))
ok("3. league percentile and z match the helpers",
   identical(got("rimDfgDeltaPercentileLeague"), exp$scores$percentile_league) &&
   identical(got("rimDfgDeltaZLeague"), exp$scores$z_league))
ok("3. league pool = qualified players", rs$peer_groups$league == sum(qual))
ok("3. players under the minimum or without a sample are null",
   all(is.na(got("rimDfgDeltaPercentileLeague")[!qual])) && all(!is.na(got("rimDfgDeltaPercentileLeague")[qual])))
ok("3. G position percentile matches", identical(got("rimDfgDeltaPercentilePosition")[pos == "G"],
                                                 exp$scores$percentile_position[pos == "G"]))

# 4. early_read and hidden
es <- blk$stats$rimDeterrenceIndex
ok("4. rimDeterrenceIndex early_read at 75 (first r >= 0.5)",
   es$status == "early_read" && es$sample_minimum == 75 && isTRUE(all.equal(es$split_half_agreement, 0.52)))
ok("4. early_read fields null",
   all(is.na(unlist(lapply(dout$profiles, function(p) p[cd_ss_field_names("rimDeterrenceIndex")])))))
ok("4. dRapm hidden (curve < 0.5), fields null",
   blk$stats$dRapm$status == "hidden" && is.na(blk$stats$dRapm$sample_minimum) &&
   all(is.na(unlist(lapply(dout$profiles, function(p) p[cd_ss_field_names("dRapm")])))))

# 5. no published sample
nos <- attach_clutch_defense_standard_scores(def_payload, CD_SS_DEFENSE_STATS, rel, list())
ok("5. rim stats pending_335 without a published sample; dRapm still hidden",
   nos$standard_scores$stats$rimDfgDelta$status == "pending_335" &&
   nos$standard_scores$stats$rimDeterrenceIndex$status == "pending_335" &&
   nos$standard_scores$stats$dRapm$status == "hidden")
ok("5. no study at all -> every stat with a curve pending_335",
   all(vapply(attach_clutch_defense_standard_scores(def_payload, CD_SS_DEFENSE_STATS, NULL, samples)$standard_scores$stats,
              function(s) s$status == "pending_335", logical(1))))
ok("5. leader minutes ignored for another season",
   is.null(cd_ss_leaders_minutes(list(season = "2025-26",
                                      season_totals = list(players = list(player_id = list("1"), min = list(5)))),
                                 "2026-27")))

# 6. small group
ok("6. C group (7) null, G and F published",
   rs$peer_groups$position$C == 0L &&
   all(is.na(got("rimDfgDeltaPercentilePosition")[pos == "C"])) &&
   any(!is.na(got("rimDfgDeltaZPosition")[pos == "F"])))

# 7. order and values
p1 <- dout$profiles[[1]]
old_names <- names(def_profiles[[1]])
ok("7. existing keys keep their order", identical(names(p1)[names(p1) %in% old_names], old_names))
ok("7. existing values unchanged",
   all(vapply(seq_len(n), function(i) identical(dout$profiles[[i]][old_names], def_profiles[[i]]), logical(1))))
ok("7. fields right after their value key",
   identical(names(p1)[match("rimDfgDelta", names(p1)) + 1:4], cd_ss_field_names("rimDfgDelta")))
ok("7. block right before profiles",
   identical(names(dout), c("season", "throughDate", "generatedAt", "rapmSeason", "standard_scores", "profiles")))
ok("7. position mapping G/F/C (PG->G, SF->F, C->C, other->NA)",
   identical(cd_ss_position_group(c("PG", "SF", "C", "G", "X")), c("G", "F", "C", "G", NA)))

# One Clutch profile with the builder's keys, in the builder's order.
clutch_profile <- function(id, pos = "G", ts = 55, dwpa = 1) list(
  playerId = id, playerName = "P", team = "AAA", position = pos, clutchFga = 3L,
  clutchGames = 2L, qualified = FALSE, qualifiedDef = FALSE, clutchRank = NA,
  clutchArchetype = NA, clutchMpg = NA, clutchUsgPct = NA, clutchTsPct = ts,
  baseTsPct = 55, tsDelta = NA, usciScore = NA, unassistedFgmPct = NA, clutchPpp = NA,
  tovFragility = NA, cDwpa = dwpa,
  cDwpaEvent = list(est = dwpa, se = 1, ciLow = -1, ciHigh = 1),
  cDwpaOnCourt = list(est = NA, se = NA, ciLow = NA, ciHigh = NA),
  cDwpaHybrid = list(est = dwpa, se = 1, ciLow = -1, ciHigh = 1),
  shotBreakdown = list(totalClutchFga = 2L, rim = list(fga = 2L, fgm = 1L, pct = 50),
                       mid = list(fga = 0L, fgm = 0L, pct = 0), three = list(fga = 0L, fgm = 0L, pct = 0)))
cl <- list(season = "2026-27", profiles = list(clutch_profile("1")))
cout <- attach_clutch_defense_standard_scores(cl, CD_SS_CLUTCH_STATS, rel, samples)
cn <- names(cout$profiles[[1]])
ok("7. nested last key: shotBreakdown fields before shotBreakdown",
   tail(cn, 1) == "shotBreakdown" && match("shotBreakdownRimPctZPosition", cn) < match("shotBreakdown", cn))
ok("1/2. clutch: 14 stats, all pending_335",
   length(cout$standard_scores$stats) == 14L &&
   all(vapply(cout$standard_scores$stats, function(s) s$status == "pending_335", logical(1))))

# 10. clutch study curves (front-office#383): synthetic results file
ck <- function(r, unit = "fga") list(label = "x", level = "player", unit = unit, unit_label = unit,
                                     grid_setting = "grid_test", crossings = list(),
                                     split_half = lapply(seq_along(r), function(i) list(n = 5 * i, r = r[i])))
low <- c(0.1, 0.2, 0.3); mid <- c(0.3, 0.55, 0.6); high <- c(0.4, 0.6, 0.75)
study <- function(...) {
  st <- list(clutchTsPct = ck(low), clutchUsgPct = ck(high, "games"), usciScore = ck(mid),
             unassistedFgmPct = ck(high, "fgm"), shotBreakdownRimPct = ck(high),
             cDwpaHybrid = ck(low, "games"), cDwpaEvent = ck(mid, "games"),
             cDwpaOnCourt = ck(high, "games"),
             poaNavigation = ck(low, "events"), versatilityScore = ck(high, "events"))
  list(settings = list(grid_test = c(5, 10, 15)), stats = modifyList(st, list(...)))
}
relc <- cd_ss_reliability(methodology, clutch_results = study())
many <- list(season = "2026-27", profiles = lapply(seq_len(24), function(i) {
  p <- clutch_profile(as.character(i), ts = 40 + i)
  p$clutchGames <- if (i <= 2) 14L else 15L + i
  p$clutchUsgPct <- 10 + i; p$usciScore <- 50 + i; p$unassistedFgmPct <- 30 + i
  p$shotBreakdown$rim <- list(fga = 20L, fgm = 4L + i %% 3L, pct = 40 + i)
  p$shotBreakdown$mid <- list(fga = 9L, fgm = 5L, pct = 55.6)
  p$shotBreakdown$three <- list(fga = 9L, fgm = 5L, pct = 55.6)
  p
}))
ms <- attach_clutch_defense_standard_scores(many, CD_SS_CLUTCH_STATS, relc, list())
sts <- ms$standard_scores$stats
ok("10. curve under 0.5 -> hidden, unit from the curve",
   sts$clutchTsPct$status == "hidden" && sts$clutchTsPct$sample_unit == "clutch_fga")
ok("10. curve reaching 0.5 only -> early_read at its crossing, fields null",
   sts$usciScore$status == "early_read" && sts$usciScore$sample_minimum == 10 &&
   all(is.na(unlist(lapply(ms$profiles, function(p) p[cd_ss_field_names("usciScore")])))))
ok("10. curve reaching 0.7 -> ranked at its crossing, sample read from the profile",
   sts$clutchUsgPct$status == "ranked" && sts$clutchUsgPct$sample_minimum == 15 &&
   sts$clutchUsgPct$peer_groups$league == 22L &&
   all(is.na(vapply(ms$profiles[1:2], function(p) as.numeric(p$clutchUsgPctPercentileLeague), 1))))
ok("10. clutch makes are the sum of the three zones",
   sts$unassistedFgmPct$status == "ranked" && sts$unassistedFgmPct$peer_groups$league == 16L)
ok("10. zone accuracy uses the zone's own attempts",
   sts$shotBreakdownRimPct$status == "ranked" && sts$shotBreakdownRimPct$peer_groups$league == 24L)
ok("10. a stat missing from the study stays pending_335", sts$clutchPpp$status == "pending_335")
ok("10. c-dWPA follows its own curves, and cDwpa follows the hybrid's",
   sts$cDwpaHybrid$status == "hidden" && sts$cDwpa$status == "hidden" &&
   sts$cDwpaEvent$status == "early_read" && sts$cDwpaOnCourt$status == "ranked")
ok("10. hidden c-dWPA has no score and no minimum",
   all(is.na(unlist(lapply(ms$profiles, function(p) p[unlist(lapply(c("cDwpa", "cDwpaHybrid"), cd_ss_field_names))])))) &&
   all(vapply(sts[c("cDwpa", "cDwpaHybrid")], function(s) is.null(s$sample_minimum) || is.na(s$sample_minimum), NA)))
dq <- attach_clutch_defense_standard_scores(def_payload, CD_SS_DEFENSE_STATS, relc, samples)$standard_scores$stats
ok("10. defense: poaNavigation hidden; versatilityScore waits while matchupEvents is not published",
   dq$poaNavigation$status == "hidden" && dq$versatilityScore$status == "pending_335")
with_ev <- def_payload
with_ev$profiles <- lapply(seq_len(n), function(i) c(def_profiles[[i]], list(matchupEvents = if (i <= 4) 14L else 15L)))
ok("10. defense: versatilityScore ranked once matchupEvents is there",
   { v <- attach_clutch_defense_standard_scores(with_ev, CD_SS_DEFENSE_STATS, relc, samples)$standard_scores$stats$versatilityScore
     v$status == "ranked" && v$peer_groups$league == n - 4L })

# 11. owner decisions on top of the committed clutch study (front-office#383)
research <- file.path(REPO_ROOT, "docs", "research")
cl_study <- fromJSON(file.path(research, "clutch_reliability_study_results.json"), simplifyVector = FALSE)
decided <- fromJSON(file.path(research, CD_SS_CLUTCH_DECISIONS_FILE), simplifyVector = FALSE)
mrow <- function(r, k) r$minimums[r$minimums$source == "clutch_study" & r$minimums$key == k, ]
own <- cd_ss_reliability(methodology, clutch_results = cl_study)
shown <- cd_ss_reliability(methodology, clutch_results = cl_study, owner_decisions = decided)
dk <- vapply(decided$decisions, `[[`, "", "key")
ok("11. the study alone ranks clutch usage from 6 games and navigation from 60 events",
   mrow(own, "clutchUsgPct")$ranked_minimum == 6 && mrow(own, "poaNavigation")$ranked_minimum == 60)
ok("11. with the owner's decisions: 7 games and 100 events, dated 2027-01-01",
   setequal(dk, c("clutchUsgPct", "poaNavigation")) &&
   all(vapply(decided$decisions, function(d) d$date == "2027-01-01", NA)) &&
   mrow(shown, "clutchUsgPct")$ranked_minimum == 7 && mrow(shown, "poaNavigation")$ranked_minimum == 100)
ok("11. every other figure keeps the study's minimums",
   identical(own$minimums[!own$minimums$key %in% dk, ], shown$minimums[!shown$minimums$key %in% dk, ]))
ss <- attach_clutch_defense_standard_scores(many, CD_SS_CLUTCH_STATS, shown, list())$standard_scores$stats$clutchUsgPct
r7 <- Filter(function(p) p$n == 7, cl_study$stats$clutchUsgPct$split_half)[[1]]$r
ok("11. the score block carries 7 and the agreement measured at 7",
   ss$status == "ranked" && ss$sample_minimum == 7 && isTRUE(all.equal(ss$split_half_agreement, r7, tolerance = 1e-4)))
ev_def <- def_payload
ev_def$profiles <- lapply(seq_len(n), function(i) c(def_profiles[[i]], list(matchupEvents = if (i <= 4) 99L else 100L)))
pn <- attach_clutch_defense_standard_scores(ev_def, CD_SS_DEFENSE_STATS, shown, samples)
nav <- function(f) vapply(pn$profiles, function(p) as.numeric(p[[paste0("poaNavigation", f)]]), 1)
ok("11. navigation at 99 events has neither a league nor a position percentile; at 100 it has both",
   pn$standard_scores$stats$poaNavigation$sample_minimum == 100 &&
   all(is.na(nav("PercentileLeague")[1:4])) && all(is.na(nav("PercentilePosition")[1:4])) &&
   all(!is.na(nav("PercentileLeague")[-(1:4)])) && any(!is.na(nav("PercentilePosition")[-(1:4)])))
with_decision <- function(...) {
  x <- decided
  x$decisions[[1]] <- modifyList(x$decisions[[1]], list(...), keep.null = TRUE)
  tryCatch({ cd_ss_reliability(methodology, clutch_results = cl_study, owner_decisions = x); "accepted" }, error = conditionMessage)
}
ok("11. a decision for an unknown figure stops", grepl("no such stat", with_decision(key = "nope")))
ok("11. a decision made on an older verdict stops", grepl("the study now says", with_decision(study_minimum = 5)))
ok("11. a decision looser than the study stops", grepl("not stricter", with_decision(minimum = 5)))
ok("11. a minimum the curve never measured stops", grepl("not at the ranked bar", with_decision(minimum = 7.5)))
ok("11. a decision without a reason stops", grepl("date and a reason", with_decision(reason = "")))
in_block <- methodology
in_block$clutch <- c(cl_study[c("settings", "stats")], list(owner_decisions = decided$decisions))
ok("11. the published clutch block carries the same decisions when the files are not given",
   identical(cd_ss_reliability(in_block)$minimums, shown$minimums))
mfile <- tempfile("cdss_m_", fileext = ".json"); write_json(methodology, mfile, auto_unbox = TRUE, na = "null")
nofile <- suppressMessages(cd_ss_attach_from_files(many, CD_SS_CLUTCH_STATS, mfile, NULL, NULL,
  file.path(research, "clutch_reliability_study_results.json"), decisions_json = tempfile()))
ok("11. without the decisions file everything waits; the study's looser minimum is not published",
   all(vapply(nofile$standard_scores$stats, function(s) s$status == "pending_335", NA)))

# 8. idempotent
again <- attach_clutch_defense_standard_scores(dout, CD_SS_DEFENSE_STATS, rel, samples)
attr(again, "cd_sources") <- NULL; d2 <- dout; attr(d2, "cd_sources") <- NULL
ok("8. idempotent", identical(again, d2))

# 9. the tool on published-style files
td <- tempfile("cdss_"); dir.create(td)
json_out <- function(x, p) write_json(x, p, pretty = TRUE, auto_unbox = TRUE, na = "null")
# Published by the builder: a rim entry the tool must leave alone, and two stats
# it scores.
pub_rim <- list(z_type = "plain", lower_is_better = TRUE, sample_unit = "opp_shots_on_floor",
                status = "early_read")
pub_payload <- c(def_payload[setdiff(names(def_payload), "profiles")],
                 list(standard_scores = list(stats = list(rimDeterrenceIndex = pub_rim))), def_payload["profiles"])
json_out(pub_payload, file.path(td, "defensive_metrics.json"))
json_out(list(season = "2026-27", throughDate = "2026-12-07", generatedAt = "x", minDefGames = 5L,
              medianTeamGames = 20L,
              profiles = list(clutch_profile("5001", ts = NA, dwpa = -0), clutch_profile("5002"))),
         file.path(td, "clutch_leverage_metrics.json"))
json_out(methodology, file.path(td, "leader_methodology.json"))
json_out(list(season = "2026-27", season_totals = list(players = list(player_id = as.list(ids),
              min = as.list(unname(minutes))))), file.path(td, "player_leaders.json"))
before <- lapply(c("defensive_metrics.json", "clutch_leverage_metrics.json"),
                 function(f) readLines(file.path(td, f)))
rc <- system2(file.path(R.home("bin"), "Rscript"),
              c(shQuote(file.path(REPO_ROOT, "tools", "attach_clutch_defense_standard_scores.R")), shQuote(td)),
              stdout = TRUE, stderr = TRUE)
after <- lapply(c("defensive_metrics.json", "clutch_leverage_metrics.json"),
                function(f) readLines(file.path(td, f)))
is_subseq <- function(a, b) { j <- 1L; for (l in b) if (j <= length(a) && l == a[j]) j <- j + 1L; j > length(a) }
ok("9. tool keeps every old line in order (clutch, -0 and null kept)",
   is_subseq(before[[2]], after[[2]]) && any(grepl('"cDwpa": -0,', after[[2]], fixed = TRUE)))
pd <- fromJSON(file.path(td, "defensive_metrics.json"), simplifyVector = FALSE)
ps <- pd$standard_scores$stats
ok("9. tool keeps the builder's rim entry and adds no rim score",
   identical(ps$rimDeterrenceIndex, pub_rim) && is.null(ps$rimDfgDelta) &&
   !any(grepl("^rim.*(Percentile|Z)(League|Position)$", names(pd$profiles[[1]]))))
ok("9. tool scores poaNavigation and versatilityScore",
   all(c("poaNavigation", "versatilityScore") %in% names(ps)) &&
   all(vapply(ps[c("poaNavigation", "versatilityScore")], `[[`, "", "sample_unit") == "matchup_events"))
ok("9. tool changes no published profile value (defense)",
   { raw <- fromJSON(paste(before[[1]], collapse = "\n"), simplifyVector = FALSE)$profiles
     all(mapply(function(a, b) identical(a, b[names(a)]), raw, pd$profiles)) })

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
