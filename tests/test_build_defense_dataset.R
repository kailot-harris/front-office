# ==============================================================================
# tests/test_build_defense_dataset.R - the Defense page's rim number and dRapm
# after front-office#336 (owner decision 2026-12-10).
#
#   1. Reliability minimums come from the existing study files: the measured
#      player rim shift (det_player_rim) and D-RAPM (rapm drapm) never reach
#      0.5 split-half, so both are hidden for every sample.
#   2. The published web/public/data/defensive_metrics.json: one rim key
#      (rimDeterrenceIndex, no rimDfgDelta), a status and sample per player,
#      hidden values null, non-hidden values at or above their minimum,
#      rapmSeason the current season, and the ZS-1 block on the measured curve.
#   3. The producer publishes no box-score rim value: the old formula feeds
#      only the role.
#   4. Opponent positions (NBA_analytics#674): the producer's own position and
#      matchup-count statements, run on made-up rows. A finer box-score listing
#      counts under its group, and one with no group is left out with a [WARN].
# No cache and no network: reads the committed study files and published JSON.
#
# Usage: Rscript tests/test_build_defense_dataset.R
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

source(file.path(REPO_ROOT, "R", "standard_scores.R"))
source(file.path(REPO_ROOT, "R", "clutch_defense_standard_scores.R"))
source(file.path(REPO_ROOT, "R", "defensive_onoff.R"))

meth_path <- file.path(REPO_ROOT, "web", "public", "data", "leader_methodology.json")
study_path <- file.path(REPO_ROOT, "docs", "research", "defensive_reliability_study_results.json")
json_path <- file.path(REPO_ROOT, "web", "public", "data", "defensive_metrics.json")

# 1. Minimums from the existing study figures
rel <- cd_ss_reliability(jsonlite::fromJSON(meth_path, simplifyVector = FALSE),
                         jsonlite::fromJSON(study_path, simplifyVector = FALSE))
m <- rel$minimums
rim <- m[m$source == "defensive_study" & m$key == "det_player_rim", ]
dr <- m[m$source == "rapm" & m$key == "drapm", ]
ok("1. det_player_rim curve found: unit opponent shots on the floor, best split-half 0.4384",
   nrow(rim) == 1L && rim$unit == "opp_shots_on_floor" && isTRUE(all.equal(rim$max_split_half_r, 0.4384)))
ok("1. det_player_rim never reaches 0.5 or 0.7: no early-read or ranked minimum",
   is.na(rim$early_read_minimum) && is.na(rim$ranked_minimum))
ok("1. drapm curve found, best split-half below 0.5, no minimum",
   nrow(dr) == 1L && dr$max_split_half_r < 0.5 && is.na(dr$early_read_minimum) && is.na(dr$ranked_minimum))
g <- gate_by_reliability(c(-4.0, 3.0), c(500, 1e6), rim$ranked_minimum, rim$early_read_minimum)
ok("1. so the rim shift is hidden for every sample (value withheld)",
   all(g$status == "hidden") && all(is.na(g$value)))

# 2. Published file
d <- jsonlite::fromJSON(json_path, simplifyVector = FALSE)
pr <- d$profiles
has <- function(k) vapply(pr, function(p) k %in% names(p), logical(1))
val <- function(k) lapply(pr, function(p) p[[k]])
ok("2. no profile carries rimDfgDelta or its score fields",
   !any(has("rimDfgDelta")) && !any(vapply(pr, function(p) any(grepl("^rimDfg", names(p))), logical(1))))
rim_keys <- unique(unlist(lapply(pr, function(p) grep("^rim", names(p), value = TRUE))))
ok("2. the only rim value key is rimDeterrenceIndex (plus its status, sample and score fields)",
   setequal(rim_keys, c("rimDeterrenceIndex", "rimDeterrenceIndexStatus", "rimDeterrenceIndexSample",
                        cd_ss_field_names("rimDeterrenceIndex"))))
statuses <- c("ranked", "early_read", "hidden")
for (k in c("rimDeterrenceIndex", "dRapm")) {
  st <- vapply(val(paste0(k, "Status")), function(x) if (is.null(x)) NA_character_ else x, character(1))
  smp <- vapply(val(paste0(k, "Sample")), function(x) if (is.null(x)) NA_real_ else as.numeric(x), numeric(1))
  v <- vapply(val(k), function(x) if (is.null(x)) NA_real_ else as.numeric(x), numeric(1))
  mins <- if (k == "dRapm") dr else rim
  ok(sprintf("2. %s: every profile has a status and a whole-number sample", k),
     all(st %in% statuses) && all(!is.na(smp)) && all(smp == round(smp)))
  ok(sprintf("2. %s: hidden values are null", k), all(is.na(v[st == "hidden"])))
  ok(sprintf("2. %s: each status follows the study minimums for its sample", k),
     identical(unname(st), reliability_status(smp, mins$ranked_minimum, mins$early_read_minimum)))
}
ok("2. rapmSeason is the current season (2026-27 fit)", identical(d$rapmSeason, d$season))
ss <- d$standard_scores$stats
ok("2. ZS-1 block: no rimDfgDelta; rimDeterrenceIndex on opponent shots on the floor, lower values first",
   is.null(ss$rimDfgDelta) && identical(ss$rimDeterrenceIndex$sample_unit, "opp_shots_on_floor") &&
     isTRUE(ss$rimDeterrenceIndex$lower_is_better))
ok("2. ZS-1 block status matches the per-player rule (hidden while the curve never reaches 0.5)",
   identical(ss$rimDeterrenceIndex$status, "hidden") && identical(ss$dRapm$status, "hidden"))

# 3. Producer source: no published box-score rim value
src <- paste(readLines(file.path(REPO_ROOT, "build_defense_dataset.R"), warn = FALSE), collapse = "\n")
ok("3. the producer writes no rimDfgDelta key", !grepl("rimDfgDelta\\s*=", src))
ok("3. rimDeterrenceIndex is the gated measured shift", grepl("rimDeterrenceIndex = rim_gate\\$value", src))
ok("3. the old formula's only use is the role (role_rim_formula), and it is not published",
   grepl("role_rim_formula <= -6.0", src) && !grepl("= role_rim_formula", src) &&
     !grepl("rim_factor \\* 10", src))
ok("3. dRapm is the gated current-season fit", grepl("dRapm = d_rapm_gate\\$value", src) &&
     grepl("LEADERS_RAPM_CACHE_FILE", src))

# 4. Opponent positions: the producer's statements, run on made-up rows
suppressPackageStartupMessages(library(dplyr))
row <- function(id, pos, ast, reb) data.frame(athlete_id = id, athlete_position_abbreviation = pos,
                                              assists = ast, rebounds = reb, minutes = "20")
box_rows <- rbind(
  row(1, "G", 6, 2), row(2, "SG", 2, 2), row(3, "PG", 7, 2),
  row(4, "PF", 5, 4), row(5, "PF", 1, 9), row(6, "SF", 1, 3), row(7, "C", 1, 9), row(8, "G-F", 1, 3),
  row(9, "X", 1, 9),
  # Listed three ways over five games: F by group, although "C" is the most common single listing.
  row(11, c("C", "C", "F", "PF", "SF"), 1, 3))
# Defender 900 has one event against every player, 901 only against players 9 and 10.
run_positions <- function(box) {
  env <- new.env(parent = globalenv())
  env$box_df <- box
  env$blk_events <- data.frame(def_id = "900", opp_id = unique(as.character(box$athlete_id)))
  env$stl_events <- data.frame(def_id = "901", opp_id = c("9", "10"))
  env$foul_events <- env$blk_events[0, ]
  wanted <- c("p_stats", "pos_map", "all_def_events", "def_matchups")
  env$out <- capture.output(for (e in parse(file.path(REPO_ROOT, "build_defense_dataset.R"), keep.source = FALSE)) {
    assigns <- is.call(e) && identical(e[[1]], as.name("<-")) && is.name(e[[2]]) && as.character(e[[2]]) %in% wanted
    warns <- is.call(e) && identical(e[[1]], as.name("for")) && any(grepl("p_stats", deparse(e[[3]]), fixed = TRUE))
    if (assigns || warns) eval(e, env)
  })
  env
}
env <- run_positions(box_rows)
warned <- env$out
got <- unname(env$pos_map[as.character(1:11)])
ok("4. PG and SG listings count as guards", identical(got[1:3], c("PG", "SG", "PG")))
ok("4. PF and SF listings count as forwards, split by rebounds as F is (the #674 listing is not a center)",
   identical(got[4:6], c("SF", "PF", "SF")))
ok("4. C is a center and a combined listing takes its first letter", identical(got[7:8], c("C", "SG")))
ok("4. an unknown listing has no position", is.na(got[9]))
ok("4. listings are grouped before the most common one is taken", identical(got[11], "SF"))
ok("4. one [WARN] per player without a group, naming the id and the listing",
   length(grep("[WARN]", warned, fixed = TRUE)) == 1L && any(grepl("id 9 .*'X'", warned)))
dm <- env$def_matchups
ok("4. events against a player without a group are left out, not counted as against a center",
   identical(unlist(dm[dm$def_id == "900", -1], use.names = FALSE), c(9L, 2L, 2L, 3L, 1L, 1L)))
ok("4. a defender with only such events has no matchup row (published as null)", !("901" %in% dm$def_id))
none <- tryCatch(run_positions(rbind(box_rows, row(10, NA, 1, 9))), error = function(e) NULL)
ok("4. a player with no listing at all does not stop the stage: no position and a [WARN]",
   !is.null(none) && is.na(none$pos_map[["10"]]) && any(grepl("WARN.*id 10 .*'NA'", none$out)))

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
