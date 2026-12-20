# ==============================================================================
# R/players_standard_scores.R - percentile and z-score fields on the NFL Players
# hub (front-office#386, ZS-2d; convention docs/zscore-convention.md on
# front-office#344, inventory docs/zscore-inventory/nfl.md F-034 to F-073)
#
# The pure helper R/standard_scores.R (NFL_analytics#365) does the maths. This
# file maps the Players-hub files onto it and adds the new keys beside each
# stat. It never changes or renames an existing key or value.
#
#   ps_minimums()          ranked / early-read minimums and split-half curves
#                          from docs/research/leader_reliability_study_results.json
#                          (NULL when the study file is missing: every stat
#                          pending_335, every field null).
#   ps_score_stat()        percentile and z (league and position) for one stat
#                          over its whole peer pool, plus its block entry.
#   ps_position_groups()   the published DL/LB/DB (and QB/RB/WR/TE) mapping
#                          (owner decision 6), as written to player_leaders.json.
#   ps_attach_*()          add the fields to one published file, as parsed by
#                          jsonlite::fromJSON(simplifyVector = FALSE):
#                            qb_profiles  player_qb_profiles.json (+ sidecar)
#                            clutch       clutch_leverage_metrics.json (+ sidecar)
#                            passing      passing_index.json (+ sidecar) and
#                                         passing/<player_id>.json zones
#                            dna          player_dna_profiles.json statsSummary
#   ps_attach_published()  the post-write step the builders call: reads the
#                          file they just wrote, adds the fields, writes it back
#                          (and the sidecar for top-level-array files).
#
# The leader cards (player_leaders.json) are scored inside build_player_leaders.R,
# which holds every candidate (the file keeps only the top 10).
#
# Key names (convention 3.6): snake_case rows get <key>_percentile_league,
# <key>_z_league, <key>_percentile_position, <key>_z_position; camelCase rows
# <key>PercentileLeague, ...; leader rows (objects with `value`) get the four
# fields beside `value`. A file whose top level is an array gets its block from
# <name>.standard_scores.json beside it.
#
# Reliability (owner, 2026-12-09): a percentile or z is published only when the
# stat is ranked (split-half r >= 0.7 at the player's sample, minimum from the
# study curve) and its peer group has 10 or more qualified members. A stat with
# no study curve is pending_335 and publishes null.
# ==============================================================================

if (!exists("standard_scores", mode = "function")) {
  local({
    cands <- unique(c(if (exists("PROJECT_DIR")) file.path(PROJECT_DIR, "R"), file.path(getwd(), "R")))
    f <- file.path(cands, "standard_scores.R")
    f <- f[file.exists(f)]
    if (!length(f)) stop("players_standard_scores.R: cannot find R/standard_scores.R", call. = FALSE)
    sys.source(f[1], envir = globalenv())
  })
}

PS_SKEW_TRANSFORM <- "normal_score"
PS_SIDECAR_SUFFIX <- ".standard_scores.json"
PS_FIELDS_SNAKE <- c("_percentile_league", "_z_league", "_percentile_position", "_z_position")
PS_FIELDS_CAMEL <- c("PercentileLeague", "ZLeague", "PercentilePosition", "ZPosition")
PS_FIELDS_NESTED <- c("percentile_league", "z_league", "percentile_position", "z_position")
PS_SCORE_COLS <- c("percentile_league", "z_league", "percentile_position", "z_position")

`%||%` <- function(a, b) if (is.null(a)) b else a

# ---- Study minimums ---------------------------------------------------------

ps_study_path <- function() {
  roots <- unique(c(if (exists("PROJECT_DIR")) PROJECT_DIR, getwd()))
  p <- file.path(roots, "docs", "research", "leader_reliability_study_results.json")
  hit <- p[file.exists(p)]
  if (length(hit)) hit[1] else p[1]
}

# list(minimums = derive_reliability_minimums(), curves = list(key -> data.frame(n, r)))
# or NULL when the study cannot be read (then every stat is pending_335).
ps_minimums <- local({
  memo <- NULL
  function(path = ps_study_path(), refresh = FALSE) {
    if (!refresh && !is.null(memo) && identical(memo$path, path)) return(memo$value)
    value <- tryCatch({
      if (!file.exists(path)) stop("missing ", path)
      study <- jsonlite::fromJSON(path, simplifyVector = FALSE)
      mins <- derive_reliability_minimums(study)
      curves <- list()
      for (key in names(study$stats)) curves[[key]] <- ss_curve_df(study$stats[[key]]$split_half, key)
      list(minimums = mins, curves = curves)
    }, error = function(e) {
      message(">>> [STANDARD SCORES] no reliability minimums (", conditionMessage(e),
              "); every stat is pending_335")
      NULL
    })
    memo <<- list(path = path, value = value)
    value
  }
})

# ---- One stat ---------------------------------------------------------------

#' Percentile and z for one stat over its whole peer pool, and its block entry.
#'
#' @param x          raw values (rates as fractions when declared logit)
#' @param position   position GROUP per row (nfl_position_group()), or NULL
#' @param sample     each row's sample in `sample_unit` (NULL: unknown)
#' @param study_key  the study curve that sets the minimum; NA: pending_335
#' @param declared   z_type from the inventory
#' @param attempts   logit n per row (default: sample)
#' @param positions  the position groups the stat is ranked in
#' @return list(scores = data.frame(percentile_league, z_league,
#'   percentile_position, z_position), meta = block entry, status = per-row
#'   reliability status)
ps_score_stat <- function(x, position = NULL, sample = NULL, study_key = NA_character_,
                          declared, lower_is_better = FALSE, sample_unit,
                          attempts = NULL, positions = SS_NFL_POSITIONS,
                          ss = ps_minimums(), skew_transform = PS_SKEW_TRANSFORM) {
  n <- length(x)
  x <- suppressWarnings(as.numeric(x))
  x[!is.finite(x)] <- NA_real_
  sample <- if (is.null(sample)) rep(NA_real_, n) else suppressWarnings(as.numeric(sample))
  mrow <- NULL
  if (!is.na(study_key) && !is.null(ss)) {
    mrow <- ss$minimums[ss$minimums$key == study_key, , drop = FALSE]
    if (!nrow(mrow)) mrow <- NULL
  }
  ranked_min <- if (is.null(mrow)) NA_real_ else mrow$ranked_minimum
  early_min <- if (is.null(mrow)) NA_real_ else mrow$early_read_minimum
  qual <- !is.na(x) & !is.na(sample) & !is.na(ranked_min) & sample >= ranked_min
  # A logit rate outside [0, 1] cannot use the empirical logit: rank-based instead.
  if (declared == "logit" && any(qual & (x < 0 | x > 1))) declared <- "normal_score"
  att <- if (declared == "logit") {
    if (is.null(attempts)) sample else suppressWarnings(as.numeric(attempts))
  } else NULL
  pos <- if (is.null(position)) NULL else {
    p <- as.character(position)
    p[!(p %in% positions)] <- NA_character_
    p
  }
  res <- standard_scores(x, position = pos, sample = sample, sample_minimum = ranked_min,
                         declared = declared, skew_transform = skew_transform,
                         attempts = att, positions = positions)
  status <- reliability_status(sample, ranked_min, early_min)
  scores <- apply_reliability(res$scores, status)
  meta <- standard_score_stat_meta(
    z_type = res$z_type$z_type, lower_is_better = lower_is_better,
    peer_groups = res$peer_groups, sample_unit = sample_unit, minimums = mrow)
  if (!is.null(mrow) && !is.na(meta$sample_minimum)) {
    cv <- ss$curves[[study_key]]
    r <- if (is.null(cv)) numeric(0) else cv$r[!is.na(cv$n) & cv$n == meta$sample_minimum]
    if (length(r) && !is.na(r[1])) meta$split_half_agreement <- r[1]
  }
  list(scores = scores, meta = meta, status = status)
}

# ---- JSON helpers -----------------------------------------------------------

# NA scalars -> NULL (written as null whatever the writer's `na` option), recursively.
ps_jsonable <- function(v) {
  if (is.list(v)) {
    nm <- names(v)
    out <- lapply(v, ps_jsonable)
    names(out) <- nm
    return(out)
  }
  if (length(v) == 1L && is.na(v)) return(NULL)
  v
}

# Set `obj[[k]] <- value`, keeping the key (as null) when value is NA.
ps_set <- function(obj, k, value) {
  if (is.null(value) || (length(value) == 1L && is.na(value))) obj[k] <- list(NULL) else obj[[k]] <- value
  obj
}

# Add the four fields of score row i to `obj` under the given names.
ps_put_fields <- function(obj, names4, scores, i) {
  for (j in seq_along(PS_SCORE_COLS)) {
    col <- PS_SCORE_COLS[j]
    v <- if (col %in% names(scores)) scores[[col]][i] else NA_real_
    obj <- ps_set(obj, names4[j], v)
  }
  obj
}

ps_field_names <- function(key, style = c("snake", "camel", "nested")) {
  style <- match.arg(style)
  switch(style,
    snake = paste0(key, PS_FIELDS_SNAKE),
    camel = paste0(key, PS_FIELDS_CAMEL),
    nested = PS_FIELDS_NESTED)
}

# Numeric field of each row (NULL / missing -> NA).
ps_col <- function(rows, k, scale = 1) {
  vapply(rows, function(r) {
    v <- r[[k]]
    if (is.null(v) || !length(v) || !is.numeric(v)) NA_real_ else as.numeric(v[1]) / scale
  }, numeric(1))
}

ps_chr <- function(rows, k) {
  vapply(rows, function(r) {
    v <- r[[k]]
    if (is.null(v) || !length(v)) NA_character_ else as.character(v[1])
  }, character(1))
}

# The block (spec 3.6) from a named list of stat entries.
ps_block <- function(season, stats) {
  b <- build_standard_scores_block(as.character(season), stats)$standard_scores
  ps_jsonable(b)
}

# ---- Position mapping (owner decision 6) --------------------------------------

#' The published mapping from a roster position string to its peer group.
ps_position_groups <- function() {
  groups <- split(names(SS_NFL_POSITION_MAP), unname(SS_NFL_POSITION_MAP))
  list(
    groups = I(SS_NFL_POSITIONS),
    mapping = lapply(SS_NFL_POSITIONS, function(g) list(group = g, positions = I(groups[[g]]))),
    text = paste0(
      "Percentiles and z-scores compare a player with all qualified players (league) and with qualified ",
      "players in his position group. Offense: QB; RB (also FB, HB); WR; TE. Defense: DL (DE, DT, NT, DL, ",
      "EDGE, IDL); LB (LB, ILB, MLB, OLB); DB (CB, S, SS, FS, SAF, DB, NB). The group follows the roster ",
      "position string, so an OLB is a linebacker whatever the scheme. Other positions (OL, K, P, LS) and ",
      "missing positions have no position group and are compared with the league only. A group with fewer ",
      "than 10 qualified players publishes no percentile or z-score; groups are never merged."))
}

# ---- File specs ---------------------------------------------------------------
# Each stat: key, declared z_type, sample column (or NULL), scale (divide the
# value by this to get a fraction for logit), unit, lower_is_better, study_key
# (NA: no curve yet -> pending_335). Inventory rows F-055/F-056, F-061,
# F-063 to F-068, F-070 to F-072.

.ps_stat <- function(key, z_type, sample = NULL, unit, lower = FALSE, scale = 1,
                     study_key = NA_character_, inventory) {
  list(key = key, z_type = z_type, sample = sample, unit = unit, lower = lower,
       scale = scale, study_key = study_key, inventory = inventory)
}

PS_QB_PROFILE_STATS <- list(
  .ps_stat("off_epa_roll",  "plain", "attempts_2026", "dropbacks", inventory = "F-055"),
  .ps_stat("off_cpoe_roll", "plain", "attempts_2026", "dropbacks", inventory = "F-056"))

PS_CLUTCH_STATS <- list(
  .ps_stat("clutchEpa", "plain", "clutchAttempts", "clutch dropbacks", inventory = "F-063"),
  .ps_stat("baselineEpa", "plain", "baselinePlays", "dropbacks", inventory = "F-063"),
  .ps_stat("clutchEpaDelta", "plain", "clutchAttempts", "clutch dropbacks", inventory = "F-064"),
  .ps_stat("clutchSuccessRate", "logit", "clutchAttempts", "clutch dropbacks", scale = 100, inventory = "F-065"),
  .ps_stat("baselineSuccessRate", "logit", "baselinePlays", "dropbacks", scale = 100, inventory = "F-065"),
  .ps_stat("clutchCpoe", "plain", "clutchAttempts", "clutch dropbacks", inventory = "F-066"),
  .ps_stat("turnoverFragility", "plain", "clutchAttempts", "clutch dropbacks", lower = TRUE, inventory = "F-067"),
  .ps_stat("fourthDownConversionRate", "logit", NULL, "fourth-down attempts", scale = 100, inventory = "F-068"))

PS_PASSING_STATS <- list(
  .ps_stat("comp_pct", "logit", "total_passes", "pass attempts", inventory = "F-070"),
  .ps_stat("avg_cpoe", "plain", "total_passes", "pass attempts", inventory = "F-071"),
  .ps_stat("avg_epa",  "plain", "total_passes", "pass attempts", inventory = "F-072"))

PS_PASSING_ZONE_STATS <- list(
  .ps_stat("comp_pct", "logit", "attempts", "zone pass attempts", inventory = "F-070"),
  .ps_stat("avg_cpoe", "plain", "attempts", "zone pass attempts", inventory = "F-071"))

PS_DNA_STATS <- list(
  .ps_stat("epaPerPlay", "plain", NULL, "plays", inventory = "F-061"))

# Score every stat in `specs` over `rows`; add the fields; return list(rows, stats).
ps_score_rows <- function(rows, specs, style, position, positions, ss = ps_minimums()) {
  stats <- list()
  for (sp in specs) {
    x <- ps_col(rows, sp$key, scale = sp$scale)
    sample <- if (is.null(sp$sample)) NULL else ps_col(rows, sp$sample)
    res <- ps_score_stat(x, position = position, sample = sample, study_key = sp$study_key,
                         declared = sp$z_type, lower_is_better = sp$lower, sample_unit = sp$unit,
                         positions = positions, ss = ss)
    nm <- ps_field_names(sp$key, style)
    for (i in seq_along(rows)) rows[[i]] <- ps_put_fields(rows[[i]], nm, res$scores, i)
    stats[[sp$key]] <- res$meta
  }
  list(rows = rows, stats = stats)
}

# ---- Attach: one file each -----------------------------------------------------

#' player_qb_profiles.json (top-level array): snake_case fields per row; the block
#' goes to the sidecar. Every row is a quarterback (depth_position QB).
ps_attach_qb_profiles <- function(rows, season, ss = ps_minimums()) {
  pos <- nfl_position_group(ifelse(is.na(ps_chr(rows, "depth_position")), "QB", ps_chr(rows, "depth_position")))
  r <- ps_score_rows(rows, PS_QB_PROFILE_STATS, "snake", pos, "QB", ss)
  list(data = r$rows, block = ps_block(season, r$stats))
}

#' clutch_leverage_metrics.json (top-level array): camelCase fields per row.
ps_attach_clutch <- function(rows, season, ss = ps_minimums()) {
  pos <- nfl_position_group(ps_chr(rows, "position"))
  r <- ps_score_rows(rows, PS_CLUTCH_STATS, "camel", pos, "QB", ss)
  list(data = r$rows, block = ps_block(season, r$stats))
}

#' passing_index.json (top-level array): snake_case fields per row (quarterbacks).
ps_attach_passing_index <- function(rows, season, ss = ps_minimums()) {
  r <- ps_score_rows(rows, PS_PASSING_STATS, "snake", rep("QB", length(rows)), "QB", ss)
  list(data = r$rows, block = ps_block(season, r$stats))
}

#' passing/<player_id>.json, all files at once: zone fields on each zones[] row,
#' peer group = the quarterbacks with passes in that zone; one block per file.
#' A file's peer_groups counts are the smallest count over its zones, so a
#' count never overstates any zone's group.
ps_attach_passing_players <- function(files, season, ss = ps_minimums()) {
  zones <- unique(unlist(lapply(files, function(f) ps_chr(f$zones %||% list(), "zone"))))
  per_zone <- list()
  for (z in zones) {
    idx <- list()
    rows <- list()
    for (fi in seq_along(files)) {
      zr <- files[[fi]]$zones %||% list()
      for (zi in seq_along(zr)) if (identical(zr[[zi]]$zone, z)) {
        idx[[length(idx) + 1L]] <- c(fi, zi)
        rows[[length(rows) + 1L]] <- zr[[zi]]
      }
    }
    r <- ps_score_rows(rows, PS_PASSING_ZONE_STATS, "snake", rep("QB", length(rows)), "QB", ss)
    for (k in seq_along(idx)) files[[idx[[k]][1]]]$zones[[idx[[k]][2]]] <- r$rows[[k]]
    per_zone[[z]] <- r$stats
  }
  stats <- list()
  for (sp in PS_PASSING_ZONE_STATS) {
    metas <- lapply(per_zone, `[[`, sp$key)
    meta <- if (length(metas)) metas[[1]] else
      ps_score_stat(numeric(0), rep("QB", 0), numeric(0), sp$study_key, sp$z_type, sp$lower,
                    sp$unit, positions = "QB", ss = ss)$meta
    if (length(metas)) {
      meta$peer_groups$league <- min(vapply(metas, function(m) as.integer(m$peer_groups$league), integer(1)))
      meta$peer_groups$position$QB <- min(vapply(metas, function(m) as.integer(m$peer_groups$position$QB), integer(1)))
    }
    stats[[sp$key]] <- meta
  }
  block <- ps_block(season, stats)
  lapply(files, function(f) { f$standard_scores <- block; f })
}

#' player_dna_profiles.json (object): camelCase fields inside each profile's
#' statsSummary, block at the top level. Peer groups QB / RB / WR / TE.
ps_attach_dna <- function(doc, ss = ps_minimums()) {
  profiles <- doc$profiles %||% list()
  summaries <- lapply(profiles, function(p) p$statsSummary %||% setNames(list(), character(0)))
  pos <- nfl_position_group(ps_chr(profiles, "position"))
  r <- ps_score_rows(summaries, PS_DNA_STATS, "camel", pos, SS_NFL_OFFENCE, ss)
  for (i in seq_along(profiles)) doc$profiles[[i]]$statsSummary <- r$rows[[i]]
  doc$standard_scores <- ps_block(doc$season %||% CURRENT_SEASON, r$stats)
  doc
}

# ---- Read / write ------------------------------------------------------------

ps_read_json <- function(path) jsonlite::fromJSON(path, simplifyVector = FALSE)

ps_json_text <- function(x, pretty = TRUE) {
  as.character(jsonlite::toJSON(x, auto_unbox = TRUE, pretty = pretty, null = "null",
                                na = "null", digits = NA))
}

ps_write_json <- function(x, path, pretty = TRUE) {
  writeLines(ps_json_text(x, pretty), path, useBytes = TRUE)
  invisible(path)
}

ps_sidecar_path <- function(path) sub("[.]json$", PS_SIDECAR_SUFFIX, path)

# Drop every key this step adds, so a file can be compared with its base.
ps_strip_new_keys <- function(x) {
  if (!is.list(x)) return(x)
  nm <- names(x)
  if (!is.null(nm)) {
    # key and position_group are new only on leader rows (objects with player_id
    # and rank); a card's own `key` is an existing key and stays.
    row <- all(c("player_id", "rank") %in% nm)
    # methods.position_groups (the published mapping) is new on player_leaders.json.
    methods <- all(c("scaling_rule", "minimums") %in% nm)
    drop <- nm == "standard_scores" | (row & nm %in% c("key", "position_group")) |
      (methods & nm %in% c("position_groups", "percentiles_and_z_scores")) |
      grepl("_(percentile|z)_(league|position)$", nm) |
      grepl("^[a-z][A-Za-z0-9]*(Percentile|Z)(League|Position)$", nm) |
      nm %in% PS_FIELDS_NESTED
    x <- x[!drop]
  }
  nm2 <- names(x)
  out <- lapply(x, ps_strip_new_keys)
  names(out) <- nm2
  out
}

#' The post-write step: add the fields to a published Players-hub file the
#' builder just wrote. kind: qb_profiles | clutch | passing | dna.
#' For passing, `path` is passing_index.json and the passing/ folder beside it
#' is done too. Never raises: a failure leaves the files as the builder wrote
#' them (no new keys) and returns the error text.
ps_attach_published <- function(kind, path, season = if (exists("CURRENT_SEASON")) CURRENT_SEASON else NA,
                                 ss = ps_minimums(), note = TRUE) {
  tryCatch({
    switch(kind,
      qb_profiles = , clutch = , passing = {
        rows <- ps_read_json(path)
        f <- switch(kind, qb_profiles = ps_attach_qb_profiles, clutch = ps_attach_clutch,
                    passing = ps_attach_passing_index)
        out <- f(rows, season, ss)
        ps_write_json(out$data, path)
        ps_write_json(list(standard_scores = out$block), ps_sidecar_path(path))
        # Gate H ages these undated files by when they were rebuilt (NFL_analytics#456).
        # `note = FALSE` for tools that only re-read an existing file
        # (tools/attach_players_standard_scores.R): that is not a rebuild.
        if (isTRUE(note) && exists("rebuild_record_note", mode = "function"))
          rebuild_record_note(c(path, ps_sidecar_path(path)))
        if (kind == "passing") {
          dir <- file.path(dirname(path), "passing")
          fs <- sort(list.files(dir, pattern = "[.]json$", full.names = TRUE))
          docs <- lapply(fs, ps_read_json)
          docs <- ps_attach_passing_players(docs, season, ss)
          for (i in seq_along(fs)) ps_write_json(docs[[i]], fs[i], pretty = FALSE)
        }
      },
      dna = ps_write_json(ps_attach_dna(ps_read_json(path), ss), path),
      stop("unknown kind ", kind))
    message(sprintf(">>> [STANDARD SCORES] added percentile and z fields to %s", basename(path)))
    "ok"
  }, error = function(e) {
    message(sprintf(">>> [STANDARD SCORES] %s: not added (%s)", basename(path), conditionMessage(e)))
    conditionMessage(e)
  })
}
