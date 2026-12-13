# ==============================================================================
# tools/backfill_forecast_factors.R  (front-office#321, WM-2)
#
# Writes web/public/data/forecast_factors.json for a season whose
# matchups_slates.json is already published (and frozen), without re-running
# build_matchups_dataset.R, which would rewrite matchups_slates.json.
#
# Reads the same inputs the stage read, and NOTHING newer:
#   web/public/data/matchups_slates.json   - the published forecasts (basis, margin,
#                                            probability, team names, game ids).
#   cache/prediction_accuracy_log.rds      - the logged model terms (contrib_*), joined
#                                            on date + home + away exactly as the stage does.
#   cache/projected_wnba_standings.rds     - Net_Rating, basis (B).
# and refuses to write if those inputs do not reproduce every published margin
# (a changed log or ratings file would explain a different forecast).
#
# generated_at is the matchups file's generated_at: the factors are the terms of
# the forecasts written then. backfilled_at records when this file was made.
#
# Usage: Rscript tools/backfill_forecast_factors.R [--dry-run]
# ==============================================================================

local({
  a <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", a[grepl("^--file=", a)])
  root <- if (length(f) == 1 && file.exists(f)) dirname(dirname(normalizePath(f, winslash = "/"))) else getwd()
  while (!file.exists(file.path(root, "config.R")) && dirname(root) != root) root <- dirname(root)
  setwd(root)
})
suppressPackageStartupMessages(library(jsonlite))
source("logging_utils.R")
source("config.R")
source("forecast_factors.R")

dry_run <- "--dry-run" %in% commandArgs(trailingOnly = TRUE)

ms <- fromJSON(WEB_JSON_MATCHUPS_SLATES, simplifyVector = FALSE)
m <- do.call(rbind, lapply(ms$matchups, function(x) data.frame(
  game_id = x$game_id, game_date = x$game_date,
  home_team = x$home_team, away_team = x$away_team,
  home_team_name = x$home_team_name, away_team_name = x$away_team_name,
  has_prediction = isTRUE(x$has_prediction),
  projection_basis = if (is.null(x$projection_basis)) NA_character_ else x$projection_basis,
  projected_margin = if (is.null(x$projected_margin)) NA_real_ else x$projected_margin,
  home_win_prob = if (is.null(x$home_win_prob)) NA_real_ else x$home_win_prob,
  stringsAsFactors = FALSE)))
cat(sprintf(">>> %s: %d games, %d with a forecast (generated_at %s)\n",
            basename(WEB_JSON_MATCHUPS_SLATES), nrow(m), sum(m$has_prediction), ms$generated_at))

# Basis (B) ratings, by full team name (the stage's crosswalk maps abbreviation -> this name).
st <- as.data.frame(readRDS(file.path(CACHE_DIR, "projected_wnba_standings.rds")))
net <- setNames(as.numeric(st$Net_Rating), as.character(st$Team))
m$home_net <- unname(net[m$home_team_name])
m$away_net <- unname(net[m$away_team_name])

# Logged model terms: the stage's join (non-synthetic rows in the season window,
# key date + home + away, first row per key by date).
pl <- as.data.frame(readRDS(file.path(CACHE_DIR, "prediction_accuracy_log.rds")))
pl$game_date <- as.Date(as.character(pl$game_date))
if ("is_synthetic" %in% names(pl)) pl <- pl[!(!is.na(pl$is_synthetic) & pl$is_synthetic), ]
pl <- pl[pl$game_date >= as.Date(ms$season_start) & pl$game_date <= as.Date(ms$season_end), ]
pl <- pl[order(pl$game_date), ]
pl$join_key <- paste(format(pl$game_date), pl$home_team, pl$away_team)
pl <- pl[!duplicated(pl$join_key), ]
key <- paste(m$game_date, m$home_team, m$away_team)
idx <- match(key, pl$join_key)
for (k in FF_LOGGED_TERMS) m[[k]] <- suppressWarnings(as.numeric(pl[[k]][idx]))
m$logged_margin <- suppressWarnings(as.numeric(pl$predicted_margin[idx]))

# The inputs must reproduce what was published.
b <- m$has_prediction & m$projection_basis == "team_rating_differential"
rb <- round((m$home_net - m$away_net) + WNBA_HCA, 2)
bad_b <- which(b & (is.na(rb) | abs(rb - m$projected_margin) > 0.005))
a <- m$has_prediction & m$projection_basis == "logged_model"
bad_a <- which(a & (is.na(m$logged_margin) | abs(round(m$logged_margin, 2) - m$projected_margin) > 0.005))
cat(sprintf(">>> inputs reproduce published margins: rating differential %d/%d, logged model %d/%d\n",
            sum(b) - length(bad_b), sum(b), sum(a) - length(bad_a), sum(a)))
if (length(bad_b) || length(bad_a)) {
  print(m[c(bad_b, bad_a), c("game_id", "game_date", "home_team", "away_team", "projection_basis", "projected_margin")])
  stop("The cached inputs do not reproduce the published forecasts; refusing to write factors for them.")
}
# Use the logged margin itself (4 dp) for basis (A), as the stage does before rounding.
m$projected_margin[a] <- m$logged_margin[a]

payload <- build_forecast_factors_payload(m, generated_at = ms$generated_at, season = ms$season,
                                          hca = WNBA_HCA, sigma = WNBA_MARGIN_SIGMA)
payload$backfilled_at <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

rec <- reconcile_forecast_factors(fromJSON(toJSON(payload, auto_unbox = TRUE, na = "null", null = "null", digits = NA),
                                           simplifyVector = FALSE),
                                  ms$matchups, sigma = WNBA_MARGIN_SIGMA)
print(table(rec$status))
if (any(!rec$status %in% c("ok", "no_factors"))) {
  print(rec[!rec$status %in% c("ok", "no_factors"), ])
  stop("Factors do not reconcile with the published forecasts; nothing written.")
}
if (dry_run) {
  cat(">>> --dry-run: nothing written\n")
} else {
  write_forecast_factors(payload, WEB_JSON_FORECAST_FACTORS)
  cat(sprintf(">>> Wrote %s (%d forecast games, %d with factors)\n", WEB_JSON_FORECAST_FACTORS,
              length(payload$games), sum(rec$status == "ok")))
}
