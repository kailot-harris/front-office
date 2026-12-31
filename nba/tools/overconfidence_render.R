# Write-up from results.json. Rscript tools/overconfidence_render.R [--check]
suppressPackageStartupMessages(library(jsonlite)); source("R/atomic_write.R")
R <- fromJSON("docs/research/overconfidence/results.json"); OUT <- "docs/research/overconfidence.md"
I <- R$intervals; f <- function(x, k = 2) formatC(x, format = "f", digits = k); n <- function(x) format(x, big.mark = ",")
ci <- function(stat, block, k) { z <- I[I$check == "main" & I$stat == stat & I$block == block, ]; sprintf("%s to %s; %d %s", f(z$lo, k), f(z$hi, k), z$blocks, if (block == "week") "week blocks" else "team-season blocks") }
est <- function(stat, k) f(I$est[I$check == "main" & I$stat == stat][1], k)
row <- function(z) sprintf("| %s | %s | %s | %s (%s to %s; %d) | %s to %s; %d | %s | %s |", z$part, n(z$games), n(z$home_wins), f(z$slope), f(z$lo_week), f(z$hi_week), z$weeks, f(z$lo_team), f(z$hi_team), z$team_seasons, f(z$log_loss, 3), f(z$brier, 3))
tab <- function(d) c("| Part | Games | Home wins | Slope (by week; blocks) | By team-season; blocks | Log-loss | Brier |", "|---|---|---|---|---|---|---|", vapply(seq_len(nrow(d)), function(i) row(d[i, ]), ""))
s <- I[I$stat == "slope", ]
x <- c("# Were past seasons' forecasts overconfident too?", "",
  sprintf("Skill: %s. Issue: %s. Seed %s, %s resamples. Scored once at commit `%s`. Research only; not pushed.", R$settings$skill, R$settings$issue, R$settings$seed, n(R$settings$n_boot), substr(R$audit$source_commit, 1, 8)), "",
  sprintf("**Answer.** Yes. Today's method, rebuilt for past seasons, gave win chances that were too extreme: calibration slope **%s** (%s; %s), where 1 is right. Verdict: \"%s\" 1. Gate: **%s**.", est("slope", 2), ci("slope", "week", 2), ci("slope", "team_season", 2), R$verdict$slope, R$gate), "",
  sprintf("**This is not the size of the live forecast's fault.** The rebuild takes rosters from earlier games and has no injury news. The reviewer found that with the players who actually appeared, the slope is higher but still below 1 (see `overconfidence_review.md`)."), "",
  "## Does it get worse during a season?",
  sprintf("- Slope, change per 30 days: %s (%s; %s): %s.", est("slope_change_30d", 3), ci("slope_change_30d", "week", 3), ci("slope_change_30d", "team_season", 3), R$verdict$slope_change_30d),
  sprintf("- Excess log-loss, change per 30 days: %s (%s; %s): %s.", est("excess_log_loss_change_30d", 4), ci("excess_log_loss_change_30d", "week", 4), ci("excess_log_loss_change_30d", "team_season", 4), R$verdict$excess_log_loss_change_30d),
  "- That is not proof of no change. Changes larger than the ones that matter could be missed, and a sudden step was not tested.", "",
  "## By season", tab(R$by_season), "", "Some seasons taken alone include 1 by team-season, so a single season is not proof.", "",
  "## Parts of the season, and weekly forecasts", tab(R$parts), "",
  "## Checks", sprintf("The slope stays below 1 in all %d pre-set checks under both block choices; its estimate runs from %s to %s and the highest interval end is %s.", length(unique(s$check)), f(min(s$est)), f(max(s$est)), f(max(s$hi))),
  "The main slope, its intervals, each season's slope and the log-loss were computed again in Python with no shared scoring function (`overconfidence/second.log`). An independent reviewer recomputed them a third time.", "",
  "## Limits", "- Reconstructions, not forecasts made at the time.", "- Settings chosen with later seasons in view can flatter past seasons and hide overconfidence (`overconfidence_settings.md`).",
  "- The matching check's repairs were partly fitted to this season, and it had no independent review.", "- 2023-24 shot windows are partly out of date order, and possession ratings vary less than in this season's rebuild for a reason not found.",
  "- The data gaps are listed in `overconfidence_rules.md`.", "- 2024-25 and 2025-26 were not scored.", "", "Data: SportsDataverse (sportsdataverse.org), CC BY 4.0.")
if ("--check" %in% commandArgs(TRUE)) { if (!identical(readLines(OUT, encoding = "UTF-8"), x)) stop("write-up differs from the results"); cat("write-up matches\n") } else write_lines_atomic(x, OUT)
