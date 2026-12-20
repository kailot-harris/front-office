# ==============================================================================
# tests/test_players_standard_scores.R - Players-hub percentile and z-score
# fields (front-office#386, ZS-2d). Offline: synthetic inputs plus the published
# files under web/public/data; no cache, no network.
#
#   1. ps_score_stat: pending / ranked / early read / small peer group rules
#   2. leader cards: statuses from the study, the published rows obey the rules
#   3. published position mapping (owner decision 6)
#   4. the builders' post-write step reproduces the published files exactly
#      (strip the new keys, re-attach, compare), so the daily run and the
#      one-off attach tool agree
#   5. the builders call the step
#
# Usage: Rscript tests/test_players_standard_scores.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)
suppressPackageStartupMessages(library(jsonlite))

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label)) else {
    failures <<- failures + 1L; cat(sprintf("[FAIL] %s\n", label))
  }
}

# Keep the local rebuild record (NFL_analytics#456) out of this checkout's logs/:
# these tests write files with the real published names.
Sys.setenv(NFL_REBUILD_RECORD = tempfile("rebuild_record_", fileext = ".json"))
source("config.R")
source("build_player_leaders.R")
DATA <- WEB_DATA_DIR
ss <- ps_minimums()
ok("study minimums load", !is.null(ss) && nrow(ss$minimums) > 0)

# 1. ps_score_stat --------------------------------------------------------------
set.seed(386)
x <- rnorm(40, 200, 40); s <- rep(5, 40); pos <- rep(c("QB", "RB"), each = 20)
r <- ps_score_stat(x, pos, s, study_key = NA_character_, declared = "plain", sample_unit = "games",
                   positions = c("QB", "RB"), ss = ss)
ok("no study curve: status pending_335", identical(r$meta$status, "pending_335"))
ok("no study curve: every field null", all(is.na(as.matrix(r$scores))))
ok("no study curve: sample_minimum null", is.na(r$meta$sample_minimum))

r <- ps_score_stat(x, pos, s, study_key = "pass_ypg", declared = "plain", sample_unit = "games",
                   positions = c("QB", "RB"), ss = ss)
ok("pass_ypg curve: ranked at the derived minimum (1 game)",
   identical(r$meta$status, "ranked") && r$meta$sample_minimum == 1)
ok("ranked: every row has a league percentile in (0, 100)",
   all(r$scores$percentile_league > 0 & r$scores$percentile_league < 100))
ok("ranked: split_half_agreement is the curve value at the minimum (>= 0.7)",
   is.numeric(r$meta$split_half_agreement) && r$meta$split_half_agreement >= 0.7)
ok("ranked: peer counts league 40, QB 20, RB 20",
   r$meta$peer_groups$league == 40 && r$meta$peer_groups$position$QB == 20)

r9 <- ps_score_stat(x[1:29], c(rep("QB", 20), rep("RB", 9)), s[1:29], study_key = "pass_ypg",
                    declared = "plain", sample_unit = "games", positions = c("QB", "RB"), ss = ss)
ok("peer group of 9: position fields null for that group",
   all(is.na(r9$scores$percentile_position[21:29])) && all(!is.na(r9$scores$percentile_position[1:20])))

r <- ps_score_stat(runif(40), pos, rep(400, 40), study_key = "pass_succ", declared = "logit",
                   sample_unit = "dropbacks", positions = c("QB", "RB"), ss = ss)
ok("pass_succ curve: early_read at 300 dropbacks", identical(r$meta$status, "early_read") && r$meta$sample_minimum == 300)
ok("early read: every field null (no percentile, no z)", all(is.na(as.matrix(r$scores))))
ok("early read: no qualified pool counted", r$meta$peer_groups$league == 0)

r <- ps_score_stat(runif(40) * 100, pos, s, study_key = "pass_ypg", declared = "logit",
                   sample_unit = "games", positions = c("QB", "RB"), ss = ss)
ok("logit on values outside [0, 1]: rank-based normal_score instead", identical(r$meta$z_type, "normal_score"))

r <- ps_score_stat(rnorm(40), pos, rep(0, 40), study_key = "pass_ypg", declared = "plain",
                   sample_unit = "games", positions = c("QB", "RB"), ss = ss)
ok("sample below the minimum: null", all(is.na(as.matrix(r$scores))))

# 2. Leader cards ---------------------------------------------------------------
expected_status <- c(pass_ypg = "ranked", rush_ypg = "ranked", rec_ypg = "ranked",
                     pass_succ = "early_read", sack_rate = "early_read", catch_rate = "early_read",
                     pass_epa = "hidden", pass_cpoe = "hidden", int_rate = "hidden", rush_epa = "hidden",
                     rush_succ = "hidden", rush_yac = "hidden", rec_epa = "hidden",
                     pass_td = "pending_335", receptions = "pending_335", sacks = "pending_335",
                     def_int = "pending_335", tfl = "pending_335", pressures = "pending_335",
                     total_epa = "pending_335")
metas <- lapply(names(expected_status), function(k) ldr_standard_scores(LDR_STATS[[k]], NULL, ss)$meta)
names(metas) <- names(expected_status)
got <- vapply(metas, `[[`, "", "status")
for (k in names(expected_status)) ok(sprintf("card %s: status %s", k, expected_status[[k]]), identical(got[[k]], expected_status[[k]]))
ok("ranked minimums 1 / 2 / 3 games (pass / rush / rec yards per game)",
   metas$pass_ypg$sample_minimum == 1 && metas$rush_ypg$sample_minimum == 2 && metas$rec_ypg$sample_minimum == 3)
ok("early-read minimums 300 / 275 dropbacks, 75 targets",
   metas$pass_succ$sample_minimum == 300 && metas$sack_rate$sample_minimum == 275 &&
     metas$catch_rate$sample_minimum == 75)
ok("sack rate and interception rate are lower-is-better",
   isTRUE(metas$sack_rate$lower_is_better) && isTRUE(metas$int_rate$lower_is_better))

pl <- fromJSON(file.path(DATA, "player_leaders.json"), simplifyVector = FALSE)
blk <- pl$standard_scores
ok("player_leaders.json: one top-level standard_scores block, convention 1, outlier 2",
   identical(blk$convention_version, 1L) && identical(blk$outlier_abs_z, 2L))
ok("player_leaders.json: block lists every card",
   setequal(names(blk$stats), vapply(pl$cards, `[[`, "", "key")))
ok("player_leaders.json: published statuses match the study",
   identical(vapply(blk$stats[names(expected_status)], `[[`, "", "status"), expected_status))
rows_ok <- TRUE; ranked_seen <- 0L; outliers <- 0L
for (cd in pl$cards) {
  st <- blk$stats[[cd$key]]
  for (r in cd$leaders) {
    f <- c(r$percentile_league, r$z_league, r$percentile_position, r$z_position)
    if (!identical(r$key, cd$key) || !all(LDR_SS_FIELDS %in% names(r))) rows_ok <- FALSE
    if (!identical(st$status, "ranked") && length(f)) rows_ok <- FALSE
    if (identical(st$status, "ranked")) {
      ranked_seen <- ranked_seen + 1L
      if (is.null(r$percentile_league) || r$percentile_league <= 0 || r$percentile_league >= 100) rows_ok <- FALSE
      if (!is.null(r$z_position) && abs(round(r$z_position, 2)) >= 2) outliers <- outliers + 1L
    }
  }
}
ok("leader rows: every row has key + four fields; null unless the stat is ranked", rows_ok)
ok("leader rows: ranked rows exist (pass / rush / rec yards per game)", ranked_seen >= 30)
cat(sprintf("    (%d ranked leader rows, %d at |z| >= 2 on the position z)\n", ranked_seen, outliers))

# 3. Position mapping -------------------------------------------------------------
pg <- pl$methods$position_groups
ok("methods.position_groups lists QB RB WR TE DL LB DB",
   identical(unlist(pg$groups), c("QB", "RB", "WR", "TE", "DL", "LB", "DB")))
m <- setNames(lapply(pg$mapping, function(x) unlist(x$positions)), vapply(pg$mapping, `[[`, "", "group"))
ok("mapping: OLB is a linebacker, EDGE a defensive lineman, NB a defensive back",
   "OLB" %in% m$LB && "EDGE" %in% m$DL && "NB" %in% m$DB)
ok("mapping agrees with nfl_position_group()",
   all(vapply(names(m), function(g) all(nfl_position_group(m[[g]]) == g), logical(1))))
ok("mapping text names the league-only positions", grepl("OL, K, P", pg$text, fixed = TRUE))

# 4. The post-write step reproduces the published files ---------------------------
roundtrip <- function(kind, path) {
  tmp <- tempfile("ps_"); dir.create(tmp)
  on.exit(unlink(tmp, recursive = TRUE))
  pub <- fromJSON(path, simplifyVector = FALSE)
  t <- file.path(tmp, basename(path))
  ps_write_json(ps_strip_new_keys(pub), t)
  if (kind == "passing") {
    dir.create(file.path(tmp, "passing"))
    for (f in list.files(file.path(dirname(path), "passing"), "[.]json$", full.names = TRUE))
      ps_write_json(ps_strip_new_keys(fromJSON(f, simplifyVector = FALSE)), file.path(tmp, "passing", basename(f)), pretty = FALSE)
  }
  season <- if (kind == "dna") pub$season else CURRENT_SEASON
  res <- suppressMessages(ps_attach_published(kind, t, season = season))
  same <- identical(res, "ok") && identical(fromJSON(t, simplifyVector = FALSE), pub)
  if (kind != "dna") {
    same <- same && identical(fromJSON(ps_sidecar_path(t), simplifyVector = FALSE),
                              fromJSON(ps_sidecar_path(path), simplifyVector = FALSE))
  }
  if (kind == "passing") {
    for (f in list.files(file.path(dirname(path), "passing"), "[.]json$", full.names = TRUE))
      same <- same && identical(fromJSON(file.path(tmp, "passing", basename(f)), simplifyVector = FALSE),
                                fromJSON(f, simplifyVector = FALSE))
  }
  same
}
ok("player_qb_profiles.json: builder step reproduces the published fields and sidecar",
   roundtrip("qb_profiles", WEB_JSON_PLAYER_QB_PROFILES))
ok("clutch_leverage_metrics.json: builder step reproduces the published fields and sidecar",
   roundtrip("clutch", WEB_JSON_CLUTCH_LEVERAGE_METRICS))
ok("passing_index.json + passing/: builder step reproduces the published fields and blocks",
   roundtrip("passing", WEB_JSON_PASSING_INDEX))
ok("player_dna_profiles.json: builder step reproduces the published fields and block",
   roundtrip("dna", WEB_JSON_PLAYER_DNA_PROFILES))

clutch <- fromJSON(WEB_JSON_CLUTCH_LEVERAGE_METRICS, simplifyVector = FALSE)
ok("clutch rows: camelCase fields beside each stat",
   all(c("clutchEpaPercentileLeague", "clutchEpaZPosition", "turnoverFragilityPercentilePosition") %in% names(clutch[[1]])))
qbs <- fromJSON(WEB_JSON_PLAYER_QB_PROFILES, simplifyVector = FALSE)
ok("QB profile rows: snake_case fields beside off_epa_roll / off_cpoe_roll",
   all(c("off_epa_roll_percentile_league", "off_cpoe_roll_z_position") %in% names(qbs[[1]])))
# Rebuild record (NFL_analytics#456). The roundtrips above wrote copies with
# published names into temp folders: none may be noted.
ok("temp copies with published names are never noted in the rebuild record",
   is.null(rebuild_record_read()))
local({
  # Treat a temp folder as the published folder for this check only.
  tmp <- tempfile("ps_rr_"); dir.create(tmp); on.exit(unlink(tmp, recursive = TRUE))
  t <- file.path(tmp, "player_qb_profiles.json")
  ps_write_json(ps_strip_new_keys(fromJSON(WEB_JSON_PLAYER_QB_PROFILES, simplifyVector = FALSE)), t)
  old <- WEB_DATA_DIR; assign("WEB_DATA_DIR", tmp, envir = globalenv())
  on.exit(assign("WEB_DATA_DIR", old, envir = globalenv()), add = TRUE)
  suppressMessages(ps_attach_published("qb_profiles", t, note = FALSE))
  ok("ps_attach_published(note = FALSE) (manual re-attach) does not note a rebuild",
     is.null(rebuild_record_read()))
  suppressMessages(ps_attach_published("qb_profiles", t))
  r <- rebuild_record_read()
  ok("ps_attach_published notes the file and its sidecar when in the published folder",
     !is.null(r) && setequal(names(r$files), c("player_qb_profiles.json", "player_qb_profiles.standard_scores.json")))
})
ok("tools/attach_players_standard_scores.R re-attaches with note = FALSE",
   any(grepl("ps_attach_published(kind, path, season = season, note = FALSE)",
             readLines("tools/attach_players_standard_scores.R"), fixed = TRUE)))
ok("tools/attach_team_standard_scores.R does not note the rebuild record",
   !any(grepl("rebuild_record_note", readLines("tools/attach_team_standard_scores.R"), fixed = TRUE)))
ok("ps_attach_published never raises: a missing file returns its error",
   !identical(suppressMessages(ps_attach_published("clutch", file.path(tempdir(), "nope.json"))), "ok"))
ok("ps_strip_new_keys keeps a card's own key", identical(ps_strip_new_keys(pl)$cards[[1]]$key, pl$cards[[1]]$key))

# 5. The builders call the step ----------------------------------------------------
hook <- function(file, kind) any(grepl(sprintf('ps_attach_published("%s"', kind), readLines(file), fixed = TRUE))
ok("export_web_datasets.R adds the fields to player_qb_profiles.json", hook("export_web_datasets.R", "qb_profiles"))
ok("build_clutch_dataset.R adds the fields", hook("build_clutch_dataset.R", "clutch"))
ok("build_passing_dataset.R adds the fields", hook("build_passing_dataset.R", "passing"))
ok("build_player_dna_dataset.R adds the fields", hook("build_player_dna_dataset.R", "dna"))
ok("tools/publish_web.R runs gate 7 in assertion J",
   any(grepl("standard_scores_repo_check.mjs", readLines("tools/publish_web.R"), fixed = TRUE)))

cat(sprintf("\n%d check(s), %d failure(s)\n", checks, failures))
quit(status = if (failures == 0L) 0L else 1L)
