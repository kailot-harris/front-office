# ==============================================================================
# tools/rotation_floor_study.R
# NBA_analytics#302 (R4 of the rotation analysis epic #294): split-half
# reliability of the 11 rotation stats by shared minutes, used to set each
# stat's minimum-shared-minutes floor (ROTATION_FLOOR_MINUTES_<STAT> in
# config.R). The write-up is docs/rotation_floor_study.md.
#
# Usage (from the repo root):
#   Rscript tools/rotation_floor_study.R <stints_dir> [--bands=100,200,...]
#       [--min-pairs=30] [--threshold=0.5] [--fallback-threshold=0.25]
#       [--fallback-min=300]
#   Rscript tools/rotation_floor_study.R --export <stints_dir> [--season=2026]
#       writes one stints file per team with export_rotation_stints() first
#       (needs cache/stint_lineups.rds and the season's pbp / box caches), then
#       runs the study on them. Write <stints_dir> outside the repository.
#
# <stints_dir> holds C0 stints files (`<team>_stints_<season>.json`, see
# docs/rotations_contract.md, section 1). Every file in it is used.
#
# METHOD, per team file, per pair of teammates who shared the floor, per stat
# ---------------------------------------------------------------------------
# 1. The pair's shared games (games where the two were on the floor together)
#    are put in date order and split by position: 1st, 3rd, 5th ... into half A,
#    2nd, 4th, 6th ... into half B. The team's other games (the pair never
#    together) are split the same way on their own date order, so each half
#    carries about half of the season's "not together" minutes as well.
# 2. In each half the raw on/off value is computed with rotation_raw() from
#    rotation_models.R (both on minus pair not together; usage is the pair's
#    combined share, as R3 defines it), so the study measures exactly what the
#    cards report.
# 3. Pairs are grouped into bands of full-season shared minutes. Within a band
#    the split-half r is the Pearson correlation across pairs (all 30 teams
#    pooled) of the half-A and half-B values, and full-season reliability is the
#    Spearman-Brown step-up 2r / (1 + r). A 90% interval for r uses the Fisher z
#    transform. Pairs with fewer than two shared games, or with no denominator
#    in either half, are left out of that stat.
# 4. Bands with fewer than --min-pairs pairs are merged into the band below
#    (the top band first), and the merge is printed.
# 5. Floor rule, the same for every stat (rfs_floor_rule()):
#    a. the lowest band lower edge from which full-season reliability is at or
#       above --threshold (0.50) in that band and in every band above it;
#    b. if no edge passes (a), the same search at --fallback-threshold (0.25),
#       but never below --fallback-min (300, ROTATION_FLOOR_MINUTES_DEFAULT);
#    c. if neither passes, the top band's lower edge.
#    Never below ROTATION_FLOOR_MINUTES_MIN (100).
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

# ------------------------------------------------------------------------------
# Helpers (pure; tests/test_rotation_floor_study.R checks them)
# ------------------------------------------------------------------------------

# Spearman-Brown step-up from a split-half correlation to full-length
# reliability. Negative r gives a negative value (reported, read as zero).
rfs_spearman_brown <- function(r) ifelse(is.na(r), NA_real_, 2 * r / (1 + r))

# Alternate a set of games, in date order, into halves "A" and "B".
# Returns a named character vector (names = game ids). Ties on date keep the
# game id order so the split is reproducible.
rfs_alternate <- function(game_ids, dates) {
  if (!length(game_ids)) return(setNames(character(0), character(0)))
  o <- order(as.Date(dates), game_ids)
  half <- rep(c("A", "B"), length.out = length(game_ids))
  setNames(half, game_ids[o])
}

# Half label of every game in a team's season for one pair: the shared games
# alternate on their own, the other games alternate on their own.
rfs_split_halves <- function(all_games, all_dates, shared_games) {
  is_sh <- all_games %in% shared_games
  c(rfs_alternate(all_games[is_sh], all_dates[is_sh]),
    rfs_alternate(all_games[!is_sh], all_dates[!is_sh]))[all_games]
}

# Pearson r with pair count and a 90% Fisher-z interval.
rfs_band_r <- function(x, y) {
  ok <- is.finite(x) & is.finite(y)
  n <- sum(ok)
  if (n < 4L || stats::sd(x[ok]) == 0 || stats::sd(y[ok]) == 0)
    return(c(n = n, r = NA_real_, lo = NA_real_, hi = NA_real_))
  r <- stats::cor(x[ok], y[ok])
  z <- atanh(max(min(r, 0.999999), -0.999999)); se <- 1 / sqrt(n - 3)
  c(n = n, r = r, lo = tanh(z - 1.645 * se), hi = tanh(z + 1.645 * se))
}

# Merge bands with fewer than min_pairs pairs into the band below, top first.
# edges: increasing lower edges (first is 0). counts: pairs per band.
# Returns the kept lower edges.
rfs_merge_bands <- function(edges, counts, min_pairs) {
  i <- length(edges)
  while (i > 1L) {
    if (counts[i] < min_pairs) {
      counts[i - 1L] <- counts[i - 1L] + counts[i]
      edges <- edges[-i]; counts <- counts[-i]
    }
    i <- i - 1L
  }
  # A sparse bottom band is merged upward.
  while (length(edges) > 1L && counts[1L] < min_pairs) {
    counts[1L] <- counts[1L] + counts[2L]
    edges <- edges[-2L]; counts <- counts[-2L]
  }
  edges
}

# Floor rule (see header, step 5).
rfs_choose_floor <- function(edges, reliability, threshold, min_floor) {
  ok <- !is.na(reliability) & reliability >= threshold
  if (!length(ok) || !ok[length(ok)]) return(NA_real_)
  k <- length(ok)
  while (k > 1L && ok[k - 1L]) k <- k - 1L
  max(edges[k], min_floor)
}

# Two-tier rule (see header, step 5). Returns list(floor, tier).
rfs_floor_rule <- function(edges, reliability, threshold, fallback_threshold,
                           fallback_min, min_floor) {
  a <- rfs_choose_floor(edges, reliability, threshold, min_floor)
  if (!is.na(a)) return(list(floor = a, tier = "a"))
  b <- rfs_choose_floor(edges, reliability, fallback_threshold, max(min_floor, fallback_min))
  if (!is.na(b)) return(list(floor = b, tier = "b"))
  list(floor = max(edges[length(edges)], min_floor), tier = "c")
}

# ------------------------------------------------------------------------------
# Per-team pair values
# ------------------------------------------------------------------------------
.rfs_subset <- function(d, idx) list(stints = d$stints[idx, , drop = FALSE],
                                     lineup = d$lineup[idx, , drop = FALSE],
                                     plays = d$plays[idx, , drop = FALSE])

rfs_team_pairs <- function(path, stats = ROTATION_STATS) {
  raw_json <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  d <- load_rotation_stints(raw_json)
  gtab <- data.frame(
    game_id = vapply(raw_json$games, function(g) as.character(g$game_id), character(1)),
    game_date = vapply(raw_json$games, function(g) as.character(g$game_date), character(1)),
    stringsAsFactors = FALSE)
  ids <- sort(unique(as.vector(d$lineup)))
  on <- vapply(ids, function(p) rowSums(d$lineup == p) > 0, logical(nrow(d$lineup)))
  if (is.null(dim(on))) on <- matrix(on, nrow = 1L, dimnames = list(NULL, ids))
  shared_min <- crossprod(on * d$stints$minutes, on)
  out <- list()
  for (i in seq_along(ids)) for (j in seq_along(ids)) {
    if (j <= i || shared_min[i, j] <= 0) next
    both <- on[, i] & on[, j]
    sh_games <- unique(d$stints$game_id[both])
    if (length(sh_games) < 2L) next
    halves <- rfs_split_halves(gtab$game_id, gtab$game_date, sh_games)
    h <- halves[d$stints$game_id]
    dA <- .rfs_subset(d, which(h == "A")); dB <- .rfs_subset(d, which(h == "B"))
    for (s in stats) {
      out[[length(out) + 1L]] <- data.frame(
        team = d$team, a = ids[i], b = ids[j], stat = s,
        minutes = shared_min[i, j], games = length(sh_games),
        half_a = suppressWarnings(rotation_raw(dA, s, ids[i], ids[j])),
        half_b = suppressWarnings(rotation_raw(dB, s, ids[i], ids[j])),
        stringsAsFactors = FALSE)
    }
  }
  res <- if (length(out)) do.call(rbind, out) else NULL
  attr(res, "n_games") <- nrow(gtab)
  attr(res, "n_stints") <- nrow(d$stints)
  res
}

# ------------------------------------------------------------------------------
# Tables
# ------------------------------------------------------------------------------
rfs_band_label <- function(edges) {
  hi <- c(edges[-1L], Inf)
  vapply(seq_along(edges), function(k) {
    if (is.infinite(hi[k])) sprintf("%g+", edges[k])
    else if (edges[k] == 0) sprintf("<%g", hi[k])
    else sprintf("%g-%g", edges[k], hi[k])
  }, character(1))
}

rfs_stat_table <- function(p, edges, min_pairs) {
  p <- p[is.finite(p$half_a) & is.finite(p$half_b), , drop = FALSE]
  band0 <- findInterval(p$minutes, edges)
  counts <- tabulate(band0, nbins = length(edges))
  kept <- rfs_merge_bands(edges, counts, min_pairs)
  band <- findInterval(p$minutes, kept)
  rows <- lapply(seq_along(kept), function(k) {
    sel <- band == k
    br <- rfs_band_r(p$half_a[sel], p$half_b[sel])
    data.frame(band = rfs_band_label(kept)[k], lower = kept[k], pairs = br[["n"]],
               r = br[["r"]], r_lo = br[["lo"]], r_hi = br[["hi"]],
               reliability = rfs_spearman_brown(br[["r"]]), stringsAsFactors = FALSE)
  })
  tab <- do.call(rbind, rows)
  attr(tab, "merged") <- setdiff(edges, kept)
  tab
}

# ------------------------------------------------------------------------------
# Main
# ------------------------------------------------------------------------------
rfs_main <- function(args) {
  opt <- function(name, default) {
    hit <- grep(paste0("^--", name, "="), args, value = TRUE)
    if (length(hit)) sub(paste0("^--", name, "="), "", hit[length(hit)]) else default
  }
  pos <- args[!grepl("^--", args)]
  if (length(pos) != 1L) stop("usage: Rscript tools/rotation_floor_study.R [--export] <stints_dir>")
  dir <- pos[[1]]
  bands <- as.numeric(strsplit(opt("bands", "100,200,300,450,600,800"), ",")[[1]])
  edges <- c(0, sort(bands))
  min_pairs <- as.integer(opt("min-pairs", "30"))
  threshold <- as.numeric(opt("threshold", "0.5"))
  fb_threshold <- as.numeric(opt("fallback-threshold", "0.25"))
  fb_min <- as.numeric(opt("fallback-min", if (exists("ROTATION_FLOOR_MINUTES_DEFAULT"))
    format(ROTATION_FLOOR_MINUTES_DEFAULT) else "300"))

  if ("--export" %in% args) {
    source("build_rotation_events.R")
    season <- as.integer(opt("season", "2026"))
    inputs <- load_rotation_inputs(season)
    rs <- inputs$box[as.integer(inputs$box$season_type) == 2L, ]
    # The 30 NBA teams: All-Star exhibition sides (one or two games) are left out.
    gp <- tapply(as.character(rs$game_id), fix_abbr(rs$team_abbreviation), function(g) length(unique(g)))
    teams <- sort(names(gp)[gp >= 20])
    for (tm in teams) {
      r <- export_rotation_stints(tm, season, dir, inputs = inputs)
      cat(sprintf("exported %s: %d games, %d stints, %d excluded\n", tm, r$games, r$stints, nrow(r$excluded)))
    }
  }

  files <- sort(list.files(dir, pattern = "_stints_.*\\.json$", full.names = TRUE))
  if (!length(files)) stop("no stints files in ", dir)
  has_stints <- vapply(files, function(f) length(jsonlite::fromJSON(f, simplifyVector = FALSE)$stints) > 0,
                       logical(1))
  if (any(!has_stints))
    cat("skipping file(s) with no stints:", paste(basename(files[!has_stints]), collapse = ", "), "\n")
  files <- files[has_stints]
  per_team <- lapply(files, function(f) { cat("reading", basename(f), "\n"); rfs_team_pairs(f) })
  n_games <- sum(vapply(per_team, function(x) attr(x, "n_games"), numeric(1)))
  n_stints <- sum(vapply(per_team, function(x) attr(x, "n_stints"), numeric(1)))
  pairs <- do.call(rbind, per_team)
  seasons <- unique(sub("^.*_stints_(.*)\\.json$", "\\1", basename(files)))
  n_pairs <- nrow(unique(pairs[, c("team", "a", "b")]))

  cat(sprintf("\nRotation floor study: season %s, %d team files, %d team-games, %d stints, %d pairs with 2+ shared games\n",
              paste(seasons, collapse = ","), length(files), n_games, n_stints, n_pairs))
  cat(sprintf("Bands (shared minutes): %s; min pairs per band %d; reliability threshold %.2f, fallback %.2f (floor >= %g)\n",
              paste(rfs_band_label(edges), collapse = ", "), min_pairs, threshold, fb_threshold, fb_min))

  min_floor <- if (exists("ROTATION_FLOOR_MINUTES_MIN")) ROTATION_FLOOR_MINUTES_MIN else 100
  floors <- list()
  for (s in ROTATION_STATS) {
    tab <- rfs_stat_table(pairs[pairs$stat == s, ], edges, min_pairs)
    fr <- rfs_floor_rule(tab$lower, tab$reliability, threshold, fb_threshold, fb_min, min_floor)
    floors[[s]] <- fr
    cat(sprintf("\n== %s ==\n", s))
    if (length(attr(tab, "merged")))
      cat(sprintf("   merged sparse band edge(s): %s\n", paste(attr(tab, "merged"), collapse = ", ")))
    cat(sprintf("   %-9s %6s %7s %17s %12s\n", "band", "pairs", "r", "90% CI of r", "reliability"))
    for (k in seq_len(nrow(tab)))
      cat(sprintf("   %-9s %6d %7.3f   [%6.3f, %6.3f] %12.3f\n", tab$band[k], as.integer(tab$pairs[k]),
                  tab$r[k], tab$r_lo[k], tab$r_hi[k], tab$reliability[k]))
    cat(sprintf("   floor by rule: %g (tier %s)\n", fr$floor, fr$tier))
  }
  cat("\nSummary: floor in shared minutes (tier a = reliability >= threshold, b = fallback, c = top band)\n")
  for (s in ROTATION_STATS) cat(sprintf("  %-12s %5g  tier %s\n", s, floors[[s]]$floor, floors[[s]]$tier))
  invisible(list(pairs = pairs, floors = floors))
}

if (sys.nframe() == 0L) {
  if (file.exists("config.R")) source("config.R")
  source("rotation_models.R")
  rfs_main(commandArgs(trailingOnly = TRUE))
}
