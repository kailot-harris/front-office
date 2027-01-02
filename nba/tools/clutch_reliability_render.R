# tools/clutch_reliability_render.R - render the clutch and matchup reliability write-up and
# PR body from the results JSON (stat-study v1.3, verification recipe 1; front-office#383).
# Helpers are copied from tools/arena_effect_render.R; load_results() and selftest() differ. Every figure in a template is
# {{key.path|sprintf-format}}; other numbers must be listed in clutch_reliability_literals.csv.
# Usage: Rscript tools/clutch_reliability_render.R [--check | --selftest] [--posted-body=<file>]
suppressPackageStartupMessages(library(jsonlite))
DIR <- "docs/research"; NAME <- "clutch_reliability"; OUTPUTS <- paste0(NAME, c("_study.md", "_pr_body.md"))
LITERAL_CLASSES <- c("year", "season", "issue", "section")
TERMS <- c("md5", "sha1", "sha256", "utf-8")
BANNED <- c("caused", "because", "best", "won the game for", "spread", "odds", "line", "value", "edge", "slightly better", "a small gain", "leans", "significant", "bet", "betting", "wager")
get_key <- function(x, path) {
  for (k in strsplit(path, ".", fixed = TRUE)[[1]]) {
    if (grepl("^[0-9]+$", k) && !k %in% names(x)) {   # list position, unless it names a season
      i <- as.integer(k); if (i > length(x)) stop("no JSON key: ", path)
      x <- x[[i]]
    } else {
      if (!k %in% names(x)) stop("no JSON key: ", path)
      x <- x[[k]]
    }
    if (is.null(x)) stop("JSON key is null: ", path)
  }
  x
}
json_numbers <- function(x) { v <- unlist(x, use.names = FALSE); v <- suppressWarnings(as.numeric(v)); v[is.finite(v)] }
fmt_value <- function(v, f) {
  if (is.logical(v)) v <- if (isTRUE(v)) "yes" else "no"
  if (is.null(f)) return(paste(as.character(v), collapse = ", "))
  out <- sprintf(f, v)
  if (grepl("^%[0-9]*\\.[0-9]+f$", f)) out <- sub("^-(0\\.?0*)$", "\\1", out)   # no "-0.00"
  out
}
fill <- function(tmpl, res) {
  m <- gregexpr("\\{\\{[^}]+\\}\\}", tmpl)
  regmatches(tmpl, m) <- lapply(regmatches(tmpl, m), function(ph) vapply(ph, function(p) {
    parts <- strsplit(gsub("^\\{\\{|\\}\\}$", "", p), "|", fixed = TRUE)[[1]]
    fmt_value(get_key(res, parts[1]), if (length(parts) > 1) parts[2] else NULL)
  }, ""))
  tmpl
}
typed_numbers <- function(tmpl) {
  bare <- gsub("\\{\\{[^}]+\\}\\}", " ", tmpl)
  bare <- gsub(paste0("\\b(", paste(TERMS, collapse = "|"), ")\\b"), " ", bare, ignore.case = TRUE)
  hits <- gregexpr("[-+]?[0-9][0-9,]*(\\.[0-9]+)?", bare)
  out <- do.call(rbind, lapply(seq_along(bare), function(i) {
    tk <- regmatches(bare[i], hits[i])[[1]]
    if (length(tk)) data.frame(line = i, token = tk, stringsAsFactors = FALSE) else NULL }))
  if (is.null(out)) data.frame(line = integer(), token = character(), stringsAsFactors = FALSE) else out
}
check_literals <- function(t, literals, res, f) {
  bad <- character()
  if (any(!literals$class %in% LITERAL_CLASSES)) bad <- c(bad, paste("literal class not allowed:", unique(literals$class[!literals$class %in% LITERAL_CLASSES])))
  jv <- json_numbers(res[setdiff(names(res), c("settings", "audit"))])
  lf <- literals[literals$file == f, , drop = FALSE]
  for (r in seq_len(nrow(lf))) {
    tk <- gsub(",", "", sub("^[-+]", "", lf$token[r])); if (!grepl(".", tk, fixed = TRUE)) next
    d <- nchar(sub("^[^.]*\\.", "", tk))
    if (any(abs(round(abs(jv), d) - as.numeric(tk)) < 1e-12)) bad <- c(bad, paste0("literal equals a result value: line ", lf$line[r], " ", lf$token[r]))
  }
  key <- paste(literals$file, literals$line, literals$token)
  miss <- if (nrow(t)) t[!paste(f, t$line, t$token) %in% key, , drop = FALSE] else t
  if (nrow(miss)) bad <- c(bad, paste0("typed number not allowed: line ", miss$line, " ", miss$token))
  bad
}
banned_hits <- function(lines, f, words = BANNED) {
  out <- character()
  for (w in words) { i <- grep(paste0("\\b", w, "\\b"), lines, ignore.case = TRUE)
    if (length(i)) out <- c(out, paste0(f, ": banned word '", w, "' on line ", paste(i, collapse = ", "))) }
  out
}
STATUS_WORDS <- c(ranked = "rank", early_read = "early read", hidden = "do not rank")
# The results JSON, plus one block of ready-made text per statistic (a bar that is never
# reached is null in the JSON and reads "not reached" here) and counts from the committed
# hand-check and second-derivation CSVs.
load_results <- function(dir = DIR) {
  res <- fromJSON(file.path(dir, paste0(NAME, "_study_results.json")), simplifyVector = FALSE)
  reach <- function(v) if (is.null(v)) "not reached" else sprintf("%d", as.integer(v))
  at <- function(s, n) Filter(function(x) x$n == n, s$split_half)[[1]]
  res$text <- lapply(res$stats, function(s) {
    top <- at(s, s$max_r_n); ck <- function(x) sprintf("%s (%.2f)", STATUS_WORDS[[x$status]], x$max_r)
    ends <- function(n) if (is.null(n)) "" else { x <- at(s, n); sprintf(" (r %.2f, %.2f to %.2f; %d)", x$r, x$r_lo, x$r_hi, as.integer(x$n_players)) }
    list(status = STATUS_WORDS[[s$verdict]], ranked = paste0(reach(s$ranked_minimum), ends(s$ranked_minimum)), early = paste0(reach(s$early_read_minimum), ends(s$early_read_minimum)),
         top = sprintf("%.2f (%.2f to %.2f) at %d", top$r, top$r_lo, top$r_hi, as.integer(top$n)), top_players = as.integer(top$n_players),
         last = sprintf("%d (%d)", as.integer(s$last_n), as.integer(s$last_n_players)), rest = ck(s$checks$rest_of_season), within = ck(s$checks$within_position),
         with_2020 = ck(s$checks$with_2020), leave = paste(STATUS_WORDS[strsplit(s$checks$leave_one_statuses, ", ")[[1]]], collapse = " or "),
         top_sb = at(s, s$max_r_n)$r_sb, missing = sum(vapply(s$split_half, function(x) as.numeric(x$n_missing), 0)))
  })
  site <- setdiff(names(res$stats), grep("_(as_published|with_prior)$", names(res$stats), value = TRUE)); v <- vapply(res$stats[site], `[[`, "", "verdict")
  res$counts <- list(measured = length(site), rank = sum(v == "ranked"), early = sum(v == "early_read"), hidden = sum(v == "hidden"), curves = length(res$stats))
  # The owner's stricter choices, kept apart from the study's verdicts. Each must still match the study, and
  # must be the minimum its reason names. `shown` counts what the site shows after them.
  od <- fromJSON(file.path(dir, paste0(NAME, "_owner_decisions.json")), simplifyVector = FALSE)$decisions; names(od) <- vapply(od, `[[`, "", "key")
  if (!setequal(names(od), c("clutchUsgPct", "poaNavigation")) || any(vapply(od, `[[`, "", "study_status") != v[names(od)]) ||
      any(vapply(names(od), function(k) od[[k]]$study_minimum != res$stats[[k]]$ranked_minimum, NA))) stop("owner decisions do not match the study")
  for (k in names(od)) { x <- at(res$stats[[k]], od[[k]]$minimum); od[[k]]$at <- sprintf("r %.2f, %.2f to %.2f; %d player-seasons", x$r, x$r_lo, x$r_hi, as.integer(x$n_players)) }
  dates <- unique(vapply(od, `[[`, "", "date")); if (length(dates) != 1L) stop("owner decisions carry more than one date")
  res$owner <- c(list(date = dates), od); after <- replace(v, names(od), vapply(od, `[[`, "", "status"))
  res$shown <- list(rank = sum(after == "ranked"), early = sum(after == "early_read"), hidden = sum(after == "hidden"))
  se <- res$audit$seasons; g <- function(k, only = TRUE) vapply(se, function(x) as.numeric(x[[k]]), 0)[if (only) vapply(se, function(x) x$season %in% unlist(res$settings$seasons), NA) else TRUE]
  res$data_summary <- c(setNames(lapply(c("games", "clutch_games", "clutch_plays", "clutch_fga", "clutch_fga_no_shooter", "duplicate_play_numbers", "clock_missing", "score_missing", "location_missing",
    "box_values_missing", "no_position", "rows_without_box_game", "matchup_events", "matchup_events_no_position"), function(k) sum(g(k))),
    c("games", "clutch_games", "clutch_plays", "clutch_fga", "no_shooter", "duplicates", "clock", "score", "location", "box", "no_position", "no_box_game", "events", "events_no_position")),
    list(no_lineup = sum(g("clutch_games") - g("games_with_lineups")), production_gap = max(unlist(lapply(res$audit$production_sums, `[[`, "max_abs")))))
  h <- read.csv(file.path(dir, paste0(NAME, "_handcheck.csv")), stringsAsFactors = FALSE)
  res$handcheck <- list(drawn = nrow(h), read = sum(nzchar(h$seen)), wrong = sum(h$verdict %in% c("false positive", "false negative")), unclear = sum(h$verdict == "unclear"))
  res$checks <- fromJSON(file.path(dir, paste0(NAME, "_checks.json")), simplifyVector = FALSE)   # after the review
  if (res$owner$clutchUsgPct$minimum != res$checks$scored_group$ranked$n || res$owner$poaNavigation$minimum != res$checks$navigation$within_ranked_n) stop("an owner minimum is not the one its reason names")
  res$runs <- fromJSON(file.path(dir, paste0(NAME, "_runs.json")), simplifyVector = FALSE)   # test counts, copied from the logs
  d <- read.csv(file.path(dir, paste0(NAME, "_second_derivation.csv")))
  res$second <- list(figures = nrow(d), largest_difference = max(abs(d$difference)), players_differ = sum(d$players_study != d$players_second))
  res
}
render <- function(check = FALSE, posted_body = NULL, res = load_results(), templates = NULL, literals = NULL) {
  if (is.null(literals)) literals <- read.csv(file.path(DIR, paste0(NAME, "_literals.csv")), colClasses = "character")
  problems <- hits <- character()
  for (f in OUTPUTS) {
    tmpl <- if (is.null(templates[[f]])) readLines(file.path(DIR, paste0(f, ".tmpl")), warn = FALSE, encoding = "UTF-8") else templates[[f]]
    p <- check_literals(typed_numbers(tmpl), literals, res, f); if (length(p)) problems <- c(problems, paste0(f, ": ", p))
    out <- tryCatch(fill(tmpl, res), error = function(e) { problems <<- c(problems, paste0(f, ": ", conditionMessage(e))); NULL })
    if (is.null(out)) next
    if (any(grepl("@@", out, fixed = TRUE))) problems <- c(problems, paste0(f, ": an unfilled @@ marker is left"))
    path <- file.path(DIR, f); hits <- c(hits, banned_hits(out, f))
    if (!check) writeLines(out, path, useBytes = TRUE)
    else if (!file.exists(path) || !identical(out, readLines(path, warn = FALSE, encoding = "UTF-8"))) problems <- c(problems, paste(f, "differs from a fresh render of the committed JSON"))
  }
  if (!is.null(posted_body)) {
    r <- paste(readLines(file.path(DIR, OUTPUTS[2]), warn = FALSE), collapse = "\n")
    if (!identical(trimws(gsub("\r", "", posted_body)), trimws(r))) problems <- c(problems, "posted PR body differs from the rendered file")
  }
  structure(problems, banned = hits)
}
# Each check shown failing once on a planted error.
selftest <- function() {
  res <- load_results(); f <- OUTPUTS[1]; tm <- readLines(file.path(DIR, paste0(f, ".tmpl")), warn = FALSE, encoding = "UTF-8")
  lit <- read.csv(file.path(DIR, paste0(NAME, "_literals.csv")), colClasses = "character")
  if (length(render(TRUE))) stop("selftest: baseline has problems")
  r2 <- res; r2$text$clutchTsPct$top <- "0.99 (0.98 to 1.00) at 10"
  with_line <- function(x) stats::setNames(list(c(tm, x)), f)
  cases <- list(changed_figure = render(TRUE, res = r2), typed_number = render(TRUE, templates = with_line("A figure typed by hand: 0.42.")),
    missing_key = render(TRUE, templates = with_line("{{stats.no_such_key|%.2f}}")),
    bad_literal = render(TRUE, literals = rbind(lit, data.frame(file = f, line = "1", token = "1.5", class = "figure"))), posted_body = render(TRUE, posted_body = "edited by hand"),
    open_marker = render(TRUE, templates = with_line("Still to fill in: @@COUNT@@.")))
  for (k in names(cases)) cat(sprintf("%-15s caught: %s\n", k, length(cases[[k]]) > 0))
  if (!all(lengths(cases) > 0)) stop("selftest failed"); cat("SELFTEST PASSED\n")
}
args <- commandArgs(TRUE)
if ("--selftest" %in% args) { selftest(); quit(save = "no") }
pb <- if (length(i <- grep("^--posted-body=", args))) paste(readLines(sub("^--posted-body=", "", args[i]), warn = FALSE), collapse = "\n") else NULL
p <- render("--check" %in% args, pb); b <- attr(p, "banned")
if (length(b)) cat("banned words for the review to rule on:", paste0("  ", b), sep = "\n")
if (length(p)) { cat(paste0("PROBLEM: ", p), sep = "\n"); quit(status = 1) }
cat(if ("--check" %in% args) "render check passed\n" else "rendered\n")
