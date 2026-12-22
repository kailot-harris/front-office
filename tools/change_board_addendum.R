# ==============================================================================
# tools/change_board_addendum.R - figures added after the run (exploratory), #613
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
DIR <- "docs/research"
MIN_SHIFT <- 8      # review finding 2: minutes-per-game change of 8 or more

build <- function(counts, res, listed, planted) {
  views <- data.frame(stat = vapply(res$primary$by_view, `[[`, "", "stat"),
                      window = vapply(res$primary$by_view, function(r) as.integer(r$window), 0L), stringsAsFactors = FALSE)
  s1 <- counts[counts$run == "shuffle1", ]; rl <- counts[counts$run == "real", ]
  # check: primary means from the counts equal the results JSON
  pm <- vapply(seq_len(nrow(views)), function(i) mean(s1$listed[s1$stat == views$stat[i] & s1$window == views$window[i]]), 0)
  jm <- vapply(res$primary$by_view, `[[`, 0, "mean")
  if (max(abs(pm - jm)) > 1e-9) stop("check failed: primary means from the nightly counts differ from the results JSON")
  real_nights <- unique(paste(rl$season, rl$night))
  by_view <- lapply(seq_len(nrow(views)), function(i) {
    a <- s1[s1$stat == views$stat[i] & s1$window == views$window[i], ]
    r <- rl[rl$stat == views$stat[i] & rl$window == views$window[i], ]
    a53 <- a[paste(a$season, a$night) %in% real_nights, ]
    list(stat = views$stat[i], window = views$window[i],
         nights_tested = sum(a$tested > 0), mean_tested_nights = mean(a$listed[a$tested > 0]),
         paired_nights = nrow(a53), shuffled_mean_paired = mean(a53$listed), real_mean = mean(r$listed),
         ratio_paired = if (mean(r$listed) > 0) mean(a53$listed) / mean(r$listed) else NA_real_)
  })
  rat <- vapply(by_view, `[[`, 0, "ratio_paired"); mt <- vapply(by_view, `[[`, 0, "mean_tested_nights")
  nine <- views$window == min(views$window)
  shift <- abs(listed$min_recent - listed$min_earlier)
  inside <- planted$true_games_since <= planted$window
  L <- planted[planted$listed_dir %in% TRUE, ]
  list(note = "added after the run, exploratory (fix round 1, review findings 1-6)",
       primary_untested = list(view_nights = nrow(s1), view_nights_none_tested = sum(s1$tested == 0),
         max_mean_tested_nights = max(mt), max_view = paste(views$stat[which.max(mt)], views$window[which.max(mt)])),
       chance_ratio = list(by_view = by_view, real_nights = length(real_nights),
         min_short_window = min(rat[nine]), max_short_window = max(rat[nine]),
         min_short_view = paste(views$stat[nine][which.min(rat[nine])], min(views$window)),
         max_short_view = paste(views$stat[nine][which.max(rat[nine])], min(views$window)),
         views_above_tenth = sum(rat > 0.1, na.rm = TRUE), views = nrow(views)),
       role = list(listed = nrow(listed), min_shift = MIN_SHIFT, minutes_shift = sum(shift >= MIN_SHIFT),
         zero_side = sum(listed$earlier36 == 0 | listed$recent36 == 0)),
       dating = list(listed = nrow(L), true_in_range = sum(L$true_games_since >= L$low_back & L$true_games_since <= L$high_back),
         planted_inside_window = sum(inside), listed_inside_window = sum(inside & planted$listed_dir %in% TRUE),
         planted_outside_window = sum(!inside), listed_outside_window = sum(!inside & planted$listed_dir %in% TRUE),
         median_since_listed = stats::median(L$true_games_since), median_since_unlisted = stats::median(planted$true_games_since[!(planted$listed_dir %in% TRUE)])))
}

load_inputs <- function() list(
  counts = read.csv(file.path(DIR, "change_board_nightly_counts.csv"), stringsAsFactors = FALSE),
  res = fromJSON(file.path(DIR, "change_board_results.json"), simplifyVector = FALSE),
  listed = read.csv(file.path(DIR, "change_board_listed_real.csv"), stringsAsFactors = FALSE),
  planted = read.csv(file.path(DIR, "change_board_planted.csv"), stringsAsFactors = FALSE))

x <- load_inputs()
if ("--selftest" %in% commandArgs(trailingOnly = TRUE)) {
  bad <- x$counts; i <- which(bad$run == "shuffle1")[1]; bad$listed[i] <- bad$listed[i] + 1L   # planted error
  r <- tryCatch({ build(bad, x$res, x$listed, x$planted); "not caught" }, error = function(e) conditionMessage(e))
  cat("planted error (one shuffled count +1):", r, "\n")
  if (identical(r, "not caught")) stop("selftest failed")
  invisible(build(x$counts, x$res, x$listed, x$planted)); cat("clean inputs: check passes\nSELFTEST PASSED\n")
  quit(save = "no")
}
out <- build(x$counts, x$res, x$listed, x$planted)
write_json_atomic(out, file.path(DIR, "change_board_addendum.json"), auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE)
str(out[c("primary_untested", "role", "dating")]); print(round(vapply(out$chance_ratio$by_view, `[[`, 0, "ratio_paired"), 2))
