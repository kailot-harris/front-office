# ==============================================================================
# tools/live_wp_refit_check.R
# Can a simple refit fix the in-game win probability's overconfidence?
# (front-office#401 follow-up; the finding is in docs/live_wp_refit_check.md)
#
# Three candidate fixes, each scored leave-one-season-out on the 2019-2025
# back-test (fit on six seasons, score the seventh):
#   - live sigma: sigma raised, margin scaled with it so tip-off still equals
#     the pre-game probability (the shared pregameMargin() rule does this);
#   - temperature: z multiplied by t (tip-off value moves off the pre-game one);
#   - margin shrink: m multiplied by k (tip-off value moves too).
# Then 2026 with the site's own pre-game numbers, split by projection_basis.
#
# Usage: Rscript tools/live_wp_refit_check.R
#   Inputs as tools/derive_live_wp.R ($WNBA_PBP_CACHE, $WNBA_TEAM_BOX), plus
#   $WNBA_PBP_SEASON_RDS for the 2026 play-by-play (default: wehoop download).
#   Reads only; writes docs/live_wp_refit_check.md.
# ==============================================================================

if (sys.nframe() == 0L) local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (length(f)) setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
})
source("tools/derive_live_wp.R")

SIGMA_REFIT_GRID <- seq(12, 20, 0.1)
TEMPERATURE_GRID <- seq(0.6, 1.1, 0.01)
SHRINK_GRID <- seq(0.3, 1.2, 0.05)

calibration_gap <- function(w, y) {
  t <- calibration_table(w, y)
  100 * sum(t$plays * abs(t$mean_predicted - t$observed), na.rm = TRUE) / sum(t$plays)
}

# Leave-one-season-out on the back-test. Fits use every third moment of the six
# training seasons (moments within a game are near-duplicates); scores use all.
refit_loso <- function(mo) {
  a <- possession_points(mo$state, WNBA_LIVE_POINTS_PER_POSSESSION, WNBA_LIVE_OFFENSIVE_REBOUND_RATE)
  m <- unname(live_margin(mo, WNBA_MARGIN_SIGMA))
  wp <- function(i, s = WNBA_MARGIN_SIGMA, k = 1) {
    live_home_wp_in(mo$lead[i], mo$period_number[i], mo$clock_sec[i], k * m[i] * s / WNBA_MARGIN_SIGMA, s, a[i])
  }
  z0 <- stats::qnorm(pmin(pmax(wp(seq_len(nrow(mo))), 1e-12), 1 - 1e-12))
  best <- function(grid, f, i) grid[which.min(vapply(grid, function(g) log_loss(f(g, i), mo$y[i]), numeric(1)))]
  rows <- lapply(sort(unique(mo$season)), function(yr) {
    tri <- which(mo$season != yr)
    tri <- tri[seq(1, length(tri), 3)]
    te <- which(mo$season == yr)
    y <- mo$y[te]
    s <- best(SIGMA_REFIT_GRID, function(g, i) wp(i, s = g), tri)
    t <- best(TEMPERATURE_GRID, function(g, i) stats::pnorm(g * z0[i]), tri)
    k <- best(SHRINK_GRID, function(g, i) wp(i, k = g), tri)
    w <- list(as_is = wp(te), sigma = wp(te, s = s), temperature = stats::pnorm(t * z0[te]), shrink = wp(te, k = k))
    data.frame(season = yr, n = length(y), sigma = s, t = t, k = k,
               brier_as_is = brier(w$as_is, y), brier_sigma = brier(w$sigma, y),
               brier_temperature = brier(w$temperature, y), brier_shrink = brier(w$shrink, y),
               gap_as_is = calibration_gap(w$as_is, y), gap_sigma = calibration_gap(w$sigma, y),
               gap_temperature = calibration_gap(w$temperature, y), gap_shrink = calibration_gap(w$shrink, y))
  })
  do.call(rbind, rows)
}

# 2026 with the site's pre-game numbers (matchups_slates.json, as the curve builder
# reads them), by projection_basis.
season_2026_by_basis <- function() {
  source("build_live_wp_curves.R")
  pre <- read_pregame()
  rds <- Sys.getenv("WNBA_PBP_SEASON_RDS", "")
  raw <- as.data.frame(if (nzchar(rds)) readRDS(rds) else wehoop::load_wnba_pbp(2026L))
  tmp <- tempfile(fileext = ".rds")
  saveRDS(raw[raw$season == 2026L, ], tmp)
  old <- PBP_PATH
  PBP_PATH <<- tmp
  on.exit({ PBP_PATH <<- old; unlink(tmp) })
  p <- load_states(2026L)
  ids <- intersect(unique(p$game_id), names(pre$games))
  g <- pre$games[ids]
  site <- data.frame(game_id = ids,
                     m = vapply(g, function(x) x$predicted_margin, numeric(1)),
                     p0 = vapply(g, function(x) x$predicted_home_win_prob, numeric(1)),
                     basis = vapply(g, function(x) as.character(x$basis), character(1)))
  site$p0[is.na(site$p0)] <- live_norm_cdf(site$m[is.na(site$p0)] / WNBA_MARGIN_SIGMA)
  site$margin <- vapply(seq_len(nrow(site)), function(i) {
    pm <- live_pregame_margin(site$m[i], site$p0[i], WNBA_MARGIN_SIGMA)
    if (is.null(pm)) NA_real_ else pm$margin
  }, numeric(1))
  p <- p[p$game_id %in% site$game_id, ]
  p$f <- live_remaining_fraction(p$period_number, p$clock_sec)
  p <- p[!is.na(p$f) & p$f > 0 & p$period_number >= 1 & !(p$type_text %in% c("End Period", "End Game")), ]
  p$lead <- p$home_score - p$away_score
  i <- match(p$game_id, site$game_id)
  p$basis <- site$basis[i]
  p$p0 <- site$p0[i]
  a <- possession_points(p$state, WNBA_LIVE_POINTS_PER_POSSESSION, WNBA_LIVE_OFFENSIVE_REBOUND_RATE)
  w <- live_home_wp_in(p$lead, p$period_number, p$clock_sec, site$margin[i], WNBA_MARGIN_SIGMA, a)
  first <- !duplicated(p$game_id)
  do.call(rbind, lapply(split(seq_len(nrow(p)), p$basis), function(j) {
    gj <- j[first[j]]
    data.frame(basis = p$basis[j[1]], games = length(gj), moments = length(j),
               mean_abs_margin = mean(abs(site$margin[match(p$game_id[gj], site$game_id)])),
               pregame_brier = brier(p$p0[gj], p$y[gj]), live_brier = brier(w[j], p$y[j]),
               live_gap = calibration_gap(w[j], p$y[j]))
  }))
}

write_report <- function(loso, s26) {
  f4 <- function(x) sprintf("%.4f", x)
  f1 <- function(x) sprintf("%.1f", x)
  pooled <- function(col) sum(loso[[col]] * loso$n) / sum(loso$n)
  lines <- c(
    "# WNBA in-game win probability: can a simple refit fix the overconfidence?",
    "",
    sprintf("Generated by `tools/live_wp_refit_check.R` on %s (front-office#401 follow-up).", format(Sys.Date())),
    "",
    "## Leave-one-season-out on the 2019-2025 back-test",
    "",
    "Each season is scored with settings fitted on the other six. Brier score (lower is better) and the mean",
    "absolute calibration gap in points.",
    "",
    "| season | moments | as shipped | live sigma (fitted) | temperature (fitted) | margin shrink (fitted) |",
    "|---|---:|---:|---:|---:|---:|",
    sprintf("| %d | %s | %s (gap %s) | %s at %s (gap %s) | %s at %.2f (gap %s) | %s at %.2f (gap %s) |",
            loso$season, format(loso$n, big.mark = ","), f4(loso$brier_as_is), f1(loso$gap_as_is),
            f4(loso$brier_sigma), f1(loso$sigma), f1(loso$gap_sigma),
            f4(loso$brier_temperature), loso$t, f1(loso$gap_temperature),
            f4(loso$brier_shrink), loso$k, f1(loso$gap_shrink)),
    sprintf("| pooled | %s | %s | %s | %s | %s |", format(sum(loso$n), big.mark = ","),
            f4(pooled("brier_as_is")), f4(pooled("brier_sigma")), f4(pooled("brier_temperature")), f4(pooled("brier_shrink"))),
    "",
    "## 2026 with the site's own pre-game numbers, by projection basis",
    "",
    "| projection basis | games | moments | mean pre-game margin | pre-game Brier | in-game Brier | in-game gap |",
    "|---|---:|---:|---:|---:|---:|---:|",
    sprintf("| %s | %d | %s | %s | %s | %s | %s |", s26$basis, s26$games, format(s26$moments, big.mark = ","),
            f1(s26$mean_abs_margin), f4(s26$pregame_brier), f4(s26$live_brier), f1(s26$live_gap))
  )
  writeLines(lines, "docs/live_wp_refit_check.tables.md", useBytes = TRUE)
}

if (sys.nframe() == 0L) {
  box <- readRDS(BOX_PATH)
  box <- box[!is.na(box$team_score) & !is.na(box$opponent_team_score), ]
  games <- pregame_rating_diff(box)
  p <- load_states(c(TRAIN_SEASONS, HOLDOUT_SEASONS))
  mo <- moments(p, games, WNBA_HCA)
  loso <- refit_loso(mo)
  print(loso, digits = 4)
  s26 <- season_2026_by_basis()
  print(s26, digits = 4)
  write_report(loso, s26)
  message(">>> live_wp_refit_check: wrote docs/live_wp_refit_check.tables.md")
}
