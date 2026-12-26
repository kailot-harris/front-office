# ==============================================================================
# build_team_shot_defence.R - team defensive shot chart (front-office#337 DS-1,
# team level first; the player-level chart waits, see below)
#
# Writes web/public/data/team_shot_defence/:
#   <team>.json   one per defence (lower-case code, e.g. atl.json): per zone, the
#                 opponent shot-share shift and accuracy difference against this
#                 defence vs the league, each with a 95% interval, shots faced,
#                 RS-1 agreement at that sample, percentile and z (ranked only)
#                 and the reliability tier of every number
#   index.json    generated_at, through_date, league rates, method, minimums,
#                 tier counts, one scatter row per defence and the hypothesis test
#
# Inputs (current season only, CURRENT_SEASON in config.R):
#   cache/nba_pbp_<CURRENT_SEASON>.rds   ESPN play-by-play (ingest stage). It
#       carries the game id and both teams, so every opponent shot is joined to
#       the defence it was taken against here, in the pipeline (the published
#       shots/ files have no game id). A team-level shot needs no lineup, so
#       RS-1's lineup join (R/defensive_onoff.R join_shots_to_lineups) is not
#       used; its zone classifier is.
#   web/public/data/leader_methodology.json, block `defensive` (RS-1,
#       front-office#335): the team minimums and split-half agreement. No
#       minimum is chosen here.
#
# Why team level only: RS-1 found no player-level raw measure reaching 0.5 in
# one season, and DS-2 none adjusted reaching 0.7, so the player chart and the
# player scatter are not built (front-office#337, owner, 2026-12-09).
#
# No random numbers are drawn (intervals are beta quantiles, the correlation
# interval is Fisher's z); set.seed is called anyway so any later resampling
# stays reproducible.
#
# Usage: Rscript build_team_shot_defence.R
# Set NBA_SKIP_STAGE_AUTORUN=1 to source this file for its definitions only.
# ==============================================================================

.TSD_DIR <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  ofile <- NULL
  for (fr in sys.frames()) {
    cand <- tryCatch(get("ofile", envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(cand) && length(cand) == 1L && nzchar(cand)) ofile <- cand
  }
  base <- if (!is.null(ofile)) dirname(ofile)
          else if (length(f) == 1L && nzchar(f) && grepl("build_team_shot_defence\\.R$", f)) dirname(f)
          else getwd()
  normalizePath(base, winslash = "/", mustWork = FALSE)
})

suppressPackageStartupMessages(library(jsonlite))
if (!exists("WEB_DATA_DIR") || !exists("CACHE_DIR") || !exists("NBA_TEAM_CROSSWALK")) {
  source(file.path(.TSD_DIR, "config.R"), local = FALSE)
}
# Atomic writes (NBA_analytics#514); config.R loads them, this covers a run without it.
if (!exists("write_atomic", mode = "function")) {
  source(file.path(.TSD_DIR, "R", "atomic_write.R"), local = FALSE)
}
source(file.path(.TSD_DIR, "R", "defensive_onoff.R"), local = FALSE)
source(file.path(.TSD_DIR, "R", "team_shot_defence.R"), local = FALSE)

TSD_SEED <- 337L

.tsd_json <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", na = "null",
                                                       digits = NA, pretty = FALSE))
# Shared atomic write (R/atomic_write.R, NBA_analytics#514).
.tsd_write <- function(x, path) {
  write_lines_atomic(.tsd_json(x), path, useBytes = TRUE)
}

TSD_CAVEATS <- c(
  "Against this defense: every opponent field-goal attempt in this defense's games, compared with the league's.",
  "The opponents' own shooting tendencies are not accounted for: a defense that met many rim-attacking teams shows more rim shots against it.",
  "These numbers describe where opponents shot and how well; they do not say why.",
  "Rim and paint shot shares, and accuracy at the rim, are not published for now: they appear to include differences in how home arenas record shot distance (NBA_analytics#626)."
)

build_team_shot_defence <- function(season = CURRENT_SEASON, cache_dir = CACHE_DIR, data_dir = WEB_DATA_DIR,
                                    pbp_path = file.path(cache_dir, sprintf("nba_pbp_%d.rds", season)),
                                    now = Sys.time()) {
  set.seed(TSD_SEED)
  if (!file.exists(pbp_path)) stop("build_team_shot_defence: missing current-season play-by-play ", pbp_path)
  meth_path <- file.path(data_dir, "leader_methodology.json")
  if (!file.exists(meth_path)) stop("build_team_shot_defence: missing ", meth_path)
  defensive <- jsonlite::fromJSON(meth_path, simplifyVector = FALSE)$defensive
  if (is.null(defensive)) stop("build_team_shot_defence: leader_methodology.json has no `defensive` block (RS-1)")

  pbp <- as.data.frame(readRDS(pbp_path))
  shots <- tsd_opponent_shots(pbp)
  if (!nrow(shots)) stop("build_team_shot_defence: no field-goal attempts in ", pbp_path)
  xw <- NBA_TEAM_CROSSWALK
  shots$defense <- xw$team[match(shots$defense_team_id, xw$espn_id)]
  if (anyNA(shots$defense)) stop("build_team_shot_defence: ESPN team ids not in NBA_TEAM_CROSSWALK: ",
                                 paste(unique(shots$defense_team_id[is.na(shots$defense)]), collapse = ", "))
  shots$defense_team_id <- shots$defense
  counts <- tsd_team_counts(shots)
  league <- tsd_league(shots)
  built <- tsd_build(counts, league, defensive)
  tiers <- tsd_tier_counts(built)
  test <- tsd_hypothesis_test(built, counts$team_id)

  through <- as.character(max(as.Date(shots$game_date)))
  generated_at <- format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  season_lbl <- season_label(season)
  out_dir <- file.path(data_dir, "team_shot_defence")
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

  scatter <- list(); team_rows <- list(); written <- character(0)
  for (i in seq_len(nrow(counts))) {
    tm <- counts$team_id[i]
    zones <- lapply(TSD_ZONES, function(z) list(
      zone = z, label = unname(TSD_ZONE_LABELS[z]),
      opponent_attempts = as.integer(counts[[paste0("att_", z)]][i]),
      opponent_made = as.integer(counts[[paste0("made_", z)]][i]),
      share = built$per_zone[[z]]$share[[i]],
      contest = built$per_zone[[z]]$contest[[i]]))
    payload <- list(
      schema_version = "1.0", sport = "nba", issue = "front-office#337", level = "team",
      team = tm, season = season_lbl, through_date = through, generated_at = generated_at,
      games = as.integer(counts$games[i]),
      opponent_shots = as.integer(counts$att_all[i]),
      sample_unit = "opponent shots faced",
      label = "against this defense",
      zones = zones,
      three_point_combined = built$three[[i]],
      caveats = TSD_CAVEATS)
    f <- paste0(tolower(tm), ".json")
    .tsd_write(payload, file.path(out_dir, f))
    written <- c(written, f)
    scatter[[i]] <- list(team = tm, opponent_shots = as.integer(counts$att_all[i]),
      rim = list(value = built$per_zone$rim$share[[i]]$value, tier = built$per_zone$rim$share[[i]]$tier),
      three = list(value = built$three[[i]]$value, tier = built$three[[i]]$tier),
      mid_range = list(value = built$per_zone$mid_range$share[[i]]$value,
                       tier = built$per_zone$mid_range$share[[i]]$tier))
    team_rows[[i]] <- list(team = tm, file = f, games = as.integer(counts$games[i]),
                           opponent_shots = as.integer(counts$att_all[i]))
  }
  stale <- setdiff(list.files(out_dir, pattern = "^[a-z]{3}\\.json$"), written)
  if (length(stale)) file.remove(file.path(out_dir, stale))

  mins <- lapply(stats::setNames(TSD_ZONES, TSD_ZONES), function(z) list(
    share = built$minimums[[paste0("det_team_", z)]][c("early_read", "ranked")],
    contest = built$minimums[[paste0("con_team_", z)]][c("early_read", "ranked")]))
  index <- list(
    schema_version = "1.0", sport = "nba", issue = "front-office#337", level = "team",
    season = season_lbl, through_date = through, generated_at = generated_at,
    source = sprintf("ESPN play-by-play via hoopR (cache/nba_pbp_%d.rds), regular season, field-goal attempts", season),
    total_opponent_shots = nrow(shots),
    sample_unit = "opponent shots faced",
    label = "against this defense",
    league = lapply(league, function(l) list(attempts = as.integer(l$attempts), made = as.integer(l$made),
                                             share = .tsd_r(l$share), accuracy = .tsd_r(l$accuracy))),
    zones = lapply(TSD_ZONES, function(z) list(zone = z, label = unname(TSD_ZONE_LABELS[z]))),
    method = list(
      zone_definitions = defensive$zone_definitions,
      zone_source = "R/defensive_onoff.R classify_shot_zone (RS-1 zones); ESPN raw coordinates converted to NBA Stats legacy coordinates",
      shrinkage = sprintf("Empirical Bayes toward the league rate with %d pseudo-shots, the shot-charts rule (web/lib/shotChartUtils.ts computeZoneMetrics)", TSD_EB_PRIOR_WEIGHT),
      eb_prior_weight = TSD_EB_PRIOR_WEIGHT,
      interval = "Central 95% of the matching beta posterior, minus the league rate (the league rate is treated as known)",
      percentile = "Among ranked defenses only: share of the others with a smaller value (100 = opponents took the largest share of their shots here, or shot best here)",
      z_league = "Within ranked defenses: (value - mean) / standard deviation",
      bars = list(ranked = 0.7, early_read = 0.5),
      tier_rule = "Owner rule (2026-12-09): ranked at or above RS-1's 0.7 minimum, early read (grayed, unranked, with count) at or above its 0.5 minimum, otherwise hidden; values below the early-read minimum are not published; a held number (see holds) is hidden whatever its sample",
      minimums_source = "leader_methodology.json defensive.recommended_minimums (RS-1, front-office#335), unit opponent shots faced",
      minimums_status = built$minimums$det_team_rim$status,
      minimums = mins,
      rs1_data_note = "RS-1 measured these minimums on NBA Stats shots (2016-17 to 2025-26); this chart uses ESPN play-by-play shots with the same zone rules.",
      three_point_combined_tier = "proposed: lower of the corner 3 and above-the-break 3 tiers (RS-1 has no combined minimum)"),
    holds = unlist(lapply(names(TSD_HOLDS), function(kind) lapply(names(TSD_HOLDS[[kind]]), function(z)
      list(measure = kind, zone = z, reason = TSD_HOLDS[[kind]][[z]], issue = TSD_HOLD_ISSUE))), recursive = FALSE),
    tier_counts = tiers,
    teams = team_rows,
    scatter = scatter,
    hypothesis_test = test,
    caveats = TSD_CAVEATS,
    proposed = list(
      "Minimums are RS-1's recommendations, pending owner confirmation.",
      "Tier of the combined 3-point share (scatter y axis): lower of the two 3-point zones' tiers.",
      "Percentile direction: 100 = the largest share (or best accuracy) against this defense; no zone is called good or bad.",
      "RS-1 minimums (NBA Stats shots) applied to ESPN play-by-play shots with the same zone rules."))
  .tsd_write(index, file.path(out_dir, "index.json"))
  cat(sprintf(">>> [TEAM SHOT DEFENSE] %d defenses, %d opponent shots through %s -> %s\n",
              nrow(counts), nrow(shots), through, out_dir))
  invisible(list(index = index, counts = counts, built = built, out_dir = out_dir))
}

if (!nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN"))) {
  build_team_shot_defence()
}
