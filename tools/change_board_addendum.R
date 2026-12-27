# ==============================================================================
# tools/change_board_addendum.R - figures added after the run (exploratory), #613
#
# Which study: env CB_RULES_JSON (default docs/research/change_board_rules.json, #613); files
# are prefixed with the rules' `name` (<name> below). Views are keyed by stat, window and, for
# studies with candidate minimums (#620), the minimum.
#
# Added in fix round 1 after the independent review (docs/research/change_board_review.md).
# Reads only committed files: change_board_results.json, change_board_nightly_counts.csv,
# change_board_listed_real.csv, change_board_planted.csv. Writes
# docs/research/change_board_addendum.json, which tools/change_board_render.R binds.
# Nothing here was pre-set in the rules; every figure is exploratory.
# Check: the primary means recomputed from the nightly counts must equal the results JSON,
# so the addendum is built on the same counts as the results.
# Usage: Rscript tools/change_board_addendum.R [--selftest]
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
source("tools/change_board_study_lib.R"); cbs_lock_script("tools/change_board_addendum.R", "change_board_addendum")   # owner 2026-12-24: runs only under the compute lock
DIR <- { d <- Sys.getenv("CB_ADDENDUM_DIR"); if (nzchar(d)) d else "docs/research" }   # override: rehearsal folders only
RULES_JSON <- { p <- Sys.getenv("CB_RULES_JSON"); if (nzchar(p)) p else file.path(DIR, "change_board_rules.json") }
NAME <- fromJSON(RULES_JSON, simplifyVector = FALSE)$name
vkey <- function(stat, window, a) { a <- rep_len(a, length(stat)); ifelse(is.na(a), paste(stat, window), paste0(stat, " ", window, " m", a)) }
MIN_SHIFT <- 8      # review finding 2: minutes-per-game change of 8 or more

# #620, exploratory, added after the rules commit at the owner's request (rules Amendment 4): the
# family rule redone with 45 tests (upper quantile 1 - 0.05/45 / 2 = 1 - 0.025/45, season blocks,
# 20,000 resamples, seed = the issue) for every view and candidate minimum: no-change runs shuffle1 and
# fixden, and each season left out. The pre-registered rule (33 views) and its verdicts are unchanged.
boot_hi <- function(x, block, prob, resamples) {
  s <- tapply(x, block, sum); k <- tapply(x, block, length); B <- length(s)
  dr <- matrix(sample.int(B, resamples * B, replace = TRUE), resamples, B)
  unname(stats::quantile(rowSums(matrix(s[dr], resamples)) / rowSums(matrix(k[dr], resamples)), prob, type = 7))
}
family_45 <- function(counts, res, views, tests = 45L, bar = 1) {
  set.seed(as.integer(res$settings$seed)); B <- as.integer(res$settings$resamples)
  prob <- 1 - 0.05 / tests / 2
  runs <- intersect(c("shuffle1", "fixden"), unique(counts$run)); seasons <- sort(unique(counts$season))
  rows <- lapply(seq_len(nrow(views)), function(i) {
    hi <- list(); lo <- list()
    for (r in runs) {
      x <- counts[counts$run == r & counts$key == views$key[i], ]
      hi[[r]] <- boot_hi(x$listed, x$season, prob, B)
      lo[[r]] <- max(vapply(seasons, function(sl) { y <- x[x$season != sl, ]; boot_hi(y$listed, y$season, prob, B) }, 0))
    }
    pr <- hi$shuffle1 <= bar; fd <- if (is.null(hi$fixden)) NA else hi$fixden <= bar
    lso <- all(unlist(lo) <= bar)
    list(stat = views$stat[i], window = views$window[i], min_attempts = views$min_attempts[i], key = views$key[i],
         primary_high_45 = hi$shuffle1, fixden_high_45 = if (is.null(hi$fixden)) NA_real_ else hi$fixden,
         worst_season_left_out_high_45 = max(unlist(lo)), primary_pass_45 = pr, fixden_pass_45 = fd, loso_pass_45 = lso,
         all_pass_45 = pr && (is.na(fd) || fd) && lso)
  })
  vv <- lapply(split(seq_along(rows), paste(views$stat, views$window))[unique(paste(views$stat, views$window))], function(ix) {
    r <- rows[ix]; ok <- vapply(r, `[[`, TRUE, "all_pass_45"); ma <- vapply(r, function(z) as.numeric(z$min_attempts), 0)
    list(stat = r[[1]]$stat, window = r[[1]]$window, pass_45 = any(ok),
         proposed_min_attempts_45 = if (all(is.na(ma))) NA_real_ else if (any(ok)) min(ma[ok]) else NA_real_)
  })
  list(note = "exploratory, added after the rules commit, at the owner's request (rules Amendment 4); changes no verdict",
       tests = tests, upper_quantile = prob, upper_quantile_text = sprintf("1 - 0.025/%d", tests), resamples = B, by_variant = rows, by_view = unname(vv),
       views_passing_45 = sum(vapply(vv, `[[`, TRUE, "pass_45")), views = length(vv))
}

build <- function(counts, res, listed, planted) {
  views <- data.frame(stat = vapply(res$primary$by_view, `[[`, "", "stat"),
                      window = vapply(res$primary$by_view, function(r) as.integer(r$window), 0L),
                      min_attempts = vapply(res$primary$by_view, function(r) if (is.null(r$min_attempts)) NA_real_ else as.numeric(r$min_attempts), 0),
                      stringsAsFactors = FALSE)
  views$key <- vkey(views$stat, views$window, views$min_attempts)
  if (!"min_attempts" %in% names(counts)) counts$min_attempts <- NA_real_
  counts$key <- vkey(counts$stat, counts$window, counts$min_attempts)
  if (!"earlier" %in% names(listed)) { listed$earlier <- listed$earlier36; listed$recent <- listed$recent36 }   # #613 CSV column names
  s1 <- counts[counts$run == "shuffle1", ]; rl <- counts[counts$run == "real", ]
  # check: primary means from the counts equal the results JSON
  pm <- vapply(seq_len(nrow(views)), function(i) mean(s1$listed[s1$key == views$key[i]]), 0)
  jm <- vapply(res$primary$by_view, `[[`, 0, "mean")
  if (max(abs(pm - jm)) > 1e-6) stop("check failed: primary means from the nightly counts differ from the results JSON")
  real_nights <- unique(paste(rl$season, rl$night))
  by_view <- lapply(seq_len(nrow(views)), function(i) {
    a <- s1[s1$key == views$key[i], ]
    r <- rl[rl$key == views$key[i], ]
    a53 <- a[paste(a$season, a$night) %in% real_nights, ]
    list(stat = views$stat[i], window = views$window[i], min_attempts = views$min_attempts[i],
         nights_tested = sum(a$tested > 0), mean_tested_nights = mean(a$listed[a$tested > 0]),
         paired_nights = nrow(a53), shuffled_mean_paired = mean(a53$listed), real_mean = mean(r$listed),
         ratio_paired = if (mean(r$listed) > 0) mean(a53$listed) / mean(r$listed) else NA_real_)
  })
  rat <- vapply(by_view, `[[`, 0, "ratio_paired"); mt <- vapply(by_view, `[[`, 0, "mean_tested_nights")
  nine <- views$window == min(views$window)
  shift <- abs(listed$min_recent - listed$min_earlier)
  inside <- planted$true_games_since <= planted$window
  L <- planted[planted$listed_dir %in% TRUE, ]
  f45 <- if (isTRUE(res$settings$family_rule)) family_45(counts, res, views) else NULL
  list(note = "added after the run, exploratory (fix round 1, review findings 1-6)",
       family_45 = f45,
       primary_untested = list(view_nights = nrow(s1), view_nights_none_tested = sum(s1$tested == 0),
         max_mean_tested_nights = max(mt), max_view = views$key[which.max(mt)]),
       chance_ratio = list(by_view = by_view, real_nights = length(real_nights),
         min_short_window = min(rat[nine]), max_short_window = max(rat[nine]),
         min_short_view = views$key[nine][which.min(rat[nine])],
         max_short_view = views$key[nine][which.max(rat[nine])],
         views_above_tenth = sum(rat > 0.1, na.rm = TRUE), views = nrow(views)),
       role = list(listed = nrow(listed), min_shift = MIN_SHIFT, minutes_shift = sum(shift >= MIN_SHIFT),
         zero_side = sum(listed$earlier == 0 | listed$recent == 0)),
       dating = list(listed = nrow(L), true_in_range = sum(L$true_games_since >= L$low_back & L$true_games_since <= L$high_back),
         planted_inside_window = sum(inside), listed_inside_window = sum(inside & planted$listed_dir %in% TRUE),
         planted_outside_window = sum(!inside), listed_outside_window = sum(!inside & planted$listed_dir %in% TRUE),
         median_since_listed = stats::median(L$true_games_since), median_since_unlisted = stats::median(planted$true_games_since[!(planted$listed_dir %in% TRUE)])))
}

in_file <- function(suffix) file.path(DIR, paste0(NAME, "_", suffix))
load_inputs <- function() list(
  counts = read.csv(in_file("nightly_counts.csv"), stringsAsFactors = FALSE),
  res = fromJSON(in_file("results.json"), simplifyVector = FALSE),
  listed = read.csv(in_file("listed_real.csv"), stringsAsFactors = FALSE),
  planted = read.csv(in_file("planted.csv"), stringsAsFactors = FALSE))

x <- load_inputs()
if ("--selftest" %in% commandArgs(trailingOnly = TRUE)) {
  bad <- x$counts; i <- which(bad$run == "shuffle1")[1]; bad$listed[i] <- bad$listed[i] + 1L   # planted error
  r <- tryCatch({ build(bad, x$res, x$listed, x$planted); "not caught" }, error = function(e) conditionMessage(e))
  cat("planted error (one shuffled count +1):", r, "\n")
  if (identical(r, "not caught")) stop("selftest failed")
  invisible(build(x$counts, x$res, x$listed, x$planted)); cat("clean inputs: check passes\nSELFTEST PASSED\n")
  cbs_exit(0L)
}
out <- build(x$counts, x$res, x$listed, x$planted)
write_json_atomic(out, in_file("addendum.json"), auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE)
str(out[c("primary_untested", "role", "dating")]); print(round(vapply(out$chance_ratio$by_view, `[[`, 0, "ratio_paired"), 2))
