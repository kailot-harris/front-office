# ==============================================================================
# tools/rotation_explorer_parity.R
# NBA_analytics#304 (W3 of epic #294): the R side of the explorer parity test.
#
# The explorer on /rotations/<team> computes raw ("unadjusted") on/off splits in
# the browser (web/lib/rotationSplits.ts). This tool computes the same splits in
# R, reusing rotation_models.R (load_rotation_stints(), rotation_stat_parts(),
# rotation_raw()), and writes the expected values the vitest parity test
# (web/tests/unit/rotationSplitsParity.test.ts) compares against within 1e-9.
#
# WHAT A SPLIT IS
# ---------------
# The user sets players "on" and/or "off".
#   split:      stints where every "on" player is on the floor and no "off"
#               player is.
#   comparison: the rest of the team's stints.
# Every stat is 100 * sum(num) / sum(den) over a side's stints, with num and den
# from rotation_stat_parts() (the contract's formulas). Usage is R3's pair
# reading generalised to any number of "on" players: the split value is the
# "on" players' combined share of the team's plays in the split; the comparison
# value is the sum, over the "on" players, of each one's own share in the
# comparison stints where he is on the floor. For a card link (on = a, b; off
# empty) that is exactly rotation_raw()'s together-minus-apart figure. Usage is
# not computed when no player is "on".
#
# INTERVAL (approximate 95%, unadjusted)
# --------------------------------------
# Game-clustered standard error, deterministic. For one ratio r = N / D over a
# side's stints, grouped by game g (G = games with at least one stint on that
# side):
#   var(r) = G / (G - 1) * sum_g (num_g - r * den_g)^2 / D^2
# The usage comparison is a sum of ratios r_k = N_k / D_k (one per "on"
# player); its linearised per-game residual is
#   z_g = sum_k (num_kg - r_k * den_kg) / D_k
# and var = G / (G - 1) * sum_g z_g^2, which reduces to the formula above for
# one ratio. SE of the difference = sqrt(var_split + var_comparison), scaled by
# 100 like the stat; interval = difference -/+ 1.96 * SE. No interval when
# either side has fewer than 2 games or a value is missing.
#
# USAGE (from the repo root)
#   Rscript tools/rotation_explorer_parity.R --build
#       Needs cache/ (the play-by-play and player box caches plus
#       cache/stint_lineups.rds from build_stint_dataset.R). Exports real NYK and
#       LAL 2025-26 stints with export_rotation_stints() to a temp directory
#       outside the repo, keeps a subset of PARITY_GAMES games per team, chooses
#       the splits, and writes the subset fixtures and expected values to
#       web/tests/fixtures/rotations/parity/. Also checks, on the FULL season
#       export, that every card-style pair split reproduces rotation_raw().
#   Rscript tools/rotation_explorer_parity.R --check   (default)
#       Needs no cache: recomputes every split from the committed subset
#       fixtures, compares with the committed expected values (1e-9) and checks
#       the card-style pair splits against rotation_raw() (whose values are
#       also stored in expected.json as `rotation_raw`, so the vitest test can
#       check the browser's difference against them). Non-zero exit on any
#       failure.
#
# The fixtures are test-only real data; app code never reads them.
# ==============================================================================

args <- commandArgs(trailingOnly = TRUE)
MODE <- if ("--build" %in% args) "build" else "check"

source("rotation_models.R")

PARITY_TEAMS  <- c("NYK", "LAL")
PARITY_SEASON <- 2026L          # hoopR season: 2026 = 2025-26
PARITY_GAMES  <- 15L
PARITY_TOL    <- 1e-9
Z95           <- 1.96
FIX_DIR <- file.path("web", "tests", "fixtures", "rotations", "parity")

# ------------------------------------------------------------------------------
# Split computation (mirrors web/lib/rotationSplits.ts)
# ------------------------------------------------------------------------------
.on_floor <- function(d, id) rowSums(d$lineup == id) > 0
.player_plays <- function(d, id) rowSums(d$plays * (d$lineup == id))

# One side of a split. comps: list of list(num, den, mask) (one entry for a team
# stat or the usage split side; one per "on" player for the usage comparison).
.side_stat <- function(comps, game_id) {
  if (!length(comps)) return(list(value = NA_real_, var = NA_real_, games = 0L))
  any_mask <- Reduce(`|`, lapply(comps, `[[`, "mask"))
  games <- unique(game_id[any_mask])
  G <- length(games)
  value <- 0
  z <- setNames(numeric(G), games)
  for (cp in comps) {
    m <- cp$mask
    D <- sum(cp$den[m])
    if (!is.finite(D) || D <= 0) return(list(value = NA_real_, var = NA_real_, games = G))
    r <- sum(cp$num[m]) / D
    value <- value + r
    res <- (cp$num[m] - r * cp$den[m]) / D
    zg <- tapply(res, game_id[m], sum)
    z[names(zg)] <- z[names(zg)] + zg
  }
  v <- if (G >= 2L) G / (G - 1) * sum(z^2) else NA_real_
  list(value = 100 * value, var = 100^2 * v, games = G)
}

explorer_split <- function(d, on = character(0), off = character(0)) {
  df <- d$stints
  sel <- rep(TRUE, nrow(df))
  for (id in on)  sel <- sel & .on_floor(d, id)
  for (id in off) sel <- sel & !.on_floor(d, id)
  comp <- !sel
  stats <- list()
  for (stat in ROTATION_STATS) {
    parts <- rotation_stat_parts(df, stat)
    if (stat == "usage") {
      if (!length(on)) {
        stats[[stat]] <- NULL
        next
      }
      num_on <- Reduce(`+`, lapply(on, function(id) .player_plays(d, id)))
      s <- .side_stat(list(list(num = num_on, den = parts$den, mask = sel)), df$game_id)
      c_ <- .side_stat(lapply(on, function(id) list(num = .player_plays(d, id), den = parts$den,
                                                     mask = comp & .on_floor(d, id))), df$game_id)
    } else {
      s  <- .side_stat(list(list(num = parts$num, den = parts$den, mask = sel)), df$game_id)
      c_ <- .side_stat(list(list(num = parts$num, den = parts$den, mask = comp)), df$game_id)
    }
    diff <- s$value - c_$value
    se <- if (is.finite(diff) && is.finite(s$var) && is.finite(c_$var)) sqrt(s$var + c_$var) else NA_real_
    stats[[stat]] <- list(
      split = s$value, comparison = c_$value, difference = diff, se = se,
      interval_low = diff - Z95 * se, interval_high = diff + Z95 * se,
      games_split = s$games, games_comparison = c_$games)
  }
  list(split_minutes = sum(df$minutes[sel]), split_possessions = sum(df$possessions[sel]),
       comparison_minutes = sum(df$minutes[comp]), comparison_possessions = sum(df$possessions[comp]),
       split_stints = sum(sel), split_games = length(unique(df$game_id[sel])),
       stats = stats)
}

# Card-style pair split vs rotation_raw(): returns the largest absolute gap
# (0 when both are missing; Inf when only one is).
raw_gap <- function(d, a, b) {
  sp <- explorer_split(d, on = c(a, b))
  gaps <- vapply(ROTATION_STATS, function(stat) {
    x <- sp$stats[[stat]]$difference
    y <- rotation_raw(d, stat, a, b)
    if (is.na(x) && is.na(y)) 0 else if (is.na(x) || is.na(y)) Inf else abs(x - y)
  }, numeric(1))
  max(gaps)
}

# ------------------------------------------------------------------------------
# JSON helpers
# ------------------------------------------------------------------------------
.na_null <- function(x) if (is.null(x) || length(x) == 0L || is.na(x)) NULL else x

split_to_json <- function(sp) {
  stats <- lapply(sp$stats, function(s) lapply(s, .na_null))
  list(split_minutes = sp$split_minutes, split_possessions = sp$split_possessions,
       comparison_minutes = sp$comparison_minutes,
       comparison_possessions = sp$comparison_possessions,
       split_stints = sp$split_stints, split_games = sp$split_games,
       stats = stats)
}

write_json_file <- function(x, path) {
  jsonlite::write_json(x, path, auto_unbox = TRUE, digits = NA, na = "null", null = "null")
}

fixture_path  <- function(team) file.path(FIX_DIR, sprintf("%s_stints_subset.json", tolower(team)))
expected_path <- function() file.path(FIX_DIR, "expected.json")

# ------------------------------------------------------------------------------
# Build mode: export, subset, pick splits, write fixtures and expected values
# ------------------------------------------------------------------------------
subset_stints_file <- function(full, n_games) {
  gids <- vapply(full$games, function(g) g$game_id, character(1))
  idx <- unique(round(seq(1, length(gids), length.out = min(n_games, length(gids)))))
  keep <- gids[idx]
  out <- full
  out$games  <- full$games[gids %in% keep]
  out$stints <- Filter(function(s) s$game_id %in% keep, full$stints)
  used <- unique(unlist(lapply(out$stints, function(s) unlist(s$lineup))))
  out$players <- Filter(function(p) p$player_id %in% used, full$players)
  out
}

pick_splits <- function(d, raw_file) {
  df <- d$stints
  home <- vapply(raw_file$games, function(g) isTRUE(g$is_home), logical(1))
  names(home) <- vapply(raw_file$games, function(g) g$game_id, character(1))
  away_stint <- !home[df$game_id]
  ids <- d$player_ids
  mins <- vapply(ids, function(id) sum(df$minutes[.on_floor(d, id)]), numeric(1))
  top <- names(sort(mins, decreasing = TRUE))
  pairs <- utils::combn(top[seq_len(min(9L, length(top)))], 2L, simplify = FALSE)
  pair_min <- vapply(pairs, function(p) sum(df$minutes[.on_floor(d, p[1]) & .on_floor(d, p[2])]), numeric(1))
  ord <- order(-pair_min)
  p1 <- pairs[[ord[1]]]
  p2 <- pairs[[ord[2]]]
  small <- which(pair_min >= 20 & pair_min < 100)
  p_small <- if (length(small)) pairs[[small[1]]] else pairs[[ord[length(ord)]]]
  third <- setdiff(top, p1)[1]
  # Away-heavy: the split (pair or single, at least 30 minutes) with the largest
  # share of its minutes in away games.
  cands <- c(lapply(top, function(x) x), pairs)
  away_share <- vapply(cands, function(p) {
    m <- Reduce(`&`, lapply(p, function(id) .on_floor(d, id)))
    if (sum(df$minutes[m]) < 30) return(NA_real_)
    sum(df$minutes[m & away_stint]) / sum(df$minutes[m])
  }, numeric(1))
  away <- cands[[which.max(away_share)]]
  list(
    list(kind = "pair (card link)",           on = p1,       off = character(0)),
    list(kind = "pair (card link)",           on = p2,       off = character(0)),
    list(kind = "pair with one player off",   on = p1,       off = third),
    list(kind = "single player on",           on = top[1],   off = character(0)),
    list(kind = "single on, one off",         on = top[2],   off = top[1]),
    list(kind = "off only (no usage)",        on = character(0), off = top[1]),
    list(kind = "small-sample pair",          on = p_small,  off = character(0)),
    list(kind = sprintf("away-heavy (%.0f%% of split minutes away)", 100 * max(away_share, na.rm = TRUE)),
         on = away, off = character(0))
  )
}

if (MODE == "build") {
  source("build_rotation_events.R")
  tmp <- file.path(tempdir(), "rotation_parity_export")
  dir.create(tmp, showWarnings = FALSE, recursive = TRUE)
  dir.create(FIX_DIR, showWarnings = FALSE, recursive = TRUE)
  inputs <- load_rotation_inputs(PARITY_SEASON)
  expected <- list(
    description = paste("R-expected raw explorer splits for the parity test (NBA_analytics#304).",
                        "Real 2025-26 stints, subset of games; test-only data."),
    tolerance = PARITY_TOL, z = Z95, splits = list())
  for (team in PARITY_TEAMS) {
    res <- export_rotation_stints(team, PARITY_SEASON, tmp, inputs = inputs)
    full_raw <- jsonlite::fromJSON(res$path, simplifyVector = FALSE)
    d_full <- load_rotation_stints(full_raw)
    sub_raw <- subset_stints_file(full_raw, PARITY_GAMES)
    write_json_file(sub_raw, fixture_path(team))
    # Re-read the written file so expected values come from exactly what is committed.
    sub_raw <- jsonlite::fromJSON(fixture_path(team), simplifyVector = FALSE)
    d <- load_rotation_stints(sub_raw)
    splits <- pick_splits(d, sub_raw)
    cat(sprintf("%s: full export %d games, %d stints; subset %d games, %d stints\n", team,
                res$games, res$stints, length(sub_raw$games), length(sub_raw$stints)))
    for (sp in splits) {
      r <- explorer_split(d, sp$on, sp$off)
      if (length(sp$on) == 2L && !length(sp$off)) {
        cat(sprintf("  full-season rotation_raw gap for %s: %.3g\n",
                    paste(sp$on, collapse = "+"), raw_gap(d_full, sp$on[1], sp$on[2])))
      }
      cat(sprintf("  %-45s on=%s off=%s  %.1f min\n", sp$kind, paste(sp$on, collapse = ","),
                  paste(sp$off, collapse = ","), r$split_minutes))
      expected$splits[[length(expected$splits) + 1L]] <- c(
        list(team = team, season = sub_raw$season, fixture = basename(fixture_path(team)),
             kind = sp$kind, on = as.list(sp$on), off = as.list(sp$off)),
        split_to_json(r),
        if (length(sp$on) == 2L && !length(sp$off))
          list(rotation_raw = lapply(setNames(ROTATION_STATS, ROTATION_STATS),
                                     function(stat) .na_null(rotation_raw(d, stat, sp$on[1], sp$on[2])))))
    }
  }
  write_json_file(expected, expected_path())
  cat("Wrote", expected_path(), "\n")
}

# ------------------------------------------------------------------------------
# Check mode (also run after --build): recompute from the committed files
# ------------------------------------------------------------------------------
expected <- jsonlite::fromJSON(expected_path(), simplifyVector = FALSE)
loaded <- list()
n_fail <- 0L; n_cmp <- 0L; max_gap <- 0
cmp <- function(x, y, label) {
  n_cmp <<- n_cmp + 1L
  x <- if (is.null(x) || is.na(x)) NA_real_ else x
  y <- if (is.null(y)) NA_real_ else y
  ok <- (is.na(x) && is.na(y)) || (!is.na(x) && !is.na(y) && abs(x - y) <= PARITY_TOL)
  if (!is.na(x) && !is.na(y)) max_gap <<- max(max_gap, abs(x - y))
  if (!ok) {
    n_fail <<- n_fail + 1L
    cat("  FAIL", label, ":", format(x, digits = 17), "vs", format(y, digits = 17), "\n")
  }
}
for (e in expected$splits) {
  fx <- file.path(FIX_DIR, e$fixture)
  if (is.null(loaded[[fx]])) loaded[[fx]] <- load_rotation_stints(fx)
  d <- loaded[[fx]]
  on <- as.character(unlist(e$on)); off <- as.character(unlist(e$off))
  r <- explorer_split(d, on, off)
  lab <- sprintf("%s %s", e$team, e$kind)
  for (f in c("split_minutes", "split_possessions", "comparison_minutes", "comparison_possessions",
              "split_stints", "split_games")) cmp(r[[f]], e[[f]], paste(lab, f))
  for (stat in ROTATION_STATS) {
    got <- r$stats[[stat]]; want <- e$stats[[stat]]
    if (is.null(got) != is.null(want)) {
      n_fail <- n_fail + 1L
      cat("  FAIL", lab, stat, ": present in one side only\n")
      next
    }
    if (is.null(got)) next
    for (f in names(got)) cmp(got[[f]], want[[f]], paste(lab, stat, f))
  }
  if (length(on) == 2L && !length(off)) {
    for (stat in ROTATION_STATS) cmp(rotation_raw(d, stat, on[1], on[2]), e$rotation_raw[[stat]],
                                     paste(lab, stat, "rotation_raw"))
    g <- raw_gap(d, on[1], on[2])
    n_cmp <- n_cmp + 1L
    if (!(g <= PARITY_TOL)) {
      n_fail <- n_fail + 1L
      cat("  FAIL", lab, ": difference != rotation_raw(), gap", g, "\n")
    }
  }
}
cat(sprintf("Explorer parity (R): %d splits, %d comparisons, max abs gap %.3g, %d failures\n",
            length(expected$splits), n_cmp, max_gap, n_fail))
if (n_fail > 0L) quit(status = 1L)
cat("PASS\n")
