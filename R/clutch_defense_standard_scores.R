# ==============================================================================
# R/clutch_defense_standard_scores.R - ZS-1 percentile and z on the Clutch and
# Defense tabs (front-office#383, fourth slice; spec front-office#344
# docs/zscore-convention.md 3.1-3.6 and 8; inventory rows N-068 to N-076 and
# N-078 to N-082)
#
# Adds, to every profile of clutch_leverage_metrics.json and
# defensive_metrics.json, the flat fields <stat>PercentileLeague, <stat>ZLeague,
# <stat>PercentilePosition and <stat>ZPosition for each listed stat, and one
# top-level `standard_scores` block. No existing value changes.
#
# Reliability rule (owner, 2026-12-09): a stat is ranked only when its
# split-half curve (leader_methodology.json `stats`, `rapm`, `defensive`,
# `clutch`, or docs/research/defensive_reliability_study_results.json and
# clutch_reliability_study_results.json) reaches 0.7, and a
# player only when his sample is at or above that minimum (season minimum =
# per-half n). Curve tops out between 0.5 and 0.7: early_read; below 0.5:
# hidden. A stat with no curve in any study is pending_335. A stat whose
# curve needs a per-player sample that no published file of the same season
# holds is also pending_335 (unless the curve never reaches 0.5: then it is
# hidden for every sample). Fields are null unless the stat is ranked, the
# player qualifies and his peer group has 10 or more members.
#
# Pure functions on parsed payloads (lists); the callers read and write files:
# build_clutch_dataset.R, build_defense_dataset.R and
# tools/attach_clutch_defense_standard_scores.R. Needs R/standard_scores.R
# sourced first. Tested by tests/test_clutch_defense_standard_scores.R.
#
# Key order: each stat's four fields go right after the key they describe (or,
# for a nested value under the profile's last key, right before it), and the
# block goes right before `profiles`, so a published file rewritten with the
# builders' write_json() settings only gains lines.
# ==============================================================================

CD_SS_SUFFIXES <- c(PercentileLeague = "percentile_league", ZLeague = "z_league",
                    PercentilePosition = "percentile_position", ZPosition = "z_position")
CD_SS_SKEW_TRANSFORM <- "normal_score"

# One stat spec.
#   key        stat name in the block and base of the four field names
#   path       path of the value inside a profile (c("cDwpaHybrid", "est"))
#   declared   z_type from the inventory
#   lower      lower_is_better
#   unit       sample unit (the curve's unit when a curve exists)
#   curve      list(source = "defensive_study" | "clutch_study" | "rapm" |
#              "leader_study", key = curve key) or NULL (no curve: pending_335)
#   sample     where the per-player sample comes from: the name of a `samples`
#              vector ("leaders_minutes": player_leaders.json
#              season_totals.players$min), a list of profile paths whose values
#              are added up, or NULL (no published file holds it)
#   anchor     profile key the four fields go after (before, if it is the
#              profile's last key)
#   pct_scale  divisor turning a 0-100 rate into a fraction (logit only)
#   attempts   path of the logit attempts inside a profile
cd_ss_spec <- function(key, path, declared, lower, unit, curve = NULL,
                       sample = NULL, anchor = path[1], pct_scale = 1,
                       attempts = NULL) {
  list(key = key, path = path, declared = declared, lower = lower, unit = unit,
       curve = curve, sample = sample, anchor = anchor, pct_scale = pct_scale,
       attempts = attempts)
}

# Clutch tab (N-068 to N-076). Curves: the clutch study (front-office#383,
# docs/research/clutch_reliability_study.md). Units are the curves' own; each
# player's sample is on his profile.
cd_ss_clutch_spec <- function(key, path, declared, unit, sample, lower = FALSE,
                              curve = key, ...) {
  cd_ss_spec(key, path, declared, lower, unit,
             curve = list(source = "clutch_study", key = curve), sample = sample, ...)
}
CD_SS_ZONES <- c("rim", "mid", "three")
CD_SS_CLUTCH_FGA <- list("clutchFga")
CD_SS_CLUTCH_GAMES <- list("clutchGames")
CD_SS_CLUTCH_FGM <- lapply(CD_SS_ZONES, function(z) c("shotBreakdown", z, "fgm"))
cd_ss_zone_spec <- function(key, zone) {
  cd_ss_clutch_spec(key, c("shotBreakdown", zone, "pct"), "logit", "zone_fga",
                    list(c("shotBreakdown", zone, "fga")), pct_scale = 100,
                    attempts = c("shotBreakdown", zone, "fga"))
}
CD_SS_CLUTCH_STATS <- list(
  cd_ss_clutch_spec("clutchTsPct", "clutchTsPct", "logit", "clutch_fga", CD_SS_CLUTCH_FGA,
                    pct_scale = 100, attempts = "clutchFga"),
  cd_ss_clutch_spec("tsDelta", "tsDelta", "plain", "clutch_fga", CD_SS_CLUTCH_FGA),
  cd_ss_clutch_spec("clutchUsgPct", "clutchUsgPct", "logit", "clutch_games", CD_SS_CLUTCH_GAMES,
                    pct_scale = 100),
  cd_ss_clutch_spec("usciScore", "usciScore", "normal_score", "clutch_fga", CD_SS_CLUTCH_FGA),
  cd_ss_clutch_spec("unassistedFgmPct", "unassistedFgmPct", "logit", "clutch_fgm",
                    CD_SS_CLUTCH_FGM, pct_scale = 100),
  cd_ss_clutch_spec("clutchPpp", "clutchPpp", "plain", "clutch_fga", CD_SS_CLUTCH_FGA),
  # tovFragility = clutch TOV% minus season TOV%: higher means more turnovers
  # under pressure.
  cd_ss_clutch_spec("tovFragility", "tovFragility", "plain", "clutch_fga", CD_SS_CLUTCH_FGA,
                    lower = TRUE),
  # cDwpa repeats cDwpaHybrid's value, so it reads the same curve.
  cd_ss_clutch_spec("cDwpa", "cDwpa", "plain", "clutch_games", CD_SS_CLUTCH_GAMES,
                    curve = "cDwpaHybrid"),
  cd_ss_clutch_spec("cDwpaEvent", c("cDwpaEvent", "est"), "plain", "clutch_games",
                    CD_SS_CLUTCH_GAMES),
  cd_ss_clutch_spec("cDwpaOnCourt", c("cDwpaOnCourt", "est"), "plain", "clutch_games",
                    CD_SS_CLUTCH_GAMES),
  cd_ss_clutch_spec("cDwpaHybrid", c("cDwpaHybrid", "est"), "plain", "clutch_games",
                    CD_SS_CLUTCH_GAMES),
  cd_ss_zone_spec("shotBreakdownRimPct", "rim"),
  cd_ss_zone_spec("shotBreakdownMidPct", "mid"),
  cd_ss_zone_spec("shotBreakdownThreePct", "three")
)
names(CD_SS_CLUTCH_STATS) <- vapply(CD_SS_CLUTCH_STATS, `[[`, character(1), "key")

# Defense tab (N-078 to N-082).
CD_SS_DEFENSE_STATS <- list(
  # Curve: leader study RAPM thresholds, possessions per side per half. No
  # published file holds every player's possessions per side.
  cd_ss_spec("dRapm", "dRapm", "plain", FALSE, "possessions_per_side",
             curve = list(source = "rapm", key = "drapm")),
  # rimDfgDelta: opponent rim FG% allowed vs expected, negative is better.
  # Curves: defensive study, minutes per half; season minutes from
  # player_leaders.json season_totals.
  cd_ss_spec("rimDfgDelta", "rimDfgDelta", "plain", TRUE, "minutes",
             curve = list(source = "defensive_study", key = "rim_dfg_delta"),
             sample = "leaders_minutes"),
  cd_ss_spec("rimDeterrenceIndex", "rimDeterrenceIndex", "normal_score", FALSE, "minutes",
             curve = list(source = "defensive_study", key = "rim_deterrence_index"),
             sample = "leaders_minutes"),
  # Curves: clutch and matchup study, matchup events per half, measured without
  # the position prior (and, for poaNavigation, without the dRAPM term). The
  # builder publishes each player's events as matchupEvents.
  cd_ss_spec("poaNavigation", "poaNavigation", "plain", FALSE, "matchup_events",
             curve = list(source = "clutch_study", key = "poaNavigation"),
             sample = list("matchupEvents")),
  cd_ss_spec("versatilityScore", "versatilityScore", "normal_score", FALSE, "matchup_events",
             curve = list(source = "clutch_study", key = "versatilityScore"),
             sample = list("matchupEvents"))
)
names(CD_SS_DEFENSE_STATS) <- vapply(CD_SS_DEFENSE_STATS, `[[`, character(1), "key")

# The four field names of one stat, in order.
cd_ss_field_names <- function(key) paste0(key, names(CD_SS_SUFFIXES))

# Every new profile key for a list of specs, in insertion order.
cd_ss_new_keys <- function(specs) {
  unlist(lapply(specs, function(s) cd_ss_field_names(s$key)), use.names = FALSE)
}

# Profile position -> G/F/C, the same mapping as the leader cards
# (build_player_leaders.R pl_position_group): PG/SG -> G, SF/PF -> F, else
# the first letter; anything that is not G, F or C -> NA.
cd_ss_position_group <- function(pos) {
  p <- toupper(trimws(as.character(pos)))
  first <- substr(p, 1L, 1L)
  out <- ifelse(p %in% c("PG", "SG"), "G", ifelse(p %in% c("SF", "PF"), "F", first))
  out[!(out %in% SS_NBA_POSITIONS)] <- NA_character_
  out
}

# Numeric value at `path` inside a profile list; NULL, NA or non-numeric -> NA.
cd_ss_get <- function(profile, path) {
  v <- profile
  for (p in path) {
    if (!is.list(v) || is.null(v[[p]])) return(NA_real_)
    v <- v[[p]]
  }
  if (length(v) != 1L) return(NA_real_)
  v <- suppressWarnings(as.numeric(v))
  if (!is.finite(v)) NA_real_ else v
}

# ---- Minimums and curves from the studies -----------------------------------

# list(minimums = derive_reliability_minimums() rows, curves = named list of
# data.frame(n, r) keyed "<source>:<key>"). `defensive_results` and
# `clutch_results` (the separate results files) replace methodology$defensive
# and methodology$clutch when given. `owner_decisions` is the parsed
# CD_SS_CLUTCH_DECISIONS_FILE; when it is NULL, the clutch block's own copy
# (methodology$clutch$owner_decisions) is used with that block's curves. With
# neither, the minimums are the study's own.
CD_SS_CLUTCH_DECISIONS_FILE <- "clutch_reliability_owner_decisions.json"
cd_ss_reliability <- function(methodology, defensive_results = NULL, clutch_results = NULL,
                              owner_decisions = NULL) {
  mins <- derive_reliability_minimums(methodology, defensive_results, clutch_results)
  curves <- list()
  for (key in names(methodology$stats)) {
    curves[[paste0("leader_study:", key)]] <- ss_curve_df(methodology$stats[[key]]$split_half, key)
  }
  rp <- methodology$rapm
  if (!is.null(rp) && isTRUE(rp$available)) {
    for (meas in unique(vapply(rp$thresholds, `[[`, character(1), "measure"))) {
      pts <- Filter(function(t) identical(t$measure, meas), rp$thresholds)
      curves[[paste0("rapm:", meas)]] <- data.frame(
        n = vapply(pts, function(t) as.numeric(t$lo), numeric(1)),
        r = vapply(pts, function(t) if (is.null(t$r)) NA_real_ else as.numeric(t$r), numeric(1)))
    }
  }
  dfn <- if (!is.null(defensive_results)) defensive_results else methodology$defensive
  for (key in names(dfn$stats)) {
    curves[[paste0("defensive_study:", key)]] <- ss_curve_df(dfn$stats[[key]]$split_half, key)
  }
  cls <- if (!is.null(clutch_results)) clutch_results else methodology$clutch
  for (key in names(cls$stats)) {
    curves[[paste0("clutch_study:", key)]] <- ss_curve_df(cls$stats[[key]]$split_half, key)
  }
  if (is.null(owner_decisions) && is.null(clutch_results) && length(cls$owner_decisions)) {
    owner_decisions <- list(decisions = cls$owner_decisions)
  }
  if (!is.null(owner_decisions)) {
    mins <- ss_apply_owner_decisions(mins, curves, owner_decisions, "clutch_study")
  }
  list(minimums = mins, curves = curves)
}

# The minimums row of one spec's curve, or NULL when there is none.
cd_ss_minimums_row <- function(spec, reliability) {
  if (is.null(spec$curve) || is.null(reliability)) return(NULL)
  m <- reliability$minimums
  row <- m[m$key == spec$curve$key & m$source == spec$curve$source, , drop = FALSE]
  if (nrow(row) == 1L) row else NULL
}

# Each profile's sample for one spec, aligned with `profiles`; NULL when no
# source holds it. Profile paths are added up: NA when any part is missing.
cd_ss_sample <- function(spec, profiles, ids, samples) {
  if (is.null(spec$sample)) return(NULL)
  if (!is.list(spec$sample)) {
    smp <- samples[[spec$sample]]
    return(if (is.null(smp)) NULL else unname(smp[ids]))
  }
  parts <- lapply(spec$sample, function(path) vapply(profiles, cd_ss_get, numeric(1), path = path))
  out <- Reduce(`+`, parts)
  if (all(is.na(out))) NULL else out
}

# Per-player season minutes from a parsed player_leaders.json (column lists
# under season_totals.players), named by player id. NULL when the file is
# missing, for another season, or lacks the columns.
cd_ss_leaders_minutes <- function(leaders, season) {
  if (is.null(leaders) || !identical(leaders$season, season)) return(NULL)
  pl <- leaders$season_totals$players
  if (is.null(pl$player_id) || is.null(pl$min)) return(NULL)
  ids <- as.character(unlist(pl$player_id))
  mins <- vapply(pl$min, function(x) if (is.null(x)) NA_real_ else as.numeric(x), numeric(1))
  if (length(ids) != length(mins)) return(NULL)
  stats::setNames(mins, ids)
}

# ---- Insert keys without moving existing ones -------------------------------

# Insert the named elements of `new` into list `x` after key `anchor`, or
# before it when `anchor` is the last key; appended if `anchor` is missing.
# Keys already present are replaced in place (the step is idempotent).
cd_ss_insert <- function(x, new, anchor) {
  keep <- x[setdiff(names(x), names(new))]
  nm <- names(keep)
  pos <- match(anchor, nm)
  if (is.na(pos)) pos <- length(nm)
  else if (pos == length(nm)) pos <- pos - 1L
  append(keep, new, after = pos)
}

# ---- The step ---------------------------------------------------------------

# Adds the fields to every profile and the block before `profiles`.
#   payload      list with season and profiles (a list of profile lists, as the
#                builders hold it or as jsonlite::fromJSON(simplifyVector =
#                FALSE) reads it)
#   specs        CD_SS_CLUTCH_STATS or CD_SS_DEFENSE_STATS
#   reliability  cd_ss_reliability() or NULL (every stat with a curve then
#                pending_335)
#   samples      named list: per sample source a numeric vector named by
#                player id (e.g. list(leaders_minutes = ...)); a missing source
#                makes the stat pending_335 unless its curve never reaches 0.5
# Returns the payload. The block's stat entries carry an internal attribute
# "cd_source" (study and curve, or the pending reason) for reporting.
attach_clutch_defense_standard_scores <- function(payload, specs, reliability,
                                                  samples = list(),
                                                  min_group = SS_MIN_GROUP) {
  season <- payload$season
  if (!is.character(season) || length(season) != 1L ||
      !grepl("^[0-9]{4}-[0-9]{2}$", season)) {
    stop("attach_clutch_defense_standard_scores(): payload season must look like 2026-27")
  }
  profiles <- payload$profiles
  n <- length(profiles)
  ids <- vapply(profiles, function(p) as.character(p$playerId %||% NA_character_), character(1))
  pos <- cd_ss_position_group(vapply(profiles, function(p)
    if (is.null(p$position)) NA_character_ else as.character(p$position), character(1)))
  empty_groups <- list(league = 0L, position = stats::setNames(as.list(rep(0L, 3L)), SS_NBA_POSITIONS))

  fields <- vector("list", n)
  for (i in seq_len(n)) fields[[i]] <- list()
  stats <- list()
  sources <- list()
  for (spec in specs) {
    x <- vapply(profiles, cd_ss_get, numeric(1), path = spec$path)
    mrow <- cd_ss_minimums_row(spec, reliability)
    smp <- cd_ss_sample(spec, profiles, ids, samples)
    scores <- data.frame(percentile_league = rep(NA_real_, n), z_league = NA_real_,
                         percentile_position = NA_real_, z_position = NA_real_)
    groups <- empty_groups
    z_type <- spec$declared
    curve_txt <- if (is.null(spec$curve)) NA_character_
                 else sprintf("%s %s", spec$curve$source, spec$curve$key)

    if (is.null(mrow)) {
      meta <- standard_score_stat_meta(z_type, spec$lower, groups, spec$unit, NULL)
      src <- if (is.null(spec$curve)) "pending_335: no split-half curve in any study"
             else sprintf("pending_335: curve %s not found in the studies", curve_txt)
    } else if (is.null(smp) && !is.na(mrow$early_read_minimum)) {
      # The curve has a bar, but no published file holds the sample.
      meta <- standard_score_stat_meta(z_type, spec$lower, groups, spec$unit, NULL)
      src <- sprintf("pending_335: curve %s, but no published per-player sample in %s",
                     curve_txt, spec$unit)
    } else {
      sample <- if (is.null(smp)) rep(NA_real_, n) else smp
      ranked_min <- mrow$ranked_minimum
      xs <- x / spec$pct_scale
      att <- if (is.null(spec$attempts)) sample
             else vapply(profiles, cd_ss_get, numeric(1), path = spec$attempts)
      qual <- !is.na(xs) & !is.na(sample) & !is.na(ranked_min) & sample >= ranked_min
      declared <- spec$declared
      if (declared == "logit" && any(qual & (xs < 0 | xs > 1))) declared <- "normal_score"
      res <- standard_scores(xs, position = pos, sample = sample,
                             sample_minimum = ranked_min, declared = declared,
                             skew_transform = CD_SS_SKEW_TRANSFORM,
                             attempts = if (declared == "logit") att else NULL,
                             min_group = min_group)
      status <- reliability_status(sample, ranked_min, mrow$early_read_minimum)
      scores <- apply_reliability(res$scores, status)
      groups <- res$peer_groups
      z_type <- res$z_type$z_type
      meta <- standard_score_stat_meta(z_type, spec$lower, groups, spec$unit, mrow)
      if (!is.na(meta$sample_minimum)) {
        cv <- reliability$curves[[paste0(spec$curve$source, ":", spec$curve$key)]]
        r <- if (is.null(cv)) numeric(0) else cv$r[!is.na(cv$n) & cv$n == meta$sample_minimum]
        if (length(r) && !is.na(r[1])) meta$split_half_agreement <- r[1]
      }
      src <- sprintf("%s: curve %s (max split-half r %.4f)", meta$status, curve_txt,
                     mrow$max_split_half_r)
    }
    # Fields are published only for a ranked stat (gate 7).
    if (meta$status != "ranked") scores[] <- NA_real_
    stats[[spec$key]] <- meta
    sources[[spec$key]] <- src
    fn <- cd_ss_field_names(spec$key)
    for (i in seq_len(n)) {
      vals <- stats::setNames(lapply(CD_SS_SUFFIXES, function(col) scores[[col]][i]), fn)
      fields[[i]][[spec$key]] <- vals
    }
  }

  for (i in seq_len(n)) {
    p <- profiles[[i]]
    for (spec in specs) p <- cd_ss_insert(p, fields[[i]][[spec$key]], spec$anchor)
    profiles[[i]] <- p
  }
  payload$profiles <- profiles
  block <- build_standard_scores_block(season, stats)
  out <- cd_ss_insert(payload, block, "profiles")
  # cd_ss_insert puts the block after `profiles` when it is the last key;
  # move it right before instead.
  nm <- names(out)
  if (match("standard_scores", nm) > match("profiles", nm)) {
    nm <- append(setdiff(nm, "standard_scores"), "standard_scores",
                 after = match("profiles", setdiff(nm, "standard_scores")) - 1L)
    out <- out[nm]
  }
  attr(out, "cd_sources") <- sources
  out
}

# JSON null (NULL in a list read with simplifyVector = FALSE) -> NA, so
# write_json(na = "null") writes null again instead of {}.
cd_ss_null_to_na <- function(x) {
  if (is.list(x)) {
    if (!length(x)) return(x)
    for (i in seq_along(x)) {
      if (is.null(x[[i]])) x[i] <- list(NA) else x[[i]] <- cd_ss_null_to_na(x[[i]])
    }
  }
  x
}

# Negative zero. jsonlite reads a published -0 as 0, and write_json would then
# write 0, a changed line. cd_ss_read_json() keeps the sign: it marks each -0
# number before parsing and turns the mark back into the double -0, which
# write_json writes as -0 again (as the builders do).
CD_SS_NEG_ZERO <- "__cd_ss_negative_zero__"

cd_ss_restore_neg_zero <- function(x) {
  if (is.list(x)) {
    for (i in seq_along(x)) {
      if (!is.null(x[[i]])) x[[i]] <- cd_ss_restore_neg_zero(x[[i]])
    }
    x
  } else if (is.character(x) && length(x) == 1L && identical(x, CD_SS_NEG_ZERO)) {
    -0
  } else {
    x
  }
}

# Parse a published file as lists (simplifyVector = FALSE), keeping -0 and
# turning JSON null into NA, ready for write_json(na = "null").
cd_ss_read_json <- function(path) {
  txt <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  txt <- gsub("(:\\s*|\\[\\s*|,\\s*)-0(?:\\.0+)?(?=\\s*[,}\\]])",
              paste0("\\1\"", CD_SS_NEG_ZERO, "\""), txt, perl = TRUE)
  cd_ss_null_to_na(cd_ss_restore_neg_zero(jsonlite::fromJSON(txt, simplifyVector = FALSE)))
}

# The step as the builders and the tool run it: reads the study files and the
# leader file's season minutes, then attaches. A missing or unreadable study
# file leaves reliability NULL (every stat pending_335), with a message.
#   payload           the builder's payload (or a parsed published file)
#   specs             CD_SS_CLUTCH_STATS or CD_SS_DEFENSE_STATS
#   methodology_json  web/public/data/leader_methodology.json
#   defensive_json    docs/research/defensive_reliability_study_results.json
#   leaders_json      web/public/data/player_leaders.json
#   clutch_json       docs/research/clutch_reliability_study_results.json
#   decisions_json    docs/research/clutch_reliability_owner_decisions.json; by
#                     default beside clutch_json. Missing while the study is
#                     there counts as a missing study: the study's looser
#                     minimums are never published in its place.
cd_ss_attach_from_files <- function(payload, specs, methodology_json, defensive_json,
                                    leaders_json, clutch_json = NULL,
                                    decisions_json = if (!is.null(clutch_json))
                                      file.path(dirname(clutch_json), CD_SS_CLUTCH_DECISIONS_FILE)) {
  rd <- function(p) if (!is.null(p) && file.exists(p)) jsonlite::fromJSON(p, simplifyVector = FALSE) else NULL
  reliability <- tryCatch({
    m <- rd(methodology_json)
    if (is.null(m)) stop("missing ", methodology_json)
    cl <- rd(clutch_json)
    od <- if (!is.null(cl)) rd(decisions_json)
    if (!is.null(cl) && is.null(od)) stop("missing ", decisions_json)
    cd_ss_reliability(m, rd(defensive_json), cl, od)
  }, error = function(e) {
    message(">>> standard scores: no reliability minimums (", conditionMessage(e),
            "); every stat is pending_335")
    NULL
  })
  leaders <- tryCatch(rd(leaders_json), error = function(e) NULL)
  samples <- list(leaders_minutes = cd_ss_leaders_minutes(leaders, payload$season))
  attach_clutch_defense_standard_scores(payload, specs, reliability, samples)
}

if (!exists("%||%")) `%||%` <- function(a, b) if (is.null(a)) b else a
