# Write-up from results.json. Rscript tools/overconfidence_holdout_render.R [--check]
suppressPackageStartupMessages(library(jsonlite)); source("R/atomic_write.R")
H <- "docs/research/overconfidence_holdout"; R <- fromJSON(file.path(H, "results.json")); Z <- fromJSON(paste0(H, "_frozen.json")); X <- fromJSON(file.path(H, "exploratory.json")); C <- fromJSON("docs/research/overconfidence_fix/results.json"); OUT <- paste0(H, ".md")
I <- R$intervals; P <- R$parts; SE <- c("2024-25", "2025-26"); D <- "both seasons, daily"; g <- I[I$stat == "gain", ]; low <- g[round(g$lo, 4) <= 0, ]
if (!R$passes || !R$passes_weekly || R$zero_inside || R$verdict != "cannot be told apart (checks disagree)" || nrow(low) != 1 || low$check != "2024-25 alone" || low$block != "team_season") stop("the wording below is for this result only")
f <- function(x, k = 4) formatC(x, format = "f", digits = k); n <- function(x) format(x, big.mark = ","); pc <- function(x) paste0(f(100 * x, 1), "%")
p <- function(part, k, v) P[P$part == part & P$forecast == k, v]; z <- function(ch, b, st) I[I$check == ch & I$block == b & I$stat == st, ]
iv <- function(ch, b, st, dg = 4) { q <- z(ch, b, st); sprintf("%s to %s; %d blocks%s", f(q$lo, dg), f(q$hi, dg), q$blocks, if (q$optimistic) ", optimistic" else "") }
fav <- function(k) sprintf("given %s and won %s of %s (%s)", pc(p(D, k, "favorite_chance")), n(p(D, k, "favorites_won")), n(p(D, k, "games")), pc(p(D, k, "favorites_won") / p(D, k, "games")))
row <- function(a) sprintf("| %s | %s | %s | %s | %s | %s | %s | %s |", a, n(p(a, "now", "games")), f(p(a, "now", "log_loss")), f(p(a, "update", "log_loss")), f(p(a, "now", "brier")), f(p(a, "update", "brier")), f(p(a, "now", "slope"), 2), f(p(a, "update", "slope"), 2))
chk <- function(a) sprintf("| %s | %s | %s | %s | %s |", a, n(z(a, "week", "gain")$n), f(z(a, "week", "gain")$est), iv(a, "week", "gain"), iv(a, "team_season", "gain"))
XS <- X$seasons; stopifnot(XS$now_log_loss[2] > XS$home_rate_log_loss[2], XS$appeared_slope_fix[1] < XS$appeared_slope_now[1]); ci <- C$intervals; cg <- ci$est[ci$check == "main" & ci$fix == "update" & ci$stat == "gain"][1]
x <- c("# Does the player-ratings fix hold up on two seasons it has not seen?", "",
  sprintf("Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#637, step 5. Seed %s, %s resamples. Scored once at commit `%s` (%s). Rules: `overconfidence_holdout_rules.md`. Research only; nothing live changed.", Z$seed, n(Z$n_boot), substr(R$audit$source_commit, 1, 8), R$audit$run_at), "",
  sprintf("**Answer: it passes the rule set in the issue.** Over %s games of 2024-25 and 2025-26, adding this season's games to the player ratings (weight %s) lowers log-loss by **%s**, from %s to %s. The 95%% interval leaves out zero under both block choices.", n(R$audit$games_scored), Z$weight, f(R$gain), f(p(D, "now", "log_loss")), f(p(D, "update", "log_loss"))), "",
  sprintf("**The study's stricter wording is \"%s\".** \"Better\" needs every pre-set interval to leave out zero. %d of %d do. The other, 2024-25 alone by team-season, just touches it (%s). Detectable size: %s, the half-width of the wider main interval.", R$verdict, nrow(g) - 1L, nrow(g), iv("2024-25 alone", "team_season", "gain"), f(R$detectable)), "",
  sprintf("**The forecast is still overconfident.** The calibration slope goes from %s to %s, where 1 is right.", f(R$slope$now, 2), f(R$slope$fixed, 2)), "",
  sprintf("**Part of the gain comes from a weak starting point.** In 2025-26 the current forecast's log-loss (%s) was worse than giving every home team that season's home win rate, known only afterwards (%s) (exploratory).", f(XS$now_log_loss[2]), f(XS$home_rate_log_loss[2])), "",
  "## Pass or fail", "| Test, on the daily forecasts | Needed | Result | |", "|---|---|---|---|",
  sprintf("| Log-loss gain, both seasons | at least 0.001 | %s | pass |", f(R$gain)), sprintf("| Each season | not worse by more than 0.002 | gains of %s (%s) and %s (%s) | pass |", f(R$season_gains[[1]]), SE[1], f(R$season_gains[[2]]), SE[2]),
  sprintf("| Slope | closer to 1 | %s to %s | pass |", f(R$slope$now, 2), f(R$slope$fixed, 2)), "",
  sprintf("The weekly forecasts pass the same three tests: log-loss %s to %s, slope %s to %s.", f(p("both seasons, weekly", "now", "log_loss")), f(p("both seasons, weekly", "update", "log_loss")), f(p("both seasons, weekly", "now", "slope"), 2), f(p("both seasons, weekly", "update", "slope"), 2)), "",
  "## Every pre-set check of the gain", "Log-loss saved per game, with 95% intervals.", "", "| Check | Games | Gain | By week | By team-season |", "|---|---|---|---|---|", vapply(unique(I$check), chk, ""), "",
  sprintf("Slope with the fix: %s by week and %s by team-season. The current forecast: %s and %s.", iv("main", "week", "slope fixed", 2), iv("main", "team_season", "slope fixed", 2), iv("main", "week", "slope now", 2), iv("main", "team_season", "slope now", 2)), "",
  "## By part (description, no verdict)", "| Part | Games | Log-loss: current | With the fix | Brier: current | With the fix | Slope: current | With the fix |", "|---|---|---|---|---|---|---|---|", vapply(unique(P$part), row, ""), "",
  sprintf("- Favorites: the current forecast's were %s; the fix's were %s.", fav("now"), fav("update")),
  "- \"Players who appeared\" uses line-ups known only after tip-off, so it is not a forecast score.", "",
  "## Where the gain comes from (exploratory, added after the review)",
  sprintf("- With line-ups of players who appeared, the gain falls to %s. In 2024-25 the slope then does not improve (%s to %s); in 2025-26 it does (%s to %s).", f(X$appeared_gain), f(XS$appeared_slope_now[1], 2), f(XS$appeared_slope_fix[1], 2), f(XS$appeared_slope_now[2], 2), f(XS$appeared_slope_fix[2], 2)),
  sprintf("- %d of %d team-seasons and %d of %d months gain. A few teams matter a lot: without the games of the top 3, 5 or 10 team-seasons, %s, %s or %s is left. Those teams were picked after seeing the results, which overstates how fragile the gain is.", X$teams$gaining, X$teams$total, X$months$gaining, X$months$total, f(X$teams$left[["3"]], 3), f(X$teams$left[["5"]], 3), f(X$teams$left[["10"]], 3)), "",
  "## Limits",
  "- These are rebuilt forecasts. Line-ups come from earlier games, with no injury news, so the live forecast may gain less or more.",
  sprintf("- The gain is larger than the %s on the choosing seasons, and it varies a lot by season. Do not expect this exact size live.", f(cg)),
  sprintf("- Weight %s was the largest of the four tried, so the best weight may be higher. That needs a new study, and these two seasons can no longer serve as its unseen test.", Z$weight),
  "- Home win shares and simple models' scores for these seasons were already seen (kailot-harris/NBA_analytics#561), and the live settings may have been chosen with these seasons in view.",
  "- 2025-26: one game has no play-by-play, and 9 team-games have fewer than 235 recorded minutes. Nothing was filled in.", "",
  "## How it was checked",
  "- Rules, settings and code were committed before any forecast for these seasons was rebuilt or scored. The hashes of the forecasts and ratings were committed before scoring. The scoring script refuses a second run.",
  "- The full path was first rehearsed on 2022-23 and 2023-24, and gave the scores already committed for them. The script and output were committed later, from a rerun, because the review asked for the evidence (`overconfidence_holdout/rehearsal.log`).",
  "- The new ratings were proved without results: stored ratings and win chances reproduced on every date, and the live functions matched on two dates a season (`overconfidence_holdout_inputs.json`).",
  "- A second calculation in Python rebuilt the fix from raw box scores on 10 dates, and recomputed every forecast, score and main interval (`overconfidence_holdout/second.log`). Its export script lacked four columns, which were added after the run; that script does not feed the result.",
  "- An independent review rebuilt both forecasts for every game, daily and weekly, and found no leak (`overconfidence_holdout_review.md`).",
  "- The front-office fabrication guard does not scan this study's files, because they write no published data: **not scanned**.",
  "- Not checked: the possession, shot and team-profile ratings and the travel and rest figure were taken as stored.", "", "Data: SportsDataverse (sportsdataverse.org), CC BY 4.0.")
x <- unname(x)
if ("--check" %in% commandArgs(TRUE)) { if (!identical(readLines(OUT, encoding = "UTF-8"), x)) stop("write-up differs from the results"); cat("write-up matches\n") } else write_lines_atomic(x, OUT)
