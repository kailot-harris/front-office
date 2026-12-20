# ==============================================================================
# tools/home_advantage_render.R -- MLB-Analytics#307. Research only.
#
# Renders the write-up (and the PR body) from the committed results JSON and
# checks JSON, so every figure in them comes from those files. Templates:
#   tools/home_advantage_writeup.template.md -> docs/research/home_advantage_study.md
#   tools/home_advantage_pr_body.template.md -> path given with --pr-body <file>
# A template holds {{ R expression }} placeholders (one line each), evaluated
# with J (results), K (checks) and the formatting helpers below.
#
# Usage (repo root):
#   Rscript --vanilla tools/home_advantage_render.R                  write the write-up
#   Rscript --vanilla tools/home_advantage_render.R --pr-body <file> also write the PR body
#   Rscript --vanilla tools/home_advantage_render.R --check [--pr-body <file>]
#       re-render in memory and fail if the committed write-up (and the given
#       PR body) differ from it in any character.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
args <- commandArgs(trailingOnly = TRUE)
CHECK <- "--check" %in% args
pr_at <- match("--pr-body", args)
PR_FILE <- if (!is.na(pr_at)) args[pr_at + 1] else NA_character_

J <- jsonlite::fromJSON("docs/research/home_advantage_study_results.json", simplifyVector = FALSE)
K <- jsonlite::fromJSON("docs/research/home_advantage_study_checks.json", simplifyVector = FALSE)
if (!identical(J$settings$stage, "holdout")) stop("results JSON is not from the holdout stage")
SCRIPT_COMMIT <- K$source_commit   # recorded by tools/home_advantage_verify.R

# ---- formatting -------------------------------------------------------------------
n <- function(x) format(as.numeric(x), big.mark = ",", scientific = FALSE, trim = TRUE)
pct <- function(x, d = 1) sprintf(paste0("%.", d, "f%%"), 100 * as.numeric(x))
num <- function(x, d = 2) formatC(as.numeric(x), format = "f", digits = d)
sgn <- function(x, d = 2) { v <- as.numeric(x); paste0(ifelse(v > 0, "+", ""), formatC(v, format = "f", digits = d)) }
ci <- function(v, scale = 100, d = 1) { v <- as.numeric(unlist(v)) * scale; sprintf("[%s, %s]", formatC(v[1], format = "f", digits = d), formatC(v[2], format = "f", digits = d)) }
cipts <- function(v, d = 2) ci(v, scale = 1, d = d)
told <- function(v) { v <- as.numeric(unlist(v)); if (v[1] > 0 || v[2] < 0) "can be told apart from 0" else "cannot be told apart from 0" }
share_line <- function(b) sprintf("%s of %s (%s)", n(b$home_wins), n(b$games), pct(b$share))

season_table <- function() {
  rows <- c(J$fit$by_season, J$holdout$by_season)
  head <- c("| Season | Role | Home wins of games | Share | By game | By series | By home team-season | Mean final run diff | Mean diff after 8 (games) | Home wins with no bottom 9th |",
            "|---|---|---|---|---|---|---|---|---|---|")
  role <- function(s) if (s == 2020) "dropped (shown)" else if (s %in% unlist(J$settings$holdout_seasons)) "holdout" else "fit"
  body <- vapply(rows, function(r) sprintf("| %d | %s | %s of %s | %s | %s | %s | %s | %s | %s | %s |",
    r$season, role(r$season), n(r$home_wins), n(r$games), pct(r$share), ci(r$ci_game), ci(r$ci_series), ci(r$ci_team_season),
    sgn(r$mean_diff_final), if (is.null(r$mean_diff_after8)) "not in cached file" else sprintf("%s (%s)", sgn(r$mean_diff_after8), n(r$diff8_games)),
    if (is.null(r$home_wins_no_bottom9)) "not in cached file" else sprintf("%s of %s (%s)", n(r$home_wins_no_bottom9), n(r$home_wins_linescore_known), pct(r$home_wins_no_bottom9 / r$home_wins_linescore_known))),
    character(1))
  paste(c(head, body), collapse = "\n")
}
quality_table <- function() {
  a <- J$audit$per_season
  head <- c("| Season | Source | Rows listed (all types) | Regular-season rows | Games kept | Repeat listings dropped | Ties dropped | Not played (status) | Doubleheader games | Scheduled 7-inning | Extra-inning games | Postseason games |",
            "|---|---|---|---|---|---|---|---|---|---|---|---|")
  body <- vapply(names(a), function(s) { x <- a[[s]]
    nf <- if (length(x$not_final_status)) paste(sprintf("%s %s", unlist(x$not_final_status), names(x$not_final_status)), collapse = ", ") else "none"
    sprintf("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |", s,
            if (x$source == "api_fetch") "API fetch" else "cached ingest file", n(x$rows_listed), n(x$regular_rows), n(x$games_kept),
            n(x$duplicate_listings_dropped), n(x$ties_dropped), nf, n(x$doubleheader_games), n(x$scheduled_7_inning),
            if (x$linescore_known > 0) n(x$extra_inning_games) else "not in cached file", n(x$postseason_games)) }, character(1))
  paste(c(head, body), collapse = "\n")
}
afp_list <- function() {
  a <- J$audit$away_from_park
  by_s <- split(a, vapply(a, function(z) z$season, numeric(1)))
  paste(vapply(names(by_s), function(s) sprintf("- %s: %s", s, paste(vapply(by_s[[s]], function(z) sprintf("%s (%s)", z$venue, z$games), character(1)), collapse = ", ")), character(1)), collapse = "\n")
}
afp_total <- function(seasons = NULL) { a <- J$audit$away_from_park; if (!is.null(seasons)) a <- Filter(function(z) z$season %in% seasons, a); sum(vapply(a, function(z) z$games, numeric(1))) }
reloc_list <- function() {
  r <- J$audit$relocated
  by_t <- split(r, vapply(r, function(z) paste(z$home_name, "at", z$venue_name), character(1)))
  paste(vapply(names(by_t), function(k) sprintf("- %s: %s", k, paste(vapply(by_t[[k]], function(z) z$season, numeric(1)), collapse = ", ")), character(1)), collapse = "\n")
}
rel_table <- function(R) {
  head <- c("| Home and road games per half | Team-seasons | Split-half r | 95% interval | Spearman-Brown (2n) |", "|---|---|---|---|---|")
  body <- vapply(R$grid, function(g) sprintf("| %d | %s | %s | %s | %s |", g$n_per_half, n(g$units), num(g$r), ci(g$ci, 1, 2), num(g$spearman_brown)), character(1))
  paste(c(head, body), collapse = "\n")
}
p4_table <- function() {
  P <- J$part4
  lab <- c(C0 = "C0 production (fixed term + travel)", C1 = "C1 fixed, refitted on fit seasons", C2 = "C2 previous season's share", C3 = "C3 running figure")
  head <- c("| Candidate | Mean forecast | Brier | Brier vs C0 (x1e-4) | by game | by series | by home team-season | Log-loss vs C0 (x1e-4, by series) | Verdict |",
            "|---|---|---|---|---|---|---|---|---|")
  body <- vapply(names(lab), function(k) { x <- P[[k]]
    if (k == "C0") return(sprintf("| %s | %s | %s | reference | | | | | reference |", lab[[k]], pct(x$mean_forecast, 2), num(x$brier, 4)))
    sprintf("| %s | %s | %s | %s | %s | %s | %s | %s %s | %s |", lab[[k]], pct(x$mean_forecast, 2), num(x$brier, 4), sgn(x$diff_brier_x1e4),
            cipts(x$ci_game_x1e4), cipts(x$ci_series_x1e4), cipts(x$ci_team_season_x1e4), sgn(x$diff_logloss_x1e4), cipts(x$ci_logloss_series_x1e4), x$verdict) }, character(1))
  paste(c(head, body), collapse = "\n")
}
all_rows <- function() c(J$fit$by_season, J$holdout$by_season)
full_rows <- function() Filter(function(r) r$season != 2020, all_rows())
games_range <- function() { g <- vapply(full_rows(), function(r) r$games, numeric(1)); sprintf("%s-%s", n(min(g)), n(max(g))) }
diff8_range <- function() { v <- unlist(lapply(full_rows(), function(r) r$mean_diff_after8)); sprintf("%s to %s runs", num(min(v)), num(max(v))) }
no_b9 <- function() { r <- Filter(function(r) !is.null(r$home_wins_no_bottom9), full_rows())
  a <- sum(vapply(r, function(z) z$home_wins_no_bottom9, numeric(1))); b <- sum(vapply(r, function(z) z$home_wins_linescore_known, numeric(1)))
  sprintf("%s of %s home wins (%s)", n(a), n(b), pct(a / b)) }
sens_max_pts <- function() { base <- c(J$fit$pooled$share, J$holdout$pooled$share)
  f <- J$fit$sensitivity; h <- J$holdout$sensitivity
  d <- c(abs(vapply(f[c("with_2020", "including_away_from_park", "excluding_relocated", "excluding_scheduled_7_inning")], function(z) z$share, numeric(1)) - base[1]),
         abs(vapply(h, function(z) z$share, numeric(1)) - base[2]))
  num(100 * max(d)) }
# ties are stored as counts per season (owner decision 2026-12-19: counts only)
tie_counts <- function() vapply(J$audit$ties, function(z) { if (is.list(z)) stop("audit.ties holds game rows; run tools/home_advantage_counts_only.R"); as.numeric(z) }, numeric(1))
tie_line <- function() { t <- tie_counts(); paste(ifelse(t == 1, names(t), sprintf("%s in %s", vapply(t, n, character(1)), names(t))), collapse = ", ") }
n_ties <- function() sum(tie_counts())
sb8d_estimates <- function() paste(sprintf("%s %s", names(J$sb8d$season_estimates), vapply(J$sb8d$season_estimates, num, character(1), d = 1)), collapse = ", ")
# one season's chance SD of the home share, in points and in Elo points at the pooled share
chance_sd_pts <- function() sqrt(as.numeric(J$holdout$dispersion_all$chance_var_pts2))
chance_sd_elo <- function() { p <- as.numeric(J$fit$pooled$share); chance_sd_pts() / 100 / (log(10) / 400 * p * (1 - p)) }
# blocks behind each interval, recounted from the per-game CSV by tools/home_advantage_verify.R
blk <- function(set) { b <- K$blocks[[set]]; sprintf("%s series, %s home team-seasons", n(b$series), n(b$team_seasons)) }
# half-width of an interval on a share, in points: about the smallest gap it could show
# Detectable size: half-width of the WIDEST of an estimate's three intervals (by game,
# by series, by home team-season). Units are explicit: `unit = "share"` for intervals
# on a 0-1 share (scaled to points), `"points"` for intervals already in points,
# `"x1e4"` for Brier differences already in x1e-4. A size that is implausible for its
# unit stops the render (see ha_implausible_sizes() in the helpers).
.keys <- list(share = c("ci_game", "ci_series", "ci_team_season"), points = c("ci_game", "ci_series", "ci_team_season"),
              x1e4 = c("ci_game_x1e4", "ci_series_x1e4", "ci_team_season_x1e4"))
.block_name <- c("by game", "by series", "by home team-season")
widest <- function(x, unit) {
  k <- .keys[[unit]]; if (is.null(k)) stop("unknown unit ", unit)
  hw <- vapply(k, function(z) diff(as.numeric(unlist(x[[z]]))) / 2, numeric(1))
  if (unit == "share") { if (any(abs(unlist(x[k])) > 1)) stop("unit 'share' given an interval outside 0-1"); hw <- 100 * hw }
  if (unit == "points" && all(abs(unlist(x[k])) < 1e-6)) stop("unit 'points' given an empty interval")
  i <- which.max(hw); list(half = hw[[i]], block = .block_name[i], ci = as.numeric(unlist(x[[k[i]]])))
}
halfw <- function(x, unit, d = 1) { w <- widest(x, unit); sprintf("+/-%s %s (%s, the widest block)", num(w$half, d), if (unit == "x1e4") "x1e-4" else "points", w$block) }
# whether a value sits inside an interval
inside <- function(x, v) { v <- as.numeric(unlist(v)); if (as.numeric(x) >= v[1] && as.numeric(x) <= v[2]) "inside" else "outside" }
# largest fall over the trend's whole span that the interval on the slope still allows
trend_fall <- function(tr, key) { s <- unlist(tr$seasons); num(-as.numeric(unlist(tr[[key]]))[1] * (max(s) - min(s)), 1) }
# refitted share (C1) minus production's share (C0), in points
c1_c0_pts <- function() num(100 * (as.numeric(J$fit$part4_fit$C1_fit_share) - as.numeric(J$fit$part4_fit$C0_p0)), 2)
tune_scores <- function() { b <- J$fit$part4_fit$tune_brier; paste(sprintf("%s %s", names(b), vapply(b, num, character(1), d = 4)), collapse = ", ") }
tune_ties <- function() { b <- vapply(J$fit$part4_fit$tune_brier, as.numeric, numeric(1)); k <- names(b)[b == min(b)]; paste(k, collapse = " and ") }
post_holdout_list <- function() paste(sprintf("  - %s", unlist(K$code_changes_after_holdout)), collapse = "\n")
ledger_extra <- function() { w <- K$ledger$rows_not_study_games_why
  paste(sprintf("%s %s", vapply(w, n, character(1)), names(w)), collapse = "; ") }
# home-term sizes (Elo points, travel term held as it is) whose equal-teams share lies inside an interval
elo_of <- function(p) 400 * log10(p / (1 - p)) - as.numeric(J$part1$travel_points)
elo_range <- function(x, d = 1) { w <- widest(x, "share"); v <- w$ci; sprintf("about %s to %s", num(elo_of(v[1]), d), num(elo_of(v[2]), d)) }
# first-n-against-rest r: approximate 95% interval by the Fisher z normal approximation
# (treats team-seasons as independent; not resampled)
fisher_ci <- function(r, n) { r <- as.numeric(r); n <- as.numeric(n); z <- atanh(r); se <- 1 / sqrt(n - 3); sprintf("[%s, %s]", num(tanh(z - 1.96 * se)), num(tanh(z + 1.96 * se))) }
uncounted_list <- function() paste(vapply(K$uncounted_regular_rows, function(u)
  sprintf("  - %s: %s; %s earlier listings of games played later (%s)%s", u$season, n(u$rows), n(u$earlier_listings_of_played_games),
          if (length(u$status)) paste(sprintf("%s %s", names(u$status), vapply(u$status, n, character(1))), collapse = ", ") else "none",
          if (u$extra_listings_of_unplayed_games > 0) sprintf(", %s extra listings of games never played", n(u$extra_listings_of_unplayed_games)) else ""),
  character(1)), collapse = "\n")
uncounted_total <- function() n(sum(vapply(K$uncounted_regular_rows, function(u) u$rows, numeric(1))))
yes_no <- function(x) if (isTRUE(x)) "yes" else "no"

source("tools/home_advantage_helpers.R")
render <- function(tpl_file) {
  lines <- readLines(tpl_file, warn = FALSE, encoding = "UTF-8")
  out <- vapply(lines, function(l) {
    repeat {
      m <- regexpr("\\{\\{(.+?)\\}\\}", l, perl = TRUE)
      if (m < 0) break
      expr <- substring(l, m + 2, m + attr(m, "match.length") - 3)
      val <- eval(parse(text = expr), envir = environment(render))
      if (length(val) != 1 || is.na(val)) stop("placeholder gave no single value: ", expr)
      l <- paste0(substring(l, 1, m - 1), val, substring(l, m + attr(m, "match.length")))
    }
    l
  }, character(1), USE.NAMES = FALSE)
  bad <- ha_implausible_sizes(out)
  if (length(bad)) stop("implausible detectable size in ", tpl_file, ": ", paste(bad, collapse = " | "))
  paste0(paste(out, collapse = "\n"), "\n")
}

WRITEUP <- "docs/research/home_advantage_study.md"
wu <- render("tools/home_advantage_writeup.template.md")
pr <- if (!is.na(PR_FILE)) render("tools/home_advantage_pr_body.template.md") else NULL
# trailing blank lines and CR are ignored (gh pr view adds a final newline)
norm <- function(x) sub("\\s+$", "", gsub("\r", "", x))
same <- function(file, txt) file.exists(file) && identical(norm(paste(readLines(file, warn = FALSE, encoding = "UTF-8"), collapse = "\n")), norm(txt))
if (CHECK) {
  bad <- character()
  if (!same(WRITEUP, wu)) bad <- c(bad, WRITEUP)
  if (!is.null(pr) && !same(PR_FILE, pr)) bad <- c(bad, PR_FILE)
  if (length(bad)) stop("figures differ from the results JSON in: ", paste(bad, collapse = ", "))
  cat("[INFO] write-up", if (!is.null(pr)) "and PR body", "match the results JSON\n")
} else {
  con <- file(WRITEUP, "wb"); writeLines(sub("\n$", "", wu), con, sep = "\n"); close(con)
  if (!is.null(pr)) { con <- file(PR_FILE, "wb"); writeLines(sub("\n$", "", pr), con, sep = "\n"); close(con) }
  cat("[INFO] rendered\n")
}
