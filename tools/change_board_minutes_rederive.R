# ==============================================================================
# tools/change_board_minutes_rederive.R - second derivation of the fixed-minutes headline (#613)
#
# Separate code from tools/change_board_minutes_check.R: reads only the committed CSVs
# (change_board_minutes_nightly_counts.csv, change_board_minutes_listed.csv,
# change_board_nightly_counts.csv for the real-games means) and recomputes, in base R loops,
# the per-view mean listed a night, the pass verdict, the total listed, each season left out
# in turn, the paired ratios and the listed-row shares, then compares each with
# change_board_minutes_results.json. Any difference stops with "check failed".
# Which study: env CB_RULES_JSON (default docs/research/change_board_rules.json, #613); files are
# <name>_minutes_* (rules with amendment_1) or <name>_fixden_* (#620), <name> = the rules' name.
# Views are keyed by stat, window and, when present, the candidate minimum.
# Usage: CB_RULES_JSON=<rules> Rscript tools/change_board_minutes_rederive.R [--selftest]
#   --selftest adds one listed to one night in the counts and must fail the check.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
DIR <- "docs/research"
RULES_JSON <- { p <- Sys.getenv("CB_RULES_JSON"); if (nzchar(p)) p else file.path(DIR, "change_board_rules.json") }
RULES <- fromJSON(RULES_JSON, simplifyVector = FALSE)
NAME <- RULES$name; PREFIX <- paste0(NAME, if (!is.null(RULES$amendment_1$stats)) "_minutes" else "_fixden")   # #613 amendment_1 names stats; #620's does not
source("tools/change_board_study_lib.R"); cbs_lock_script("tools/change_board_minutes_rederive.R", "change_board_minutes_rederive")   # owner 2026-12-24: runs only under the compute lock
vkey <- function(stat, window, a) { a <- rep_len(a, length(stat)); ifelse(is.na(a), paste(stat, window), paste0(stat, " ", window, " m", a)) }

derive <- function(cn, li, real, res) {
  key <- vkey(cn$stat, cn$window, cn$min_attempts)
  tot <- tapply(cn$listed, key, sum); n <- tapply(cn$listed, key, length); mu <- tot / n
  jv <- res$primary$by_view; jkey <- vkey(jv$stat, jv$window, if (is.null(jv$min_attempts)) NA_real_ else jv$min_attempts)
  bad <- character()
  if (!setequal(names(mu), jkey)) bad <- c(bad, "views")
  else if (max(abs(mu[jkey] - jv$mean)) > 1e-4) bad <- c(bad, "per-view means")
  if (abs(max(mu) - res$primary$max_mean) > 1e-4) bad <- c(bad, "max mean")
  if (names(mu)[which.max(mu)] != res$primary$max_view) bad <- c(bad, "max view")
  if (!isTRUE(res$settings$family_rule) && (max(mu) <= res$settings$bar) != res$primary$pass) bad <- c(bad, "pass")   # family rule: pass reads the interval, not re-derived here
  if (sum(cn$listed) != res$primary$listed_total || sum(cn$listed) != nrow(li)) bad <- c(bad, "listed total")
  if (sum(cn$tested == 0) != res$primary$untested_total) bad <- c(bad, "untested")
  worst <- 0
  for (s in unique(cn$season)) { k <- cn$season != s; m <- tapply(cn$listed[k], key[k], mean); worst <- max(worst, m) }
  if (abs(worst - res$season_left_out$worst) > 1e-4) bad <- c(bad, "season left out")
  if (!is.null(real)) {
    rkey <- vkey(real$stat, real$window, real$min_attempts); rn <- paste(real$season, real$night)
    cp <- cn[paste(cn$season, cn$night) %in% rn, ]; pk <- vkey(cp$stat, cp$window, cp$min_attempts)
    ratio <- tapply(cp$listed, pk, mean)[jkey] / tapply(real$listed, rkey, mean)[jkey]
    if (max(abs(ratio - jv$ratio), na.rm = TRUE) > 1e-4) bad <- c(bad, "ratios")
    if (sum(ratio > 0.1, na.rm = TRUE) != res$secondary$ratio$views_above_tenth) bad <- c(bad, "views above tenth")
  }
  sh <- 0; zs <- 0
  for (i in seq_len(nrow(li))) {
    if (abs(li$min_recent[i] - li$min_earlier[i]) >= res$settings$min_shift) sh <- sh + 1
    if (li$earlier[i] == 0 || li$recent[i] == 0) zs <- zs + 1
  }
  if (sh != res$secondary$listed_rows$minutes_shift || zs != res$secondary$listed_rows$zero_side) bad <- c(bad, "listed-row shares")
  list(bad = bad, max_mean = max(mu), max_view = names(mu)[which.max(mu)], pass = max(mu) <= res$settings$bar,
       listed = sum(cn$listed), worst_left_out = worst, minutes_shift = sh, zero_side = zs)
}

cn <- read.csv(file.path(DIR, paste0(PREFIX, "_nightly_counts.csv")), stringsAsFactors = FALSE)
li <- read.csv(file.path(DIR, paste0(PREFIX, "_listed.csv")), stringsAsFactors = FALSE)
rl <- read.csv(file.path(DIR, paste0(NAME, "_nightly_counts.csv")), stringsAsFactors = FALSE); rl <- rl[rl$run == "real", ]
res <- fromJSON(file.path(DIR, paste0(PREFIX, "_results.json")))
for (nm in c("cn", "rl")) { x <- get(nm); if (!"min_attempts" %in% names(x)) { x$min_attempts <- NA_real_; assign(nm, x) } }   # #613 CSVs
if (!"earlier" %in% names(li)) { li$earlier <- li$earlier36; li$recent <- li$recent36 }                                      # #613 column names
if ("--selftest" %in% commandArgs(TRUE)) {
  cn$listed[which(cn$tested > 0)[1L]] <- cn$listed[which(cn$tested > 0)[1L]] + 1L   # planted error
  out <- derive(cn, li, rl, res)
  if (!length(out$bad)) stop("selftest FAILED: the planted error was not caught")
  cat("selftest: planted error caught (check failed:", paste(out$bad, collapse = ", "), ")\n")
} else {
  out <- derive(cn, li, rl, res)
  if (length(out$bad)) stop("check failed: ", paste(out$bad, collapse = ", "))
  cat(sprintf("rederive passed: max mean %.4f (%s), pass %s, listed %d, worst season left out %.4f, minutes shift %d, zero side %d\n",
              out$max_mean, out$max_view, out$pass, out$listed, out$worst_left_out, out$minutes_shift, out$zero_side))
}
