# ==============================================================================
# R/players_hub_standard_scores.R - ZS-1 percentile and z-score fields on the
# MLB Players hub files other than the leader cards (kailot-harris/front-office#385;
# spec front-office#344 docs/zscore-convention.md 3.1-3.6, section 8 and the two
# later owner decisions; inventory docs/zscore-inventory/mlb.md, Players)
#
# Needs R/standard_scores.R sourced first. Pure functions plus three file
# writers that add the new keys to a written file in place (text insertion, so
# every existing byte stays as it was). The builders call the writers right
# after they write the file (tools/export_web_data.R,
# mlb_clutch_leverage_engine.R, tools/export_player_spatial_maps.R), and
# tools/attach_players_hub_standard_scores.R runs them on the published files
# without rerunning any model. Tested by
# tests/testthat/test-players-hub-standard-scores.R.
#
# Peer groups everywhere are the leader cards' groups (owner decision 6):
# batters IF / OF / C_DH from the listed primary position, pitchers SP / RP from
# appearances started (50%+ starts = SP), both read from player_leaders.json
# `season_totals`, matched on the MLBAM id. The projection file's own
# `player_type` / `position` (B, SP, RP) is coarser and is not used for peers.
#
# 1. Projections (projections_season_players.json, M-019 to M-033). Ranked,
#    labelled projected (owner decision 2026-12-09): percentile and z within
#    the league and within the position group, no split-half gate, block entry
#    `basis: projection`. Fields are named per meaning (owner decision 20):
#    each row gains the value under its meaning (proj_woba = stat1_pooled for a
#    batter, ...), then <key>_percentile_league, _z_league,
#    _percentile_position, _z_position; plus `position_group`. Batter and
#    pitcher stats have separate keys because they have separate peer pools.
#    The block sits in the sidecar projections_season_players.standard_scores.json
#    (the published file is a top-level array). `primary_zscore`,
#    `secondary_zscore`, `counting_zscore`, `composite_zscore` and `is_outlier`
#    are not touched (decision 10).
# 2. Clutch (clutch_leverage_metrics.json, M-059, M-063, M-064). No split-half
#    curve exists for any clutch stat, so every one is `pending_335` and its
#    fields are null. M-059's fields hold wOBA for batters and wOBA against for
#    pitchers, so they get one stat per meaning (baseWoba / baseWobaAgainst,
#    highLeverageWoba / highLeverageWobaAgainst, and the change,
#    highLeverageWobaChange / highLeverageWobaAgainstChange). Fireman index,
#    shutdowns, meltdowns (decision 17) and the
#    outside provider's clutchScore / wpaTotal / highLiWpa (decision 18) are
#    left alone. strandRatePct would be ranked only on rows computed from
#    inherited runners (inheritedRunners > 0).
# 3. Spatial (spatial/B_<id>.json and P_<id>.json, M-067 to M-071). No curve:
#    every stat is `pending_335`, fields null, one block per file.
# ==============================================================================

PHSS_SUFFIXES <- c("percentile_league", "z_league", "percentile_position", "z_position")
PHSS_CAMEL    <- c(PercentileLeague = "percentile_league", ZLeague = "z_league",
                   PercentilePosition = "percentile_position", ZPosition = "z_position")
PHSS_SKEW_TRANSFORM <- "normal_score"

`%phss_or%` <- function(a, b) if (is.null(a)) b else a

# ---- Peer groups from the leader cards ---------------------------------------

# Listed primary position -> IF / OF / C_DH (build_player_leaders.R
# pl_batter_position_group, same rule).
phss_batter_group <- function(pos) {
  p <- toupper(trimws(as.character(pos)))
  out <- rep(NA_character_, length(p))
  out[p %in% c("1B", "2B", "3B", "SS", "IF")] <- "IF"
  out[p %in% c("LF", "CF", "RF", "OF")]       <- "OF"
  out[p %in% c("C", "DH")]                    <- "C_DH"
  out
}

# Appearances started -> SP / RP (build_player_leaders.R pl_pitcher_role_group).
phss_pitcher_group <- function(gs, app) {
  gs <- as.numeric(gs); app <- as.numeric(app)
  out <- rep(NA_character_, length(app))
  ok <- !is.na(app) & app > 0 & !is.na(gs)
  out[ok & (gs / app >= 0.5)] <- "SP"
  out[ok & (gs / app <  0.5)] <- "RP"
  out
}

# data.frame(mlbam_id, player_type ("Batter" / "Pitcher"), position_group) from
# a parsed player_leaders.json (either jsonlite simplification).
phss_group_map <- function(leaders) {
  st <- leaders$season_totals
  if (is.null(st)) stop("phss_group_map(): player_leaders.json has no season_totals")
  col <- function(tbl, f) {
    v <- tbl[[f]]
    if (is.null(v)) return(character(0))
    vapply(v, function(e) if (is.null(e)) NA_character_ else as.character(e), character(1))
  }
  b <- st$batters; p <- st$pitchers
  bat <- data.frame(mlbam_id = col(b, "player_id"), player_type = "Batter",
                    position_group = phss_batter_group(col(b, "position")),
                    stringsAsFactors = FALSE)
  pit <- data.frame(mlbam_id = col(p, "player_id"), player_type = "Pitcher",
                    position_group = phss_pitcher_group(col(p, "gs"), col(p, "app")),
                    stringsAsFactors = FALSE)
  rbind(bat, pit)
}

# Position group per row: matched on MLBAM id and player type; NA when the
# player is not in the leader cards' season totals.
phss_lookup_group <- function(mlbam_id, player_type, map) {
  map$position_group[match(paste(player_type, mlbam_id), paste(map$player_type, map$mlbam_id))]
}

# ---- 1. Projections ----------------------------------------------------------

phss_proj_spec <- function(key, type, column, z_type, lower, unit, positions,
                           pct_scale = 1, label) {
  list(key = key, type = type, column = column, z_type = z_type, lower = lower,
       unit = unit, positions = positions, pct_scale = pct_scale, label = label)
}

# Inventory rows M-019 to M-033 (k_pct_pooled / bb_pct_pooled are 0-100).
PHSS_PROJ_STATS <- list(
  phss_proj_spec("proj_woba", "Batter", "stat1_pooled", "plain", FALSE, "projected PA", SS_MLB_BATTER_POSITIONS, label = "projected wOBA (pooled)"),
  phss_proj_spec("proj_iso",  "Batter", "stat2_pooled", "plain", FALSE, "projected PA", SS_MLB_BATTER_POSITIONS, label = "projected ISO (pooled)"),
  phss_proj_spec("proj_obp",  "Batter", "stat3_val",    "plain", FALSE, "projected PA", SS_MLB_BATTER_POSITIONS, label = "projected OBP"),
  phss_proj_spec("proj_hr",   "Batter", "count1_val",   "sqrt",  FALSE, "projected PA", SS_MLB_BATTER_POSITIONS, label = "projected home runs"),
  phss_proj_spec("proj_bb",   "Batter", "count2_val",   "sqrt",  FALSE, "projected PA", SS_MLB_BATTER_POSITIONS, label = "projected walks"),
  phss_proj_spec("proj_so",   "Batter", "count3_val",   "sqrt",  TRUE,  "projected PA", SS_MLB_BATTER_POSITIONS, label = "projected strikeouts"),
  phss_proj_spec("proj_k_pct",  "Batter", "k_pct_pooled",  "logit", TRUE,  "projected PA", SS_MLB_BATTER_POSITIONS, pct_scale = 100, label = "projected strikeout rate (pooled)"),
  phss_proj_spec("proj_bb_pct", "Batter", "bb_pct_pooled", "logit", FALSE, "projected PA", SS_MLB_BATTER_POSITIONS, pct_scale = 100, label = "projected walk rate (pooled)"),
  phss_proj_spec("proj_xfip", "Pitcher", "stat1_pooled", "plain",        TRUE,  "projected outs", SS_MLB_PITCHER_POSITIONS, label = "projected xFIP (pooled)"),
  phss_proj_spec("proj_era",  "Pitcher", "stat2_pooled", "normal_score", TRUE,  "projected outs", SS_MLB_PITCHER_POSITIONS, label = "projected ERA"),
  phss_proj_spec("proj_rgs",  "Pitcher", "stat3_val",    "plain",        FALSE, "projected outs", "SP", label = "rotation game score (rGS)"),
  phss_proj_spec("proj_pitcher_so", "Pitcher", "count1_val", "sqrt",  FALSE, "projected outs", SS_MLB_PITCHER_POSITIONS, label = "projected strikeouts"),
  phss_proj_spec("proj_pitcher_bb", "Pitcher", "count2_val", "sqrt",  TRUE,  "projected outs", SS_MLB_PITCHER_POSITIONS, label = "projected walks"),
  phss_proj_spec("proj_k_per_9",    "Pitcher", "count3_val", "plain", FALSE, "projected outs", SS_MLB_PITCHER_POSITIONS, label = "projected strikeouts per nine innings"),
  phss_proj_spec("proj_pitcher_k_pct",  "Pitcher", "k_pct_pooled",  "logit", FALSE, "projected outs", SS_MLB_PITCHER_POSITIONS, pct_scale = 100, label = "projected strikeout rate (pooled)"),
  phss_proj_spec("proj_pitcher_bb_pct", "Pitcher", "bb_pct_pooled", "logit", TRUE,  "projected outs", SS_MLB_PITCHER_POSITIONS, pct_scale = 100, label = "projected walk rate (pooled)")
)
names(PHSS_PROJ_STATS) <- vapply(PHSS_PROJ_STATS, `[[`, character(1), "key")

# Empirical-logit n for a projected rate: projected PA for batters
# (proj_workload), projected outs (3 x projected IP) for pitchers; the file
# publishes no projected batters faced.
phss_proj_attempts <- function(rows, type) {
  w <- as.numeric(rows$proj_workload)
  if (identical(type, "Pitcher")) round(3 * w) else w
}

# New keys of one row type, in the order they are written.
phss_proj_new_keys <- function(type) {
  specs <- Filter(function(s) s$type == type, PHSS_PROJ_STATS)
  c("position_group", unlist(lapply(specs, function(s) c(s$key, paste(s$key, PHSS_SUFFIXES, sep = "_"))),
                             use.names = FALSE))
}

# Scores for every projection stat.
#   rows   data.frame with mlbam_id, player_type, proj_workload and the source
#          columns (stat1_pooled, ...)
#   groups phss_group_map() of the leader cards
# Returns list(fields = named list of per-row vectors (NA off the stat's player
# type), position_group = per-row group, block = list(standard_scores = ...)).
projection_standard_scores <- function(rows, groups, season,
                                       min_group = SS_MIN_GROUP) {
  need <- c("mlbam_id", "player_type", "proj_workload",
            unique(vapply(PHSS_PROJ_STATS, `[[`, character(1), "column")))
  miss <- setdiff(need, names(rows))
  if (length(miss)) stop("projection_standard_scores(): missing column(s) ", paste(miss, collapse = ", "))
  n <- nrow(rows)
  type <- as.character(rows$player_type)
  pg <- phss_lookup_group(as.character(rows$mlbam_id), type, groups)
  fields <- list()
  stats <- list()
  for (s in PHSS_PROJ_STATS) {
    in_type <- type == s$type
    raw <- suppressWarnings(as.numeric(rows[[s$column]]))
    raw[!in_type] <- NA_real_
    pos <- pg
    pos[!in_type | !(pos %in% s$positions)] <- NA_character_
    # A stat for one position only (rGS: starters) ranks only that group.
    if (length(s$positions) == 1L) raw[is.na(pos)] <- NA_real_
    x <- raw / s$pct_scale
    declared <- s$z_type
    if (declared == "logit" && any(!is.na(x) & (x < 0 | x > 1))) declared <- "normal_score"
    # No split-half gate: every row of the type with a value is in the pool.
    res <- standard_scores(x, position = pos, sample = rep(0, n), sample_minimum = 0,
                           declared = declared, skew_transform = PHSS_SKEW_TRANSFORM,
                           attempts = if (declared == "logit") phss_proj_attempts(rows, s$type) else NULL,
                           positions = s$positions, min_group = min_group)
    fields[[s$key]] <- raw
    for (sfx in PHSS_SUFFIXES) fields[[paste(s$key, sfx, sep = "_")]] <- res$scores[[sfx]]
    meta <- standard_score_stat_meta(
      z_type = res$z_type$z_type, lower_is_better = s$lower,
      peer_groups = res$peer_groups, sample_unit = s$unit, minimums = NULL)
    # Owner decision 2026-12-09: ranked, labelled projected, no split-half
    # minimum or agreement.
    meta$sample_minimum <- NA_real_
    meta$split_half_agreement <- NA_real_
    meta$status <- "ranked"
    meta$basis <- "projection"
    stats[[s$key]] <- meta
  }
  list(fields = fields, position_group = pg,
       block = build_standard_scores_block(as.character(season), stats))
}

# The new keys for row i as a named list (only its own type's stats), NA kept.
phss_proj_row_fields <- function(res, i, type) {
  keys <- phss_proj_new_keys(type)
  out <- list(position_group = res$position_group[i])
  for (k in keys[-1]) out[[k]] <- res$fields[[k]][i]
  out
}

# ---- 2. Clutch ---------------------------------------------------------------

phss_clutch_spec <- function(key, path, z_type, lower, unit, types, positions) {
  list(key = key, path = path, z_type = z_type, lower = lower, unit = unit,
       types = types, positions = positions)
}

# M-059, M-063, M-064. Nested values get flat stat names (parent + child).
PHSS_CLUTCH_STATS <- list(
  # M-059 holds wOBA for batters and wOBA against for pitchers in the same
  # fields, so each meaning gets its own stat (decision 20) and direction.
  phss_clutch_spec("baseWoba",             "baseMetricVal",   "plain", FALSE, "pa",  "Batter",  SS_MLB_BATTER_POSITIONS),
  phss_clutch_spec("highLeverageWoba",     "clutchMetricVal", "plain", FALSE, "high_leverage_pa", "Batter",  SS_MLB_BATTER_POSITIONS),
  phss_clutch_spec("highLeverageWobaChange", "deltaClutch",     "plain", FALSE, "high_leverage_pa", "Batter",  SS_MLB_BATTER_POSITIONS),
  phss_clutch_spec("baseWobaAgainst",             "baseMetricVal",   "plain", TRUE, "bf", "Pitcher", SS_MLB_PITCHER_POSITIONS),
  phss_clutch_spec("highLeverageWobaAgainst",     "clutchMetricVal", "plain", TRUE, "high_leverage_bf", "Pitcher", SS_MLB_PITCHER_POSITIONS),
  phss_clutch_spec("highLeverageWobaAgainstChange", "deltaClutch",     "plain", TRUE, "high_leverage_bf", "Pitcher", SS_MLB_PITCHER_POSITIONS),
  phss_clutch_spec("rispSplitAvg",  c("rispSplit", "avg"),  "logit", FALSE, "risp_pa", "Batter", SS_MLB_BATTER_POSITIONS),
  phss_clutch_spec("rispSplitObp",  c("rispSplit", "obp"),  "logit", FALSE, "risp_pa", "Batter", SS_MLB_BATTER_POSITIONS),
  phss_clutch_spec("rispSplitSlg",  c("rispSplit", "slg"),  "plain", FALSE, "risp_pa", "Batter", SS_MLB_BATTER_POSITIONS),
  phss_clutch_spec("rispSplitWoba", c("rispSplit", "wOBA"), "plain", FALSE, "risp_pa", "Batter", SS_MLB_BATTER_POSITIONS),
  phss_clutch_spec("rispSplitOps",  c("rispSplit", "ops"),  "plain", FALSE, "risp_pa", "Batter", SS_MLB_BATTER_POSITIONS),
  phss_clutch_spec("firemanStatsStrandRatePct", c("firemanStats", "strandRatePct"), "logit", FALSE,
                   "inherited_runners", "Pitcher", "RP")
)
names(PHSS_CLUTCH_STATS) <- vapply(PHSS_CLUTCH_STATS, `[[`, character(1), "key")

phss_get <- function(x, path) {
  for (p in path) {
    if (!is.list(x) || is.null(x[[p]])) return(NULL)
    x <- x[[p]]
  }
  x
}

# Does a clutch profile carry the stat? Its player type is listed and the value
# exists. strandRatePct also needs inherited runners (decision 17: the
# fallback rate is a formula, not an observed stat).
phss_clutch_applies <- function(profile, spec) {
  if (!isTRUE(profile$playerType %in% spec$types)) return(FALSE)
  v <- phss_get(profile, spec$path)
  if (is.null(v)) return(FALSE)
  if (spec$key == "firemanStatsStrandRatePct") {
    ir <- phss_get(profile, c("firemanStats", "inheritedRunners"))
    return(!is.null(ir) && is.numeric(ir) && ir > 0)
  }
  TRUE
}

# No clutch curve exists (front-office#335): every stat pending_335, every
# field null. Returns list(fields = list per profile (named list of new keys,
# empty when none apply), block).
clutch_standard_scores <- function(profiles, season) {
  stats <- list()
  for (s in PHSS_CLUTCH_STATS) {
    stats[[s$key]] <- standard_score_stat_meta(
      z_type = s$z_type, lower_is_better = s$lower,
      peer_groups = list(league = 0L, position = setNames(as.list(rep(0L, length(s$positions))), s$positions)),
      sample_unit = s$unit, minimums = NULL)
  }
  fields <- lapply(profiles, function(p) {
    out <- list()
    for (s in PHSS_CLUTCH_STATS) {
      if (!phss_clutch_applies(p, s)) next
      for (nm in names(PHSS_CAMEL)) out[[paste0(s$key, nm)]] <- NA_real_
    }
    out
  })
  list(fields = fields, block = build_standard_scores_block(as.character(season), stats))
}

# ---- 3. Spatial --------------------------------------------------------------

PHSS_SPATIAL_BATTER <- list(
  summary = c(avg_ev = "plain", max_ev = "plain", avg_dist = "plain", max_dist = "plain",
              avg_la = "plain", hard_hit_pct = "logit"))
PHSS_SPATIAL_PITCHER <- list(
  summary = c(avg_velo = "plain", max_velo = "plain", strike_pct = "logit", zone_pct = "logit",
              whiff_pct = "logit", called_strike_pct = "logit"),
  # Per pitch type (peer group: pitchers throwing that pitch type). avg_velo
  # and whiff_pct share the summary's block entry.
  arsenal = c(avg_velo = "plain", avg_hb = "plain", avg_ivb = "plain", whiff_pct = "logit"))

# Block for one spatial file: pending_335 for each stat of the player's type.
spatial_standard_scores_block <- function(player_type, season) {
  if (identical(player_type, "Batter")) {
    types <- PHSS_SPATIAL_BATTER$summary
    unit <- c(avg_ev = "batted_balls", max_ev = "batted_balls", avg_dist = "batted_balls",
              max_dist = "batted_balls", avg_la = "batted_balls", hard_hit_pct = "batted_balls")
    positions <- SS_MLB_BATTER_POSITIONS
  } else {
    types <- c(PHSS_SPATIAL_PITCHER$summary,
               PHSS_SPATIAL_PITCHER$arsenal[setdiff(names(PHSS_SPATIAL_PITCHER$arsenal),
                                                    names(PHSS_SPATIAL_PITCHER$summary))])
    unit <- setNames(rep("pitches", length(types)), names(types))
    unit["whiff_pct"] <- "swings"
    positions <- SS_MLB_PITCHER_POSITIONS
  }
  stats <- list()
  for (k in names(types)) {
    stats[[k]] <- standard_score_stat_meta(
      z_type = types[[k]], lower_is_better = FALSE,
      peer_groups = list(league = 0L, position = setNames(as.list(rep(0L, length(positions))), positions)),
      sample_unit = unit[[k]], minimums = NULL)
  }
  build_standard_scores_block(as.character(season), stats)
}

# ---- Writers for already-published files ---------------------------------------
# The published files were written by jsonlite with settings that do not
# survive a parse / rewrite byte for byte (-0, inline string arrays), so the
# attach script inserts the new keys into the text instead of rewriting the
# whole file. Every writer re-parses its output and checks that removing the
# new keys gives back the original document.

# JSON text of one value as jsonlite writes it (NA -> null).
phss_json_value <- function(v) {
  as.character(jsonlite::toJSON(v, auto_unbox = TRUE, na = "null", null = "null", digits = NA))
}

# `"key": value` lines (pretty) or `"key":value` pieces (minified).
phss_kv <- function(fields, pretty = TRUE) {
  vapply(names(fields), function(k) {
    sprintf(if (pretty) "\"%s\": %s" else "\"%s\":%s", k, phss_json_value(fields[[k]]))
  }, character(1), USE.NAMES = FALSE)
}

# Pretty block text indented to sit at `indent` spaces as a member of an object.
phss_block_lines <- function(block, indent) {
  txt <- strsplit(as.character(jsonlite::toJSON(block$standard_scores, auto_unbox = TRUE,
                                                pretty = TRUE, na = "null", null = "null",
                                                digits = NA)), "\n", fixed = TRUE)[[1]]
  pad <- strrep(" ", indent)
  txt[1] <- sprintf("%s\"standard_scores\": %s", pad, txt[1])
  if (length(txt) > 1) txt[-1] <- paste0(pad, txt[-1])
  txt
}

# Insert `fields[[i]]` (named lists) at the end of the i-th object of a pretty
# array whose objects open with `<indent>{` and close with `<indent>}` or
# `<indent>},`, between lines `from` and `to`. Objects with no fields are left
# as they are.
phss_insert_into_objects <- function(lines, fields, indent, from = 1L, to = length(lines)) {
  pad <- strrep(" ", indent)
  close_re <- sprintf("^%s\\},?$", pad)
  open_re <- sprintf("^%s\\{$", pad)
  idx <- seq.int(from, to)
  opens <- idx[grepl(open_re, lines[idx])]
  closes <- idx[grepl(close_re, lines[idx])]
  if (length(opens) != length(fields) || length(closes) != length(fields)) {
    stop(sprintf("phss_insert_into_objects(): %d objects opened, %d closed, %d expected",
                 length(opens), length(closes), length(fields)))
  }
  inner <- strrep(" ", indent + 2L)
  out <- character(0); prev <- 0L
  for (i in seq_along(closes)) {
    c_at <- closes[i]
    add <- fields[[i]]
    out <- c(out, if (c_at - 1L > prev) lines[(prev + 1L):(c_at - 1L)] else character(0))
    if (length(add)) {
      last <- length(out)
      out[last] <- paste0(out[last], ",")
      kv <- paste0(inner, phss_kv(add, pretty = TRUE))
      kv[-length(kv)] <- paste0(kv[-length(kv)], ",")
      out <- c(out, kv)
    }
    out <- c(out, lines[c_at])
    prev <- c_at
  }
  if (prev < length(lines)) out <- c(out, lines[(prev + 1L):length(lines)])
  out
}

# Remove `keys` (and the standard_scores block) from a parsed document, for the
# strip-and-compare check.
phss_strip <- function(x, keys) {
  if (!is.list(x)) return(x)
  if (!is.null(names(x))) x <- x[setdiff(names(x), c(keys, "standard_scores"))]
  lapply(x, phss_strip, keys = keys)
}

phss_read_text <- function(path) {
  txt <- readChar(path, file.info(path)$size, useBytes = TRUE)
  Encoding(txt) <- "UTF-8"
  txt
}

phss_write_text <- function(txt, path) {
  con <- file(path, open = "wb")
  on.exit(close(con))
  writeBin(charToRaw(enc2utf8(txt)), con)
  invisible(path)
}

# Check that the new text parses and that removing `keys` gives back `old`.
phss_check_text <- function(new_txt, old, keys, where) {
  new_doc <- jsonlite::fromJSON(new_txt, simplifyVector = FALSE)
  if (!identical(phss_strip(new_doc, keys), phss_strip(old, keys))) {
    stop(where, ": the new keys are not the only change; nothing written", call. = FALSE)
  }
  invisible(new_doc)
}

# Text of a file split into lines, with its line ending and whether it ends
# with one.
phss_lines <- function(txt) {
  eol <- if (grepl("\r\n", txt, fixed = TRUE)) "\r\n" else "\n"
  list(lines = strsplit(txt, eol, fixed = TRUE)[[1]], eol = eol,
       trailing = endsWith(txt, eol))
}
phss_join <- function(sp, lines) {
  paste0(paste(lines, collapse = sp$eol), if (sp$trailing) sp$eol else "")
}

# Line range of a pretty array member `"name": [` at `indent` spaces.
phss_array_range <- function(lines, name, indent) {
  pad <- strrep(" ", indent)
  open <- which(lines == sprintf("%s\"%s\": [", pad, name))
  if (length(open) != 1L) stop(sprintf("cannot find a single \"%s\" array", name))
  close <- which(seq_along(lines) > open & grepl(sprintf("^%s\\],?$", pad), lines))[1]
  if (is.na(close)) stop(sprintf("cannot find the end of \"%s\"", name))
  c(open + 1L, close - 1L)
}

phss_block_json <- function(block) {
  paste0(as.character(jsonlite::toJSON(block, auto_unbox = TRUE, pretty = TRUE, na = "null",
                                       null = "null", digits = NA)), "\n")
}

phss_season <- function(leaders, fallback = NULL) {
  s <- leaders$season %phss_or% fallback
  if (is.null(s)) stop("no season")
  as.character(s)
}

# Season label for the blocks: player_leaders.json's season in `data_dir`, else
# `fallback`.
phss_data_season <- function(data_dir, fallback) {
  f <- file.path(data_dir, "player_leaders.json")
  s <- if (file.exists(f)) tryCatch(jsonlite::fromJSON(f, simplifyVector = FALSE)$season,
                                    error = function(e) NULL) else NULL
  as.character(s %phss_or% fallback)
}

# ---- 1. Projections file ------------------------------------------------------

# Adds the projection fields to `path` (a top-level array of player rows, or an
# object whose `players` member is that array) and writes the block to the
# sidecar. Peer groups come from the leader cards at `leaders_path`. A file
# that already carries the fields is left alone. Returns the block, invisibly.
attach_projection_standard_scores_file <- function(path, leaders_path,
                                                   sidecar = sub("\\.json$", ".standard_scores.json", path)) {
  txt <- phss_read_text(path)
  doc <- jsonlite::fromJSON(txt, simplifyVector = FALSE)
  is_array <- is.null(names(doc))
  rows <- if (is_array) doc else doc$players
  if (!length(rows)) stop(path, ": no player rows")
  leaders <- jsonlite::fromJSON(leaders_path, simplifyVector = FALSE)
  cols <- c("mlbam_id", "player_type", "proj_workload",
            unique(vapply(PHSS_PROJ_STATS, `[[`, character(1), "column")))
  df <- as.data.frame(lapply(setNames(cols, cols), function(cn) {
    v <- lapply(rows, function(r) r[[cn]] %phss_or% NA)
    if (cn %in% c("mlbam_id", "player_type")) vapply(v, function(e) as.character(e), character(1))
    else vapply(v, function(e) suppressWarnings(as.numeric(e)), numeric(1))
  }), stringsAsFactors = FALSE)
  res <- projection_standard_scores(df, phss_group_map(leaders), phss_season(leaders, doc$season))
  keys <- unique(c(phss_proj_new_keys("Batter"), phss_proj_new_keys("Pitcher")))
  if (!all(vapply(rows, function(r) "position_group" %in% names(r), logical(1)))) {
    fields <- lapply(seq_along(rows), function(i) phss_proj_row_fields(res, i, df$player_type[i]))
    sp <- phss_lines(txt)
    rng <- if (is_array) c(2L, length(sp$lines) - 1L) else phss_array_range(sp$lines, "players", 2L)
    lines <- phss_insert_into_objects(sp$lines, fields, if (is_array) 2L else 4L, rng[1], rng[2])
    new_txt <- phss_join(sp, lines)
    phss_check_text(new_txt, doc, keys, path)
    phss_write_text(new_txt, path)
  }
  phss_write_text(phss_block_json(res$block), sidecar)
  invisible(res$block)
}

# ---- 2. Clutch file -----------------------------------------------------------

attach_clutch_standard_scores_file <- function(path, season) {
  txt <- phss_read_text(path)
  doc <- jsonlite::fromJSON(txt, simplifyVector = FALSE)
  if (!is.null(doc$standard_scores)) return(invisible(list(standard_scores = doc$standard_scores)))
  res <- clutch_standard_scores(doc$profiles, season)
  keys <- unlist(lapply(names(PHSS_CLUTCH_STATS), function(k) paste0(k, names(PHSS_CAMEL))))
  sp <- phss_lines(txt)
  rng <- phss_array_range(sp$lines, "profiles", 2L)
  lines <- phss_insert_into_objects(sp$lines, res$fields, 4L, rng[1], rng[2])
  at <- rng[1] - 1L
  blk <- phss_block_lines(res$block, 2L)
  blk[length(blk)] <- paste0(blk[length(blk)], ",")
  lines <- c(lines[seq_len(at - 1L)], blk, lines[at:length(lines)])
  new_txt <- phss_join(sp, lines)
  phss_check_text(new_txt, doc, keys, path)
  phss_write_text(new_txt, path)
  invisible(res$block)
}

# ---- 3. Spatial files ----------------------------------------------------------

# Minified `,"k":null,...` text for a set of stat keys.
phss_null_kv <- function(keys) {
  f <- list()
  for (k in keys) for (sfx in PHSS_SUFFIXES) f[[paste(k, sfx, sep = "_")]] <- NA_real_
  paste0(",", paste(phss_kv(f, pretty = FALSE), collapse = ","))
}

# One per-player spatial file (minified; the summary object is its last
# member). Adds null fields to the summary (and to each arsenal pitch) and the
# block as the last member. A file that already has a block is left alone.
attach_spatial_standard_scores_file <- function(path, season) {
  txt <- phss_read_text(path)
  doc <- jsonlite::fromJSON(txt, simplifyVector = FALSE)
  if (!is.null(doc$standard_scores)) return(invisible(FALSE))
  type <- doc$player_type
  member <- if (identical(type, "Batter")) "batter_summary" else "pitcher_summary"
  if (!identical(utils::tail(names(doc), 1), member)) stop(path, ": ", member, " is not the last member")
  stat_keys <- if (identical(type, "Batter")) names(PHSS_SPATIAL_BATTER$summary) else names(PHSS_SPATIAL_PITCHER$summary)
  arsenal_keys <- names(PHSS_SPATIAL_PITCHER$arsenal)
  tag <- sprintf(",\"%s\":", member)
  at <- gregexpr(tag, txt, fixed = TRUE)[[1]]
  at <- at[length(at)]
  if (at < 1 || !endsWith(txt, "}")) stop(path, ": unexpected layout")
  head_txt <- substr(txt, 1L, at + nchar(tag) - 1L)
  summary <- substr(txt, at + nchar(tag), nchar(txt) - 1L)   # drop the file's closing brace
  if (is.list(doc[[member]])) {
    if (!endsWith(summary, "}")) stop(path, ": summary is not an object")
    if (!identical(type, "Batter") && grepl("\"arsenal\":[", summary, fixed = TRUE)) {
      a0 <- regexpr("\"arsenal\":[", summary, fixed = TRUE)
      a_start <- a0 + attr(a0, "match.length")
      a_end <- a_start + regexpr("]", substr(summary, a_start, nchar(summary)), fixed = TRUE) - 1L
      arsenal <- substr(summary, a_start, a_end - 1L)
      if (grepl("[{]", gsub("^\\{|\\},\\{|\\}$", "", arsenal))) stop(path, ": nested arsenal objects")
      arsenal <- gsub("}", paste0(phss_null_kv(arsenal_keys), "}"), arsenal, fixed = TRUE)
      summary <- paste0(substr(summary, 1L, a_start - 1L), arsenal,
                        substr(summary, a_end, nchar(summary)))
    }
    summary <- paste0(substr(summary, 1L, nchar(summary) - 1L), phss_null_kv(stat_keys), "}")
  }
  block <- as.character(jsonlite::toJSON(spatial_standard_scores_block(type, season)$standard_scores,
                                         auto_unbox = TRUE, na = "null", null = "null", digits = NA))
  new_txt <- paste0(head_txt, summary, ",\"standard_scores\":", block, "}")
  keys <- c(paste(rep(unique(c(stat_keys, arsenal_keys)), each = 4), PHSS_SUFFIXES, sep = "_"))
  phss_check_text(new_txt, doc, keys, path)
  phss_write_text(new_txt, path)
  invisible(TRUE)
}
