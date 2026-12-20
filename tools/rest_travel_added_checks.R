# ==============================================================================
# tools/rest_travel_added_checks.R - checks added after review of PR 574
# (NBA_analytics#570). ADDED AFTER THE HOLDOUT WAS SCORED; THEY DECIDE NOTHING.
# Reads only committed outputs (docs/research/rest_travel_*) plus the study's own
# cache (cache/rt/fit_objects.rds, cache/rt/tg_*.rds) and the box-score cache.
# Scores no new forecast and refits no model used for a verdict.
#
#   1. Brier pair intervals by season-week blocks and by home team-season blocks.
#   2. lambda recomputed from the committed fit-season CSV (normal equations) and
#      a binned view (second path for the headline).
#   3. Toronto 2020-21: every game at "Toronto" or whose previous game was there.
#   4. Rest days of the hand-check rows against the team box-score cache (a
#      different ESPN feed), where it has the season.
#   5. The write-up is rendered from docs/research/rest_travel_study.template.md, where each
#      figure is a key into a results JSON (tools/rest_travel_render.R). Exits 1 if the committed
#      write-up differs from the rendering or a template holds a hand-typed decimal.
#      RT_RENDER=1 writes the rendering over the write-up.
#
# Seed 570. Usage: [RT_RENDER=1] Rscript tools/rest_travel_added_checks.R
#   RT_N_BOOT (default 2000), RT_BOX (default ../../box_scores_cache.rds)
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source(file.path("R", "atomic_write.R"))
source("R/rest_travel.R")
SEED <- 570L
N_BOOT <- as.integer(Sys.getenv("RT_N_BOOT", "2000"))
OUT <- file.path("docs", "research")
BOX <- Sys.getenv("RT_BOX", file.path("..", "..", "box_scores_cache.rds"))
VAR <- c("rest", "travel", "both", "prod_own", "prod_addon", "prod_scaled", "prod_refit")
res <- list(issue = 570L, note = "added after the holdout was scored; decides nothing", n_boot = N_BOOT)

# ---- 1. Brier pairs by season-week and home team-season ---------------------------------
pairs <- function(f, keep, label) {
  g <- utils::read.csv(file.path(OUT, f), stringsAsFactors = FALSE)
  g <- g[keep(g), ]
  y <- g$home_win
  D <- sapply(VAR, function(v) (g[[v]] - y)^2 - (g$ref - y)^2)
  wk <- paste(g$season, format(as.Date(g$game_date), "%G-%V"))
  ts <- paste(g$season, g$home)
  do.call(rbind, lapply(list(season_week = wk, home_team_season = ts), function(cl) {
    b <- rt_boot_means(D, cl, N_BOOT, seed = SEED)
    nm <- if (identical(cl, wk)) "season_week" else "home_team_season"
    data.frame(set = label, block = nm, blocks = length(unique(cl)), variant = VAR, games = nrow(g),
               brier_diff = colMeans(D), lo = apply(b, 2, rt_q95)[1, ], hi = apply(b, 2, rt_q95)[2, ], row.names = NULL)
  }))
}
res$brier_pairs <- rbind(
  pairs("rest_travel_games_fit.csv", function(g) g$season_type == 2, "fit_loso_regular_all"),
  pairs("rest_travel_games_holdout.csv", function(g) g$season_type == 2 & g$season %in% c(2025, 2026), "holdout_regular_all"))

# ---- 2. lambda from the committed CSV, and binned -----------------------------------------
g <- utils::read.csv(file.path(OUT, "rest_travel_games_fit.csv"), stringsAsFactors = FALSE)
g <- g[g$season_type == 2, ]
X <- cbind(1, g$dA, g$S)
beta <- solve(crossprod(X), crossprod(X, g$margin))
bins <- cut(g$S, c(-Inf, -0.005, 0.995, 1.995, 2.995, Inf))
r0 <- g$margin - cbind(1, g$dA) %*% solve(crossprod(cbind(1, g$dA)), crossprod(cbind(1, g$dA), g$margin))
bt <- data.frame(bin = levels(bins), games = as.vector(table(bins)), mean_S = as.vector(tapply(g$S, bins, mean)),
                 mean_adjusted_margin = as.vector(tapply(r0, bins, mean)))
w <- bt$games
slope_bins <- sum(w * (bt$mean_S - weighted.mean(bt$mean_S, w)) * (bt$mean_adjusted_margin - weighted.mean(bt$mean_adjusted_margin, w))) /
  sum(w * (bt$mean_S - weighted.mean(bt$mean_S, w))^2)
res$lambda_second_path <- list(games = nrow(g), lambda_normal_equations_from_csv = beta[3],
                               binned = bt, lambda_from_five_bins = slope_bins)

# ---- 3. Toronto 2020-21, extended --------------------------------------------------------------
fo <- readRDS(file.path("cache", "rt", "fit_objects.rds"))
G <- fo$G; dA <- fo$dA
reg <- G$season_type == 2L
tor <- G$season == 2021L & (G$home == "TOR" | G$h_prev_venue %in% "TOR" | G$a_prev_venue %in% "TOR")
k <- reg & !tor
Xk <- cbind(intercept = 1, dA = dA[k], S = G$S[k])
bk <- rt_boot_coef(Xk, G$margin[k], G$game_id[k], N_BOOT, seed = SEED)
res$toronto_extended <- list(games_left_out = sum(reg & tor), games = sum(k),
                             lambda = unname(stats::lm.fit(Xk, G$margin[k])$coefficients[3]), lambda_game = rt_q95(bk[, "S"]))

# ---- 4. rest days against the team box-score cache ------------------------------------------
hc <- utils::read.csv(file.path(OUT, "rest_travel_handcheck.csv"), stringsAsFactors = FALSE)
box <- readRDS(BOX)
res$handcheck_box <- tryCatch({
  b <- data.frame(season = as.integer(box$season), date = as.Date(box$game_date), team = as.character(box$team_abbreviation),
                  stype = as.integer(box$season_type), stringsAsFactors = FALSE)
  b <- b[!duplicated(b), ]
  out <- do.call(rbind, lapply(seq_len(nrow(hc)), function(i) {
    x <- b[b$season == hc$season[i] & b$team == hc$team[i] & b$stype %in% c(2L, 3L), ]
    if (!nrow(x)) return(data.frame(row = i, season = hc$season[i], team = hc$team[i], in_box = FALSE, box_prev = NA, box_rest = NA, study_rest = hc$rest[i], agree = NA))
    p <- max(x$date[x$date < as.Date(hc$game_date[i])])
    data.frame(row = i, season = hc$season[i], team = hc$team[i], in_box = TRUE, box_prev = format(p),
               box_rest = as.numeric(as.Date(hc$game_date[i]) - p) - 1, study_rest = hc$rest[i],
               agree = (as.numeric(as.Date(hc$game_date[i]) - p) - 1) == hc$rest[i])
  }))
  out
}, error = function(e) data.frame(error = conditionMessage(e)))

# ---- 4b. counts the write-up states in words, derived from the committed results -------------
S <- fromJSON(file.path(OUT, "rest_travel_study_results.json"), simplifyVector = TRUE)
H <- fromJSON(file.path(OUT, "rest_travel_holdout_results.json"), simplifyVector = TRUE)
NAMES <- c(d_k_miles = "distance", d_tz_east = "east time zone", d_tz_west = "west time zone",
           d_alt_b2b = "altitude on a back-to-back", d_alt_rested = "altitude rested", d_b2b = "back-to-back")
outside <- function(cm) { o <- cm$production < cm$game_lo | cm$production > cm$game_hi
  list(count = sum(o), names = paste(NAMES[cm$component[o]], collapse = ", "),
       games = paste(cm$games_nonzero[o], collapse = ", ")) }
se <- S$season_effects; w <- se$visitor_b2b_hi - se$visitor_b2b_lo
ew <- S$era_effects$visitor_b2b_date_hi - S$era_effects$visitor_b2b_date_lo
tam <- hc$season == 2021L & (hc$venue %in% "TOR" | hc$prev_venue %in% "TOR") & hc$miles > 0
res$derived <- list(
  fit_components_outside = outside(S$term_size$components),
  holdout_components_outside = outside(H$term_size_holdout$components),
  season_gap_width_min = min(w), season_gap_width_max = max(w),
  era_gap_width_min = min(ew), era_gap_width_max = max(ew),
  handcheck_rows = nrow(hc), handcheck_tampa_miles_rows = sum(tam),
  verdict_variants = nrow(H$verdicts), binned_slope_bins = nrow(res$lambda_second_path$binned))
wj <- function(x, path) write(toJSON(x, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), path)
wj(res, file.path(OUT, "rest_travel_added_checks.json"))
message("added checks written")

# ---- 5. the write-up is rendered from its template: every result figure is a JSON key --------
# The same check runs without any cache in tests/test_rest_travel_render.R.
source(file.path("tools", "rest_travel_render.R"))
TEMPLATE <- file.path(OUT, "rest_travel_study.template.md")
WRITEUP <- file.path(OUT, "rest_travel_study.md")
if (identical(Sys.getenv("RT_RENDER"), "1")) { write_lines_atomic(sub("\n$", "", rt_render(TEMPLATE, OUT)$text), WRITEUP); message("write-up rendered: ", WRITEUP) }
ck <- rt_check_writeup(TEMPLATE, WRITEUP, OUT)
PRT <- file.path(OUT, "rest_travel_pr_body.template.md")
if (file.exists(PRT)) {
  pr <- rt_render(PRT, OUT); write_lines_atomic(sub("\n$", "", pr$text), file.path("cache", "pr-body.md"))
  ck$problems <- c(ck$problems, rt_template_problems(PRT))
  message(sprintf("PR body rendered to cache/pr-body.md: %d figures from JSON keys", pr$figures))
}
if (length(ck$problems)) { cat("WRITE-UP CHECK FAILED:\n", paste(ck$problems, collapse = "\n "), "\n"); quit(status = 1) }
cat(sprintf("write-up check: %d figures, each read from its JSON key; write-up equals its rendering; no hand-typed decimal; no number word two to twelve, half, once or twice outside the phrase list (typed integers and words such as one, both, none are not checked)\n", ck$figures))
