# Write-up from results.json. Rscript tools/overconfidence_fix_render.R [--check]
suppressPackageStartupMessages(library(jsonlite)); source("R/atomic_write.R")
R <- fromJSON("docs/research/overconfidence_fix/results.json"); X <- fromJSON("docs/research/overconfidence_fix/exploratory.json", simplifyMatrix = FALSE)   # added after the review, by tools/overconfidence_fix_explore.py
XS <- X$seasons; zero <- vapply(seq_len(nrow(XS)), function(i) XS$week[[i]][1] < 0 && XS$team[[i]][1] < 0, TRUE); OUT <- "docs/research/overconfidence_fix.md"
for (j in c("passes", "passes_weekly")) names(R[[j]]) <- names(R$verdict)   # the file keeps these in fix order, without names
names(R$over_shrinking$every_fix) <- names(R$verdict); stopifnot(identical(R$passes, R$passes_weekly), !R$weekly_disagrees)
I <- R$intervals; N <- R$intervals_now; O <- R$over_shrinking$intervals; P <- R$parts; K <- c("home", "shrink", "update"); if (R$winner != "update" || length(R$backup)) stop("the wording below is for this result only")
NM <- c(now = "Current forecast", home = "1. Home advantage", shrink = "2. Shrink the rating gap", update = "3. Player ratings with this season's games")
f <- function(x, k = 2) formatC(x, format = "f", digits = k); n <- function(x) format(x, big.mark = ","); pc <- function(x) paste0(f(100 * x, 1), "%")
iv <- function(d, k, st, b, dg) { z <- d[d$fix == k & d$stat == st & d$block == b, ]; sprintf("%s to %s", f(z$lo, dg), f(z$hi, dg)) }
m <- I[I$check == "main", ]; m0 <- N[N$check == "main", ]; e <- function(d, k, st) d$est[d$fix == k & d$stat == st][1]; p <- function(part, k, v) P[P$part == part & P$fix == k, v]
bk <- function(b) m$blocks[m$block == b][1]
main <- function(k) { d <- if (k == "now") m0 else m; sprintf("| %s | %s | %s | %s | %s | %s | %s (%s; %s) | %s |", NM[[k]], f(p("all, daily", k, "log_loss"), 4), f(p("all, daily", k, "brier"), 4), if (k == "now") "" else f(e(m, k, "gain"), 4), if (k == "now") "" else iv(m, k, "gain", "week", 4), if (k == "now") "" else iv(m, k, "gain", "team_season", 4),
  f(e(d, k, "slope")), iv(d, k, "slope", "week", 2), iv(d, k, "slope", "team_season", 2), if (k == "now") "" else sprintf("%s; \"%s\"", if (R$passes[[k]]) "passes" else "fails", R$verdict[[k]])) }
real <- function(k) sprintf("| %s | %s | %s | %s (%s; %s) | %s |", NM[[k]], f(p("players who appeared", k, "log_loss"), 4), if (k == "now") "" else sprintf("%s (%s; %s)", f(e(O, k, "gain"), 4), iv(O, k, "gain", "week", 4), iv(O, k, "gain", "team_season", 4)),
  f(e(O, k, "slope")), iv(O, k, "slope", "week", 2), iv(O, k, "slope", "team_season", 2), if (k == "now") "" else if (R$over_shrinking$every_fix[[k]]) "passes" else "fails")
ss <- R$settings; SE <- c("2019-20", "2020-21", "2021-22", "2022-23", "2023-24"); L <- R$over_shrinking$settings_if_learned_there$update$weight
seas <- function(s) sprintf("| %s | %s | %s | %s | %s |", s, n(p(s, "now", "games")), paste(vapply(names(NM), function(k) f(p(s, k, "log_loss"), 3), ""), collapse = " | "), paste(vapply(c("now", "shrink", "update"), function(k) f(p(s, k, "slope")), ""), collapse = " | "), ss$update$weight[match(s, SE)])
u <- I[I$fix == "update", ]; V <- R$winner_against_other_passing; v <- function(b) { z <- V[V$block == b, ]; sprintf("%s to %s", f(z$lo, 4), f(z$hi, 4)) }; fav <- function(k) sprintf("given %s, won %s", pc(p("all, daily", k, "favorite_chance")), pc(p("all, daily", k, "favorites_won") / R$audit$games_scored))
hw <- { z <- m[m$fix == "home" & m$stat == "gain", ]; max(z$hi - z$lo) / 2 }
x <- c("# Which one fix makes the forecast less overconfident?", "",
  sprintf("Skill: %s. Issue: %s, steps 4 and 5. Seed %s, %s resamples. Scored once at commit `%s`. Rules: `overconfidence_fix_rules.md`. Research only; not pushed, nothing live changed, holdout seasons not opened.", R$settings_used$skill, R$settings_used$issue, R$settings_used$seed, n(R$settings_used$n_boot), substr(R$audit$source_commit, 1, 8)), "",
  sprintf("**Answer.** Winner: **updating player ratings with this season's games**. Over %s games it lowers log-loss by **%s** (from %s to %s), and it %s the over-shrinking check. Verdict: \"%s\".", n(R$audit$games_scored), f(e(m, "update", "gain"), 4), f(p("all, daily", "now", "log_loss"), 4), f(p("all, daily", "update", "log_loss"), 4), R$over_shrinking$result, R$verdict$update), "",
  sprintf("**It does not cure the overconfidence.** The calibration slope goes from %s to %s, where 1 is right. It mostly picks better favorites: they were %s before, and %s after.", f(e(m0, "now", "slope")), f(e(m, "update", "slope")), fav("now"), fav("update")), "",
  sprintf("**The gain is uneven:** %s by season. In %s both intervals include zero (exploratory, added after the review).", paste(f(XS$gain, 3), collapse = ", "), paste(SE[zero], collapse = " and ")), "",
  "## The three fixes",
  sprintf("Gain is log-loss saved per game; the bar is 0.002. Intervals are 95%%, by week (%d blocks) and by team-season (%d blocks).", bk("week"), bk("team_season")), "",
  "| Forecast | Log-loss | Brier | Gain | By week | By team-season | Slope (by week; by team-season) | Bar; verdict |", "|---|---|---|---|---|---|---|---|", vapply(names(NM), main, ""), "",
  sprintf("- Fix 3 beats fix 2 by %s (by week %s; by team-season %s). The two intervals disagree, so the order of the two is not settled.", f(V$gain[1], 4), v("week"), v("team_season")),
  sprintf("- Fix 3's gain holds in all %d pre-set checks; the lowest interval end is %s. No combinations were tried, and the backup was not needed.", length(unique(u$check)), f(min(u$lo[u$stat == "gain"]), 4)),
  sprintf("- Fix 1 cannot be told apart from the current forecast; the wider interval's half-width is %s, and a true difference needs to be about %s for an 80%% chance of being seen.", f(hw, 4), f(hw * (qnorm(.975) + qnorm(.8)) / qnorm(.975), 4)),
  sprintf("- **Weekly forecasts agree:** the same two fixes pass. Fix 3 lowers weekly log-loss from %s to %s.", f(p("all, weekly", "now", "log_loss"), 4), f(p("all, weekly", "update", "log_loss"), 4)), "",
  "## Over-shrinking check: line-ups of players who actually appeared",
  "Settings stay as learned. This uses information from after tip-off, so it is not a forecast score.", "",
  "| Forecast | Log-loss | Gain (by week; by team-season) | Slope (by week; by team-season) | Check |", "|---|---|---|---|---|", vapply(names(NM), real, ""), "",
  sprintf("Fix 3 does not shrink win chances, so passing says little by itself. The useful figure is that its gain falls from %s to %s with better line-ups.", f(e(m, "update", "gain"), 3), f(e(O, "update", "gain"), 3)), "",
  "With better line-ups fix 2 goes too far: its win chances become too timid. A likely reason is that it learned to correct mistakes in the rebuilt line-ups. The rules set this check for the winner; the other fixes are shown as description.", "",
  "## By season, with the learned weight", "| Season | Games | Log-loss: current | Fix 1 | Fix 2 | Fix 3 | Slope: current | Fix 2 | Fix 3 | Weight on this season |", "|---|---|---|---|---|---|---|---|---|---|", vapply(SE, seas, ""), "",
  sprintf("In a team's first 10 games fix 3 has little to add: log-loss %s against %s (%s games). Fix 2 does better there, at %s.", f(p("a team's first 10 games", "update", "log_loss"), 3), f(p("a team's first 10 games", "now", "log_loss"), 3), n(p("a team's first 10 games", "now", "games")), f(p("a team's first 10 games", "shrink", "log_loss"), 3)), "",
  "Learned home advantage by season: ", paste0(paste(SE, f(ss$home$home), sep = " "), collapse = "; "), "",
  "Learned gap multiplier (fix 2) at the season's start, and its change per 100 days: ", paste0(sprintf("%s %s, %s", SE, f(ss$shrink$a), f(100 * ss$shrink$b)), collapse = "; "), "",
  "## Limits",
  sprintf("- The learned weight is %s in every season, the largest of the four allowed, so the best value may be higher. On line-ups of players who appeared, %s would have been picked. A wider search needs its own rules and was not run. More than half the gain comes from adding this season's games at all: over all scored games a weight of 1.5 gives %s, 3 gives %s, 6 gives %s and 12 gives %s (exploratory).", paste(unique(ss$update$weight), collapse = ", "), paste(unique(L), collapse = ", "), f(X$weights[["1.5"]], 3), f(X$weights[["3"]], 3), f(X$weights[["6"]], 3), f(X$weights[["12"]], 3)),
  sprintf("- Season by season, fix 3 always lowers log-loss, but its slope ranges from %s to %s.", f(min(vapply(SE, function(s) p(s, "update", "slope"), 0))), f(max(vapply(SE, function(s) p(s, "update", "slope"), 0)))),
  "- These are reconstructions. Rosters come from earlier games, with no injury news, so the live forecast may gain less or more.", "- Three fixes were tried and no correction was made for that. The holdout seasons are the guard.",
  "- The comparator's settings may have been chosen with these seasons in view, which can only make a fix look smaller.", "- One Suns-Warriors game (1 March 2020) appears to carry the wrong date.", "- 2024-25 and 2025-26 were not opened.", "",
  "## Before opening the holdout",
  sprintf("- Two seasons are few when season gains range from %s to %s, so a small gain in one would not be surprising.", f(min(XS$gain), 3), f(max(XS$gain), 3)),
  "- Opening them uses up the only untouched test. Settle the weight first: keep 12, or run a wider search on 2018-19 to 2023-24 under new rules. The pass rule is already set in the issue.",
  "- Home win shares and simple rating models' scores for both seasons were already seen (kailot-harris/NBA_analytics#561). This forecast has not been rebuilt or scored on them.",
  sprintf("- A pass would still leave an overconfident forecast (slope about %s here).", f(e(m, "update", "slope"))), "",
  "## How it was checked",
  "- The faster way of rebuilding ratings was proved before scoring: it gives the stored rating on every team-date, matches the live functions at weights 1.5 and 6 on two dates a season, and gives the stored win chances (`overconfidence_fix_ratings.json`).",
  "- A second calculation in Python rebuilt fix 3 from raw box scores on 30 dates, using the schedule date to decide what was already played, and recomputed the settings, forecasts, scores and intervals (`overconfidence_fix/second.log`).",
  "- A test on made-up seasons shows that later results change no earlier setting or forecast. An independent review rebuilt fix 3 on every game day and found no leak (`overconfidence_fix_review.md`).",
  "- The front-office fabrication guard passes on this branch's R files, but this study's files are **not scanned** by it, because they write no published data.",
  "- Not checked: the possession, shot and team-profile ratings and the travel and rest figure were taken as stored.", "", "Data: SportsDataverse (sportsdataverse.org), CC BY 4.0.")
x <- unlist(strsplit(paste(x, collapse = "\n"), "\n", fixed = TRUE))
if ("--check" %in% commandArgs(TRUE)) { if (!identical(readLines(OUT, encoding = "UTF-8"), x)) stop("write-up differs from the results"); cat("write-up matches\n") } else write_lines_atomic(x, OUT)
