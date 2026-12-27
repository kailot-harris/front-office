# ==============================================================================
# Change board stats (NBA_analytics#620): the owner's decision of 2026-12-24, applied in code.
#
# Rule (chosen by the owner after the results were seen; it only hides views, so it cannot add a
# chance listing): show a view only if, over the real-order nights, its real listings are at least
# RATIO times its fixed-denominator listings (inclusive) and at least FLOOR. Free throws use the
# owner's minimum (MIN_FT attempts per stretch); true shooting is judged at the same minimum and is
# hidden in every window. Counted as the larger family (45 tests).
#
# Counts come from the committed docs/research/<name>_nightly_counts.csv (real-order nights only).
# The shown set is computed here, then checked against the owner's list (EXPECTED); any difference
# stops the script. Light work, but it runs R, so it runs only under the compute lock.
# Owner follow-up of 2026-12-26 (after the pull request review), recorded under "final": the
# owner hid ft_pct 18 and greys oreb 9, dreb 5 and dreb 9 as early reads with their counts; usage
# lists are labelled Up and Down. The rule's own result above stays as it was computed.
# Usage: CB_RULES_JSON=<rules> FO_COMPUTE_LOCK=<lock dir> Rscript tools/change_board_stats_owner_decision.R
#        (writes docs/research/<name>_owner_decision.json)
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
source("tools/change_board_study_lib.R"); cbs_lock_script("tools/change_board_stats_owner_decision.R", "change_board_stats_owner_decision")
DIR <- "docs/research"
rules <- fromJSON(Sys.getenv("CB_RULES_JSON"), simplifyVector = FALSE); NAME <- rules$name
DATE <- "2026-12-24"; RATIO <- 4; FLOOR <- 10; MIN_FT <- 20; MIN_TS <- 20; TESTS <- 45L; SHUFFLE_NOTE <- 3
EXPECTED <- c("pts 9", "pts 18", "reb 9", "reb 18", "oreb 9", "dreb 5", "dreb 9", "dreb 18", "ast 5", "ast 9", "ast 18",
              "ft_pct 18", "usg 5", "usg 9", "usg 18")                      # the owner's list, typed here as the check
nc <- read.csv(file.path(DIR, paste0(NAME, "_nightly_counts.csv")), stringsAsFactors = FALSE)
nights <- unique(paste(nc$season, nc$night)[nc$run == "real"])
x <- nc[paste(nc$season, nc$night) %in% nights & nc$run %in% c("real", "fixden", "shuffle1"), ]
x <- x[is.na(x$min_attempts) | (x$stat == "ft_pct" & x$min_attempts == MIN_FT) | (x$stat == "ts_pct" & x$min_attempts == MIN_TS), ]
x$view <- paste(x$stat, x$window)
tot <- function(run) tapply(x$listed[x$run == run], x$view[x$run == run], sum)
st_ <- unlist(rules$views$stats); wi_ <- as.integer(unlist(rules$views$windows))
order_ <- paste(rep(st_, each = length(wi_)), rep(wi_, length(st_)))
v <- data.frame(view = order_, stringsAsFactors = FALSE)
v$stat <- sub(" .*", "", v$view); v$window <- as.integer(sub(".* ", "", v$view))
v$min_attempts <- ifelse(v$stat == "ft_pct", MIN_FT, ifelse(v$stat == "ts_pct", MIN_TS, NA))
v$real <- as.integer(tot("real")[v$view]); v$fixden <- as.integer(tot("fixden")[v$view]); v$shuffled <- as.integer(tot("shuffle1")[v$view])
if (anyNA(v[c("real", "fixden", "shuffled")])) stop("a view has no counts")
v$times_fixden <- ifelse(v$fixden > 0, v$real / v$fixden, NA)
v$times_shuffled <- ifelse(v$shuffled > 0, v$real / v$shuffled, NA)
pass <- function(r, f) v$real >= r * v$fixden & v$real >= f
v$shown <- pass(RATIO, FLOOR) & v$stat != "ts_pct"
if (any(pass(RATIO, FLOOR) & v$stat == "ts_pct")) stop("a true-shooting view clears the rule; the owner's decision hides them all")
v$borderline <- v$shown & v$real == RATIO * v$fixden
v$under_note_shuffled <- v$shown & v$real < SHUFFLE_NOTE * v$shuffled
v$reason <- ifelse(v$shown, "", ifelse(v$stat == "ts_pct" & v$real < FLOOR, "true shooting: hidden in every window (and under the floor)",
             ifelse(v$real < RATIO * v$fixden & v$real < FLOOR, "under the ratio and under the floor",
             ifelse(v$real < RATIO * v$fixden, "under the ratio", "under the floor"))))
shown <- v$view[v$shown]
if (!setequal(shown, EXPECTED) || length(shown) != length(EXPECTED))
  stop("the rule does not give the owner's views: only computed ", paste(setdiff(shown, EXPECTED), collapse = ", "),
       "; only owner's ", paste(setdiff(EXPECTED, shown), collapse = ", "))
# Owner follow-up, 2026-12-26: the page's final views.
FINAL_DATE <- "2026-12-26"; OWNER_HIDDEN <- "ft_pct 18"; EARLY_READ <- c("oreb 9", "dreb 5", "dreb 9")
if (!all(c(OWNER_HIDDEN, EARLY_READ) %in% shown)) stop("the owner's follow-up names a view the rule does not show")
final_shown <- setdiff(shown, OWNER_HIDDEN)
er <- v[match(EARLY_READ, v$view), c("view", "stat", "window", "real", "fixden")]
final <- list(date = FINAL_DATE, hidden_by_owner = OWNER_HIDDEN, early_read = paste(EARLY_READ, collapse = ", "),
  shown_n = length(final_shown), early_read_n = length(EARLY_READ), shown = paste(final_shown, collapse = ", "),
  usage_lists = "Up and Down", shown_views = final_shown, early_read_views = er)
# Rules Amendment 5 (2026-12-24): cb_shuffle_p's tie band. The run used tol <- 1e-9 * max(obs, 1e-12)
# (source 75068a49); 8d6c88dc widens it to max(obs, |earlier|, |recent|, 1e-12), which can only raise p.
# Only the real run's listings are stored one by one; count those whose change is near zero.
lr <- read.csv(file.path(DIR, paste0(NAME, "_listed_real.csv")), stringsAsFactors = FALSE)
lr <- lr[lr$run == "real" & lr$listed, ]
rel <- abs(lr$change) / pmax(abs(lr$earlier), abs(lr$recent))
tie_fix <- list(listed_real = nrow(lr), near_zero = sum(rel < 1e-6), exact_zero = sum(lr$change == 0),
  smallest_relative_change = min(rel), near_zero_bound = "1e-6 x max(|earlier|, |recent|)",
  old_line = "tol <- 1e-9 * max(obs, 1e-12)", old_commit = "75068a49", new_line = "tol <- 1e-9 * max(obs, abs(earlier), abs(recent), 1e-12)",
  new_commit = "8d6c88dc", example_old_p = "4.999975e-06", example_new_p = "1")
if (tie_fix$near_zero > 0 || tie_fix$exact_zero > 0) stop("a real listing has a near-zero change: Amendment 5's count is wrong")
table_ <- do.call(rbind, lapply(c(2, 3, 4), function(r) data.frame(ratio = r, without_floor = sum(pass(r, 0)), with_floor = sum(pass(r, FLOOR)))))
ft <- v[v$stat == "ft_pct", ]
out <- list(date = DATE, ratio = RATIO, floor = FLOOR, min_ft = MIN_FT, min_ts = MIN_TS, tests = TESTS, shuffle_note = SHUFFLE_NOTE,
  nights = length(nights), views = nrow(v), shown_n = length(shown), hidden_n = nrow(v) - length(shown),
  shown = paste(shown, collapse = ", "), matches_owner_list = TRUE,
  borderline = paste(v$view[v$borderline], collapse = ", "), under_note_shuffled = paste(v$view[v$under_note_shuffled], collapse = ", "),
  rule_table = table_, tie_fix = tie_fix, shown_views = v[v$shown, ], hidden_views = v[!v$shown, ], final = final)
write_json_atomic(out, file.path(DIR, paste0(NAME, "_owner_decision.json")), auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null")
cat(sprintf("shown %d of %d: %s\nborderline: %s\nunder %gx on shuffled: %s\n", length(shown), nrow(v), out$shown, out$borderline, SHUFFLE_NOTE, out$under_note_shuffled))
cat(sprintf("final (%s): %d shown, early reads %s; hidden by the owner: %s\n", FINAL_DATE, final$shown_n, final$early_read, OWNER_HIDDEN))
print(table_, row.names = FALSE)
