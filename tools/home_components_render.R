# ==============================================================================
# tools/home_components_render.R - render the #568 write-up and PR body from the
# results JSON (NBA_analytics#568). Every figure in the rendered files is a
# placeholder bound to a JSON key.
#
# Placeholders in docs/research/home_components_study_template.md and
# docs/research/home_components_pr_template.md:
#   {{a.b.c}}        number at that path, 2 decimals (strings and integers as they are)
#   {{a.b.c|3}}      3 decimals;  {{a.b.c|pct}}  share as a percent, 1 decimal
#   {{a.b.c|signed}} 2 decimals with a sign
#   {{ci:a.b}}       an interval "lo to hi" (2 decimals); {{ci3:a.b}} 3 decimals
#   {{a.b|year}}     an integer with no thousands mark (a season)
#   {{blocks:a.b}}   intervals under each block, with block counts, from a list
#                    game/date/pair/team of intervals (counts from the early seasons)
# Path parts index lists by name; a number indexes an unnamed list or vector (1-based).
#
# Usage: Rscript tools/home_components_render.R           writes the two files
#        Rscript tools/home_components_render.R --check   fails if they differ
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
OUT <- file.path("docs", "research")
R <- fromJSON(file.path(OUT, "home_components_study_results.json"), simplifyVector = FALSE)
PAIRS <- c(study = "home_components_study", pr = "home_components_pr")

# ---- figures derived here from the results JSON and the hand-check files (no new data) ----
source(file.path("R", "home_components.R"))   # hc_verdict() only
wilson <- function(k, n, z = 1.959964) {
  p <- k / n; c0 <- p + z^2 / (2 * n); h <- z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2))
  c((c0 - h) / (1 + z^2 / n), (c0 + h) / (1 + z^2 / n))
}
win_block <- function(ss) {
  k <- sum(vapply(ss, function(s) R$seasons[[as.character(s)]]$home_wins, 0))
  n <- sum(vapply(ss, function(s) R$seasons[[as.character(s)]]$games, 0))
  list(wins = k, games = n, share = k / n, wilson = as.list(wilson(k, n)), seasons = length(ss))
}
# direction words that say whether a home-minus-road gap moved toward zero
# Owner decision 2026-12-20 (NBA_analytics#576 review round 5): the four parts split by the missed-three
# rule get no verdict; figures and intervals stay. The JSON keeps its stored verdict fields unchanged.
NO_VERDICT <- c("three_attempts", "three_accuracy", "two_attempts", "two_accuracy")
NO_VERDICT_TEXT <- "no verdict: not measured comparably across the before/after boundary (22-ft rule)"
dir_words <- function(x, key = NULL) {
  if (!is.null(key) && key %in% NO_VERDICT) return(NO_VERDICT_TEXT)
  w <- x$verdict
  if (!w %in% c("shrank", "grew")) return(w)
  toward <- abs(as.numeric(x$late)) < abs(as.numeric(x$early))
  sprintf("%s, %s zero", if (w == "shrank") "fell" else "rose", if (toward) "toward" else "away from")
}
part_label <- function(k) gsub("_", " ", sub("possession_residual", "possession remainder", k))
moved_all <- regmatches(R$render$parts_moved, gregexpr("[a-z_0-9]+(?= \\()", R$render$parts_moved, perl = TRUE))[[1]]
moved <- setdiff(moved_all, NO_VERDICT)
box3 <- setNames(lapply(R$audit$box_3pa_by_season, function(r) r), vapply(R$audit$box_3pa_by_season, function(r) as.character(r$season), ""))
done <- unlist(R$settings$seasons_completed)
D <- list(
  # the first version's verdict set: game, date and home-only team-season blocks
  words_original = lapply(R$change, function(x) hc_verdict(lapply(x$change_ci_by_block[c("game", "date", "team")], unlist))$words),
  parts_moved_dir = paste(vapply(moved, function(k) sprintf("%s (%s)", part_label(k), dir_words(R$change[[k]], k)), ""), collapse = ", "),
  box3 = box3,
  moved_dropped = paste(vapply(intersect(moved_all, NO_VERDICT), part_label, ""), collapse = ", "),
  now_words = setNames(lapply(names(R$change), function(k) if (k %in% NO_VERDICT) "no verdict" else R$change[[k]]$verdict), names(R$change)),
  # comparability count of missed threes without three-point text, summed over 2017-18 to 2023-24
  comp_dist_only_g2 = sum(vapply(as.character(2018:2024), function(s)
    if (is.null(R$audit$comparability[[s]])) 0 else R$audit$comparability[[s]]$missed_threes_by_distance_only, 0)),
  # words for each change with all four blocks, as the verdict was formed before amendment 1
  words_four_blocks = lapply(R$change, function(x) hc_verdict(lapply(x$change_ci_by_block, unlist))$words),
  win_early = win_block(unlist(R$settings$early_seasons)), win_late = win_block(unlist(R$settings$late_seasons)),
  dropped_regular_games = sum(vapply(as.character(done), function(s) R$audit$data_checks[[s]]$regular_games_bad_any, 0)),
  completed_seasons = length(done))
HAND_DRAW <- file.path(OUT, "home_components_handcheck_draw.json")
HAND_VERD <- file.path(OUT, "home_components_handcheck_verdicts.csv")
if (file.exists(HAND_DRAW) && file.exists(HAND_VERD)) {
  hd <- fromJSON(HAND_DRAW, simplifyVector = FALSE)
  hv <- read.csv(HAND_VERD, stringsAsFactors = FALSE, colClasses = "character")
  grp <- names(hd$settings$groups)
  tally <- function(rows) list(n = nrow(rows), correct = sum(rows$verdict == "correct"),
                               wrong = sum(rows$verdict == "wrong"), unclear = sum(rows$verdict == "unclear"))
  D$hand <- list(n_per_group = hd$settings$n, groups = paste(grp, collapse = "; "), group_count = length(grp),
                 near_lo = hd$settings$near_lo_ft, near_hi = hd$settings$near_hi_ft,
                 event = tally(hv[hv$sample == "event", ]),
                 event_wilson_hi = wilson(sum(hv$sample == "event" & hv$verdict == "wrong"), sum(hv$sample == "event"))[2],
                 reasons_event = length(unique(hv$reason[hv$sample == "event"])),
                 g = setNames(lapply(seq_along(grp), function(i) {
                   ev <- hv[hv$sample == "event" & hv$group == grp[i], ]
                   nm <- hv[hv$sample == "near_miss" & hv$group == grp[i], ]
                   a <- hd$automated_distance_rule[[i]]
                   list(name = grp[i], event = tally(ev), event_pool = hd$pools$event[[grp[i]]],
                        near_pool = if (is.null(hd$pools$near_miss[[grp[i]]])) 0 else hd$pools$near_miss[[grp[i]]],
                        near_three = tally(nm[nm$rule_says == "three missed", ]),
                        near_two = tally(nm[nm$rule_says == "two missed", ]), auto = a,
                        ev_fouls = sum(grepl("foul", ev$rule_says)), ev_three_missed = sum(ev$rule_says == "three missed"))
                 }), paste0("g", seq_along(grp))))
}
R$derived <- D

get_path <- function(path) {
  x <- R
  for (p in strsplit(path, ".", fixed = TRUE)[[1]]) {
    x <- if (grepl("^[0-9]+$", p) && is.null(names(x))) x[[as.integer(p)]] else x[[p]]
    if (is.null(x)) stop("no value at ", path)
  }
  x
}
# Round half away from zero before formatting, so the text does not depend on the C library's
# printf (Windows printed -0.0505 as -0.050, Linux as -0.051 at 3 decimals; NBA_analytics#576 CI).
num <- function(v, d = 2) {
  v <- as.numeric(v)
  r <- sign(v) * floor(abs(v) * 10^d + 0.5 + 1e-9) / 10^d
  r[r == 0] <- 0                       # no "-0.00"
  formatC(r, format = "f", digits = d)
}
blocks_text <- function(path) {
  b <- get_path(path)
  n <- function(k) sum(vapply(R$settings$early_seasons, function(s) R$seasons[[as.character(s)]]$blocks[[k]], 0))
  lab <- c(game = "game blocks", date = "date blocks", pair = "team-season home-and-road blocks",
           team = "home-only team-season blocks; includes team-strength variation, not used for the verdict")
  paste(vapply(names(lab), function(k)
    sprintf("%s to %s (%s %s)", num(b[[k]][[1]]), num(b[[k]][[2]]), format(n(k), big.mark = ","), lab[[k]]), ""),
    collapse = "; ")
}
fill <- function(txt) {
  m <- gregexpr("\\{\\{[^}]+\\}\\}", txt)[[1]]
  if (m[1] == -1) return(txt)
  keys <- regmatches(txt, list(m))[[1]]
  vals <- vapply(keys, function(k) {
    k <- substr(k, 3, nchar(k) - 2)
    if (startsWith(k, "ci:")) { v <- get_path(sub("^ci:", "", k)); return(paste(num(v[[1]]), "to", num(v[[2]]))) }
    if (startsWith(k, "ci3:")) { v <- get_path(sub("^ci3:", "", k)); return(paste(num(v[[1]], 3), "to", num(v[[2]], 3))) }
    if (startsWith(k, "blocks:")) return(blocks_text(sub("^blocks:", "", k)))
    if (startsWith(k, "words:")) {           # direction words that say whether the gap moved toward zero
      kk <- sub("^words:", "", k); return(dir_words(get_path(kk), sub("^change\\.", "", kk)))
    }
    if (startsWith(k, "slope:")) {
      w <- get_path(sub("^slope:", "", k))
      return(switch(w, shrank = "falling", grew = "rising", w))
    }
    parts <- strsplit(k, "|", fixed = TRUE)[[1]]
    v <- get_path(parts[1]); f <- if (length(parts) > 1) parts[2] else ""
    if (is.character(v)) return(gsub("_", " ", sub("possession_residual", "possession remainder", v)))
    if (f == "pct") return(paste0(num(100 * as.numeric(v), 1), "%"))
    if (f == "signed") { x <- num(v); return(if (startsWith(x, "-")) x else paste0("+", x)) }
    if (f == "year") return(as.character(as.integer(v)))
    if (f == "int") return(format(as.numeric(v), big.mark = ","))
    if (grepl("^[0-9]$", f)) return(num(v, as.integer(f)))
    if (is.numeric(v) && v == round(v) && abs(v) >= 10) return(format(v, big.mark = ","))
    num(v)
  }, "")
  regmatches(txt, list(m)) <- list(vals)
  txt
}

check <- "--check" %in% commandArgs(trailingOnly = TRUE)
bad <- 0L
for (nm in names(PAIRS)) {
  tpl <- readLines(file.path(OUT, paste0(PAIRS[[nm]], "_template.md")), warn = FALSE, encoding = "UTF-8")
  out <- vapply(tpl, fill, "", USE.NAMES = FALSE)
  target <- file.path(OUT, if (nm == "study") "home_components_study.md" else "home_components_pr_body.md")
  if (check) {
    cur <- if (file.exists(target)) readLines(target, warn = FALSE, encoding = "UTF-8") else character()
    if (!identical(cur, out)) {
      bad <- bad + 1L; message("differs from the results: ", target, " (", length(cur), " lines on disk, ", length(out), " rendered)")
      i <- which(cur[seq_len(min(length(cur), length(out)))] != out[seq_len(min(length(cur), length(out)))])[1]
      if (!is.na(i)) message("first differing line ", i, ":\n  on disk:  ", substr(cur[i], 1, 300), "\n  rendered: ", substr(out[i], 1, 300))
    }
  } else {
    writeLines(out, target, useBytes = TRUE)
    message("wrote ", target)
  }
}
if (check && bad > 0L) quit(status = 1)
if (check) message("rendered files match the results JSON")
