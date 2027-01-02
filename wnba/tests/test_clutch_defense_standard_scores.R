# ==============================================================================
# tests/test_clutch_defense_standard_scores.R - ZS-1 fields on the Clutch and
# Defense files (front-office#384; ported from NBA_analytics#459)
#
# Offline, fixtures only (no cache, no network). Checks
# R/clutch_defense_standard_scores.R and tools/attach_clutch_defense_standard_scores.R:
#   1. every profile gains the four fields per listed stat; the block lists
#      every stat (3 Clutch, 4 Defense)
#   2. a study that lacks the curves of the WNBA specs: pending_335, fields null;
#      the committed study: early_read or hidden as its final_status says;
#      with the owner's decisions file on top, only stricter
#   3. a ranked curve (test spec): minimum = first grid n with r >= 0.7,
#      split-half r at that n, percentile and z match the ZS-1 helpers over the
#      qualified pool (league and G/F/C); below the minimum or no sample -> null
#   4. a curve between 0.5 and 0.7: early_read; below 0.5: hidden
#   5. a ranked curve that needs a sample no file holds: pending_335
#   6. a position group under 10 -> null for that group only
#   7. position comes from the projection file by player id, then the profile
#   8. existing keys keep their values and order; fields sit after their value
#      key (before it when it is the last key); the step is idempotent
#   9. the tool rewrites published files with additions only (including -0
#      and null) and writes each sidecar as {"standard_scores": {...}}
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

# Test specs with curves, to exercise the ranked / early-read / hidden paths
# that a future WNBA defensive study would switch on.
test_specs <- list(
  cd_ss_spec("rimDfgDelta", "rimDfgDelta", "plain", TRUE, "minutes",
             curve = list(source = "defensive_study", key = "rim_dfg_delta"), sample = "minutes"),
  cd_ss_spec("rimDeterrenceIndex", "rimDeterrenceIndex", "normal_score", FALSE, "minutes",
             curve = list(source = "defensive_study", key = "rim_deterrence_index"), sample = "minutes"),
  cd_ss_spec("dRapm", "dRapm", "plain", FALSE, "possessions_per_side",
             curve = list(source = "rapm", key = "drapm")),
  cd_ss_spec("versatilityScore", "versatilityScore", "normal_score", FALSE, "matchup_possessions"))
names(test_specs) <- vapply(test_specs, `[[`, "", "key")

set.seed(384)
n <- 40L
pos <- c(rep("G", 18), rep("F", 15), rep("C", 7))   # C under the group minimum
ids <- as.character(5000 + seq_len(n))
def_profiles <- lapply(seq_len(n), function(i) list(
  season = 2026L, playerId = ids[i], playerName = paste("P", i), team = "NY", position = pos[i],
  projMpg = 20, defensiveRole = "x",
  versatilityScore = round(runif(1, 50, 95), 1),
  rimDfgDelta = if (i == 3) -0 else round(rnorm(1, -1, 2), 1),
  rimDeterrenceIndex = round(runif(1, 0.5, 6), 1),
  dRapm = round(rnorm(1), 2),
  matchupDist = list(pgPct = 20, sgPct = 20, sfPct = 20, pfPct = 20, cPct = 20)))
minutes <- setNames(c(rep(300, n - 4), 60, 74, 75, NA), ids)  # 37, 38 below; 40 missing
samples <- list(minutes = minutes)
got_from <- function(profiles, f) vapply(profiles, function(p) as.numeric(p[[f]]), numeric(1))

cat("1-2. WNBA specs, study without their curves: every stat pending_335\n")
wd <- attach_clutch_defense_standard_scores(def_profiles, CD_SS_DEFENSE_STATS, rel)
ok("defense block lists the 4 inventory stats (W-054 to W-057)",
   identical(names(wd$block$standard_scores$stats),
             c("dRapm", "rimDfgDelta", "rimDeterrenceIndex", "versatilityScore")))
ok("every defense profile has all 16 fields",
   all(vapply(wd$profiles, function(p) all(cd_ss_new_keys(CD_SS_DEFENSE_STATS) %in% names(p)), logical(1))))
ok("every defense stat pending_335 with null fields",
   all(vapply(wd$block$standard_scores$stats, function(s) s$status == "pending_335", logical(1))) &&
   all(is.na(unlist(lapply(wd$profiles, function(p) p[cd_ss_new_keys(CD_SS_DEFENSE_STATS)])))))
ok("clutch spec covers W-050 to W-052",
   identical(names(CD_SS_CLUTCH_STATS), c("clutchFgPct", "clutchPpp", "clutchPoints")))
ok("block season from the profiles", identical(wd$block$standard_scores$season, "2026"))
ok("z types and lower_is_better as the inventory says",
   wd$block$standard_scores$stats$rimDeterrenceIndex$z_type == "normal_score" &&
   isTRUE(wd$block$standard_scores$stats$rimDfgDelta$lower_is_better) &&
   CD_SS_CLUTCH_STATS$clutchFgPct$declared == "logit" && CD_SS_CLUTCH_STATS$clutchPoints$declared == "sqrt")

cat("3. ranked curve\n")
dout <- attach_clutch_defense_standard_scores(def_profiles, test_specs, rel, samples = samples)
blk <- dout$block$standard_scores
rs <- blk$stats$rimDfgDelta
ok("rimDfgDelta ranked, minimum 75 minutes, r 0.72",
   rs$status == "ranked" && rs$sample_minimum == 75 && isTRUE(all.equal(rs$split_half_agreement, 0.72)) &&
   rs$sample_unit == "minutes" && isTRUE(rs$lower_is_better))
x <- vapply(def_profiles, function(p) as.numeric(p$rimDfgDelta), numeric(1))
qual <- !is.na(minutes) & minutes >= 75
exp <- standard_scores(x, position = pos, sample = unname(minutes), sample_minimum = 75,
                       declared = "plain", skew_transform = "normal_score")
got <- function(f) got_from(dout$profiles, f)
ok("league percentile and z match the helpers",
   identical(got("rimDfgDeltaPercentileLeague"), exp$scores$percentile_league) &&
   identical(got("rimDfgDeltaZLeague"), exp$scores$z_league))
ok("league pool = qualified players", rs$peer_groups$league == sum(qual))
ok("players under the minimum or without a sample are null",
   all(is.na(got("rimDfgDeltaPercentileLeague")[!qual])) && all(!is.na(got("rimDfgDeltaPercentileLeague")[qual])))
ok("G position percentile matches", identical(got("rimDfgDeltaPercentilePosition")[pos == "G"],
                                              exp$scores$percentile_position[pos == "G"]))

cat("4. early read and hidden\n")
es <- blk$stats$rimDeterrenceIndex
ok("rimDeterrenceIndex early_read at 75 (first r >= 0.5)",
   es$status == "early_read" && es$sample_minimum == 75 && isTRUE(all.equal(es$split_half_agreement, 0.52)))
ok("early_read fields null",
   all(is.na(unlist(lapply(dout$profiles, function(p) p[cd_ss_field_names("rimDeterrenceIndex")])))))
ok("dRapm hidden (curve < 0.5), fields null",
   blk$stats$dRapm$status == "hidden" && is.na(blk$stats$dRapm$sample_minimum) &&
   all(is.na(unlist(lapply(dout$profiles, function(p) p[cd_ss_field_names("dRapm")])))))

cat("5. no published sample\n")
nos <- attach_clutch_defense_standard_scores(def_profiles, test_specs, rel)
ok("ranked stat pending_335 without a sample; early_read and hidden need none",
   nos$block$standard_scores$stats$rimDfgDelta$status == "pending_335" &&
   nos$block$standard_scores$stats$rimDeterrenceIndex$status == "early_read" &&
   nos$block$standard_scores$stats$dRapm$status == "hidden")
ok("no study at all -> every stat pending_335",
   all(vapply(attach_clutch_defense_standard_scores(def_profiles, test_specs, NULL, samples = samples)$block$standard_scores$stats,
              function(s) s$status == "pending_335", logical(1))))

cat("5b. the committed study sets the status\n")
study <- jsonlite::fromJSON(file.path(REPO_ROOT, "docs", "research", CD_SS_STUDY_FILE), simplifyVector = FALSE)
lead <- jsonlite::fromJSON(file.path(REPO_ROOT, "docs", "research", "leader_reliability_study_results.json"), simplifyVector = FALSE)
real <- cd_ss_reliability(lead, study)
real_stats <- c(
  attach_clutch_defense_standard_scores(def_profiles, CD_SS_DEFENSE_STATS, real)$block$standard_scores$stats,
  attach_clutch_defense_standard_scores(def_profiles, CD_SS_CLUTCH_STATS, real)$block$standard_scores$stats)
ok("no stat is pending_335 and each status equals the study's final_status",
   all(vapply(names(real_stats), function(k) real_stats[[k]]$status == study$stats[[k]]$final_status, logical(1))))
ok("early_read minimums equal the study's final_minimum; hidden stats have none",
   all(vapply(names(real_stats), function(k) {
     m <- real_stats[[k]]$sample_minimum
     if (real_stats[[k]]$status == "hidden") is.na(m) else identical(as.numeric(m), as.numeric(study$stats[[k]]$final_minimum))
   }, logical(1))))
named_r <- Filter(function(p) p$n == 1000, study$stats$versatilityScore_named$split_half)[[1]]$r
ok("versatilityScore publishes the lower agreement of its two forms",
   isTRUE(all.equal(real_stats$versatilityScore$split_half_agreement, named_r)))
planted <- study
planted$stats$versatilityScore$final_status <- NULL
ok("without the study's final_status the curve alone would rank versatilityScore",
   !is.na(subset(cd_ss_reliability(lead, planted)$minimums, key == "versatilityScore")$ranked_minimum))

cat("5c. the owner's decisions sit on top of the study\n")
decided <- jsonlite::fromJSON(file.path(REPO_ROOT, "docs", "research", CD_SS_DECISIONS_FILE), simplifyVector = FALSE)
shown <- cd_ss_reliability(lead, study, decided)
shown_stats <- c(
  attach_clutch_defense_standard_scores(def_profiles, CD_SS_DEFENSE_STATS, shown)$block$standard_scores$stats,
  attach_clutch_defense_standard_scores(def_profiles, CD_SS_CLUTCH_STATS, shown)$block$standard_scores$stats)
decided_keys <- vapply(decided$decisions, `[[`, character(1), "key")
ok("the decisions are the two hidden defensive stats, dated 2027-01-01",
   setequal(decided_keys, c("rimDfgDelta", "versatilityScore")) &&
   all(vapply(decided$decisions, function(d) d$status == "hidden" && d$date == "2027-01-01", logical(1))))
ok("decided stats are hidden with no minimum and no agreement",
   all(vapply(shown_stats[decided_keys], function(s)
     s$status == "hidden" && is.na(s$sample_minimum) && is.na(s$split_half_agreement), logical(1))))
ok("every other stat keeps the study's entry; clutchPoints stays early_read from 14",
   identical(shown_stats[setdiff(names(shown_stats), decided_keys)],
             real_stats[setdiff(names(real_stats), decided_keys)]) &&
   shown_stats$clutchPoints$status == "early_read" && shown_stats$clutchPoints$sample_minimum == 14)
with_decision <- function(...) {
  x <- decided
  x$decisions[[1]] <- utils::modifyList(x$decisions[[1]], list(...), keep.null = TRUE)
  tryCatch({ cd_ss_reliability(lead, study, x); "accepted" }, error = conditionMessage)
}
ok("a decision for a stat the study lacks stops", grepl("no such stat", with_decision(key = "nope")))
ok("a decision made on an older verdict stops", grepl("the study now says", with_decision(study_minimum = 800)))
ok("a decision looser than the study stops",
   grepl("not stricter", with_decision(status = "ranked", minimum = 1000)) &&
   grepl("not stricter", with_decision(status = "early_read", minimum = 800)))
ok("a minimum the curve never measured stops",
   grepl("not at the early_read bar", with_decision(status = "early_read", minimum = 1100)))
ok("a decision without a reason stops", grepl("date and a reason", with_decision(reason = "")))
no_file <- tempfile("cdss_nodec_"); dir.create(no_file)
nd <- suppressMessages(cd_ss_attach_and_write(
  def_profiles, CD_SS_DEFENSE_STATS, file.path(no_file, "defensive_metrics.json"),
  file.path(REPO_ROOT, "docs", "research", "leader_reliability_study_results.json"), NULL,
  decisions_json = file.path(no_file, "absent.json")))
ok("a missing decisions file gives pending_335, never the study's looser status",
   all(vapply(nd$block$standard_scores$stats, function(s) s$status == "pending_335", logical(1))))

cat("6. small group\n")
ok("C group (7) null, G and F published",
   rs$peer_groups$position$C == 0L &&
   all(is.na(got("rimDfgDeltaPercentilePosition")[pos == "C"])) &&
   any(!is.na(got("rimDfgDeltaZPosition")[pos == "F"])))

cat("7. position from the projection file\n")
# Move 12 of the guards to C in the projection file: C then has 19 members.
proj_pos <- setNames(ifelse(seq_len(n) <= 12, "C", pos), ids)
jp <- attach_clutch_defense_standard_scores(def_profiles, test_specs, rel, positions = proj_pos,
                                            samples = samples)
ok("projection file positions drive the groups",
   jp$block$standard_scores$stats$rimDfgDelta$peer_groups$position$C ==
     sum(qual & proj_pos[ids] == "C"))
ok("a player missing from the projection file keeps her own position",
   identical(unname(cd_ss_positions_from_projections(data.frame(player_id = "1", position = "F"))), "F"))
ok("position mapping G/F/C (PG->G, SF->F, C->C, other->NA)",
   identical(cd_ss_position_group(c("PG", "SF", "C", "G", "X")), c("G", "F", "C", "G", NA)))

cat("8. order, values, idempotent\n")
p1 <- dout$profiles[[1]]
old_names <- names(def_profiles[[1]])
ok("existing keys keep their order", identical(names(p1)[names(p1) %in% old_names], old_names))
ok("existing values unchanged",
   all(vapply(seq_len(n), function(i) identical(dout$profiles[[i]][old_names], def_profiles[[i]]), logical(1))))
ok("fields right after their value key",
   identical(names(p1)[match("rimDfgDelta", names(p1)) + 1:4], cd_ss_field_names("rimDfgDelta")))
last <- list(season = 2026L, playerId = "1", position = "G", clutchPpp = 1.1)
li <- attach_clutch_defense_standard_scores(list(last), CD_SS_CLUTCH_STATS["clutchPpp"], NULL)
ok("last key: fields go before it", tail(names(li$profiles[[1]]), 1) == "clutchPpp")
again <- attach_clutch_defense_standard_scores(dout$profiles, test_specs, rel, samples = samples)
ok("idempotent", identical(again$profiles, dout$profiles) && identical(again$block, dout$block))
ok("season 2026-27 refused",
   inherits(tryCatch(attach_clutch_defense_standard_scores(def_profiles, test_specs, rel, season = "2026-27"),
                     error = identity), "error"))

cat("9. the tool on published-style files\n")
td <- tempfile("cdss_"); dir.create(td)
json_out <- function(x, p, na = TRUE) {
  if (na) write_json(x, p, pretty = TRUE, auto_unbox = TRUE, na = "null")
  else write_json(x, p, pretty = TRUE, auto_unbox = TRUE)
}
json_out(def_profiles, file.path(td, "defensive_metrics.json"), na = FALSE)
clutch_profile <- function(id, fg = 50, ppp = 1.1) list(
  season = 2026L, playerId = id, playerName = "P", team = "NY", position = "G",
  clutchArchetype = "x", clutchFga = 10L, clutchPoints = 12L, clutchFgPct = fg,
  clutchScoringPlays = 5L, clutchPpp = ppp, provenance = "REAL_CURRENT_SEASON")
json_out(list(clutch_profile("5001", fg = NA, ppp = NA), clutch_profile("5002")),
         file.path(td, "clutch_leverage_metrics.json"))
json_out(data.frame(player_id = ids, position = pos), file.path(td, "projections_season_players.json"))
before <- lapply(c("defensive_metrics.json", "clutch_leverage_metrics.json"),
                 function(f) readLines(file.path(td, f)))
out <- system2(file.path(R.home("bin"), "Rscript"),
               c(shQuote(file.path(REPO_ROOT, "tools", "attach_clutch_defense_standard_scores.R")), shQuote(td)),
               stdout = TRUE, stderr = TRUE)
ok("tool exits 0", is.null(attr(out, "status")))
after <- lapply(c("defensive_metrics.json", "clutch_leverage_metrics.json"),
                function(f) readLines(file.path(td, f)))
is_subseq <- function(a, b) { j <- 1L; for (l in b) if (j <= length(a) && l == a[j]) j <- j + 1L; j > length(a) }
ok("tool keeps every old line in order (defense, -0 kept)",
   is_subseq(before[[1]], after[[1]]) && any(grepl('"rimDfgDelta": -0,', after[[1]], fixed = TRUE)))
ok("tool keeps every old line in order (clutch, null kept)",
   is_subseq(before[[2]], after[[2]]) && any(grepl('"clutchFgPct": null,', after[[2]], fixed = TRUE)))
ok("tool adds exactly 4 lines per stat per profile",
   length(after[[1]]) == length(before[[1]]) + n * 16L &&
   length(after[[2]]) == length(before[[2]]) + 2L * 12L)
for (f in c("defensive_metrics", "clutch_leverage_metrics")) {
  side_txt <- paste(readLines(file.path(td, paste0(f, ".standard_scores.json"))), collapse = "\n")
  side <- fromJSON(side_txt, simplifyVector = FALSE)
  ok(sprintf("%s sidecar holds only standard_scores, season 2026, nulls written", f),
     identical(names(side), "standard_scores") && side$standard_scores$season == "2026" &&
     grepl('"sample_minimum": null', side_txt, fixed = TRUE))
}
ok("sidecar path", cd_ss_sidecar_path("a/defensive_metrics.json") == "a/defensive_metrics.standard_scores.json")

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
