# ==============================================================================
# tools/check_forecast_factors.R  (front-office#321, WM-2)
#
# Reconciles the published "Why the model said this" factors with the published
# forecasts, for every game in matchups_slates.json that has one:
#   - the game has an entry in forecast_factors.json, same teams, same
#     home_win_probability as matchups_slates.json;
#   - its factors are well formed and largest first;
#   - the signed sizes add up to projected_margin (within 0.006 points: the
#     published margin has 2 decimals), and pnorm(sum / margin_sigma) is the
#     published home win probability (within 0.0006: it has 3-4 decimals).
# A game with no factors is allowed only with a no_factors_reason (the block
# then says "No breakdown for this game."); each is listed.
#
# Exit status 1 on any failure. Usage: Rscript tools/check_forecast_factors.R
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

ms <- fromJSON(WEB_JSON_MATCHUPS_SLATES, simplifyVector = FALSE)
ff <- fromJSON(WEB_JSON_FORECAST_FACTORS, simplifyVector = FALSE)
sigma <- as.numeric(ff$margin_sigma)
if (!isTRUE(all.equal(sigma, as.numeric(ms$provenance$margin_sigma))))
  stop("forecast_factors.json margin_sigma differs from matchups_slates.json's")

rec <- reconcile_forecast_factors(ff, ms$matchups, sigma = sigma)
reasons <- vapply(ff$games, function(g) if (is.null(g$no_factors_reason)) NA_character_ else g$no_factors_reason, "")
names(reasons) <- vapply(ff$games, function(g) as.character(g$game_id), "")
no_f <- rec$status == "no_factors"
unexplained <- rec$game_id[no_f & is.na(reasons[rec$game_id])]

cat(sprintf("Forecast games: %d\n", nrow(rec)))
cat(sprintf("  reconciled (factors add up to the margin and the win probability): %d\n", sum(rec$status == "ok")))
for (b in sort(unique(rec$basis[rec$status == "ok"])))
  cat(sprintf("    %-26s %d\n", b, sum(rec$status == "ok" & rec$basis == b)))
cat(sprintf("  no factors, with a reason: %d\n", sum(no_f) - length(unexplained)))
for (i in which(no_f)) cat(sprintf("    %s %s %s: %s\n", rec$game_id[i], rec$game_date[i], rec$basis[i], reasons[[rec$game_id[i]]]))
ok_rows <- rec$status == "ok"
if (any(ok_rows)) cat(sprintf("  largest |margin diff| %.4f pts, largest |probability diff| %.5f\n",
                              max(abs(rec$margin_diff[ok_rows])), max(abs(rec$prob_diff[ok_rows]))))
fail <- rec[!rec$status %in% c("ok", "no_factors"), ]
extra <- setdiff(names(reasons), rec$game_id)
if (nrow(fail) || length(unexplained) || length(extra)) {
  if (nrow(fail)) { cat("FAILED:\n"); print(fail) }
  if (length(unexplained)) cat("No factors and no reason:", paste(unexplained, collapse = ", "), "\n")
  if (length(extra)) cat("Entries for games with no forecast:", paste(extra, collapse = ", "), "\n")
  quit(status = 1)
}
cat("PASS\n")
