# tools/clutch_defense_reliability_render.R - render the clutch and defense reliability write-up and
# PR body from the results JSON (stat-study v1.3, verification recipe 1; front-office#384).
# Helpers are those of NFL_analytics tools/players_hub_reliability_render.R; load_results() differs. Every figure in a template is
# {{key.path|sprintf-format}}; other numbers must be listed in clutch_defense_reliability_literals.csv.
# Usage: Rscript tools/clutch_defense_reliability_render.R [--check | --selftest] [--posted-body=<file>]
suppressPackageStartupMessages(library(jsonlite))
DIR <- "docs/research"; NAME <- "clutch_defense_reliability"; OUTPUTS <- paste0(NAME, c("_study.md", "_pr_body.md"))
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
  res$rev <- fromJSON(file.path(dir, paste0(NAME, "_review_checks.json")), simplifyVector = FALSE)
  rc <- res$stats$rimDfgDelta$checks   # every pre-set check of rim shooting allowed, and how many miss the early-read bar
  rs <- vapply(c(rc[c("rest_of_season", "uncentred", "with_2020", "with_2026", "by_player_season")], rc$each_position_alone, rc$leave_one_season_out), function(x) x$status, "")
  res$rim_checks <- list(run = length(rs), hidden = sum(rs == "hidden")); nm <- res$stats$versatilityScore_named$split_half
  res$named_late <- list(a = Filter(function(x) x$n == 2500, nm)[[1]]$r, b = Filter(function(x) x$n == 3000, nm)[[1]]$r)
  reach <- function(v) if (is.null(v)) "not reached" else sprintf("%d", as.integer(v))
  at <- function(s, n) Filter(function(x) x$n == n, s$split_half)[[1]]
  ends <- function(s, n) if (is.null(n)) "" else { x <- at(s, n); sprintf(" (r %.2f, %.2f to %.2f; %d)", x$r, x$r_lo, x$r_hi, as.integer(x$n_players)) }
  ck <- function(x) if (is.null(x)) "not run" else sprintf("%s (%s)", STATUS_WORDS[[x$status]], if (is.null(x$max_r)) "no r" else sprintf("%.2f", x$max_r))
  missed <- function(s, bar) { z <- Filter(function(x) x$bar == bar, s$crossings$split_half)[[1]]$share_not_reached; if (is.null(z)) "n/a" else sprintf("%.0f%%", 100 * z) }
  cross <- function(s, bar) { z <- Filter(function(x) x$bar == bar, s$crossings$split_half)[[1]]; if (is.null(z$lo)) "not reached" else sprintf("%s to %s", reach(z$lo), reach(z$hi)) }
  res$text <- lapply(res$stats, function(s) { top <- at(s, s$max_r_n); k <- s$checks
    left <- k$leave_one_season_out; low <- vapply(left, function(x) x$max_r, 0)
    lost <- vapply(Filter(function(x) x$status == "hidden", left), function(x) as.character(x$left_out), "")
    fm <- s$final_minimum
    list(verdict = STATUS_WORDS[[s$verdict]], final = STATUS_WORDS[[if (is.null(s$final_status)) s$verdict else s$final_status]],
      minimum = reach(fm), at_minimum = if (is.null(fm)) "n/a" else sub("^ [(](.*)[)]$", "\\1", ends(s, fm)), realised = if (is.null(fm)) "n/a" else sprintf("%.0f", at(s, fm)$mean_realised_units),
      ranked = paste0(reach(s$ranked_minimum), ends(s, s$ranked_minimum)), early = paste0(reach(s$early_read_minimum), ends(s, s$early_read_minimum)),
      top = sprintf("%.2f (%.2f to %.2f) at %s", top$r, top$r_lo, top$r_hi, format(as.integer(top$n), big.mark = ",")), top_players = sprintf("%d", as.integer(top$n_players)),
      last = sprintf("%s (%d)", format(as.integer(s$last_n), big.mark = ","), as.integer(s$last_n_players)), top_sb = sprintf("%.2f", top$r_sb),
      early_missed = missed(s, 0.5), early_interval = cross(s, 0.5), rest = ck(k$rest_of_season), raw = ck(k$uncentred), with_2020 = ck(k$with_2020), with_2026 = ck(k$with_2026),
      season_alone = ck(k$by_player_season), c = ck(k$each_position_alone$C), f = ck(k$each_position_alone$F), g = ck(k$each_position_alone$G),
      leave = paste(STATUS_WORDS[strsplit(s$checks$leave_one_statuses, ", ")[[1]]], collapse = " or "), leave_range = sprintf("%.2f to %.2f", min(low), max(low)),
      lost_without = if (length(lost)) paste(lost, collapse = ", ") else "none", missing = sum(vapply(s$split_half, function(x) as.integer(x$n_missing), 0L)))
  })
  pub <- res$stats[!grepl("_(fg|named)$", names(res$stats))]; fs <- vapply(pub, function(s) if (is.null(s$final_status)) s$verdict else s$final_status, "")
  res$counts <- list(rank = sum(fs == "ranked"), early = sum(fs == "early_read"), hidden = sum(fs == "hidden"), published = length(fs), curves = length(res$stats))
  # The owner's stricter choices, kept apart from the study's verdicts; `shown` counts what the site shows after them.
  od <- fromJSON(file.path(dir, paste0(NAME, "_owner_decisions.json")), simplifyVector = FALSE)$decisions; names(od) <- vapply(od, `[[`, "", "key")
  if (!all(names(od) %in% names(fs)) || any(vapply(od, `[[`, "", "study_status") != fs[names(od)])) stop("owner decisions do not match the study's statuses")
  dates <- unique(vapply(od, `[[`, "", "date")); if (length(dates) != 1L) stop("owner decisions carry more than one date")
  res$owner <- c(list(date = dates), od); after <- replace(fs, names(od), vapply(od, `[[`, "", "status"))
  res$shown <- list(rank = sum(after == "ranked"), early = sum(after == "early_read"), hidden = sum(after == "hidden"))
  tab <- function(t, f) sum(vapply(t, function(x) as.numeric(x[[f]]), 0))
  base <- as.character(unlist(res$settings$seasons)); by_season <- function(t) Filter(function(x) as.character(x$season) %in% base, t)
  cl <- by_season(res$audit$tables$clutch); df <- by_season(res$audit$tables$defense)
  res$data <- list(seasons = length(base), clutch_plays = tab(cl, "clutch_plays"), games = tab(cl, "games"), clutch_players = tab(cl, "clutch_players"), possessions = tab(df, "possessions"),
    possessions_short = tab(df, "possessions_with_a_defender_missing"), shots = tab(df, "shots"), rim_shots = tab(df, "rim_shots"), shots_unmatched = tab(df, "shots_without_possession"))
  res$data$short_share <- 100 * res$data$possessions_short / res$data$possessions
  res$data$rim_share <- 100 * res$data$rim_shots / res$data$shots
  o <- read.csv(file.path(dir, paste0(NAME, "_own_team_check.csv"))); pick <- function(k, n) { x <- o[o$key == k & o$n == n, ]; list(study = x$r_study, without = x$r_without) }
  res$own <- list(rim = pick("rimDfgDelta", 1000), rim_top = max(o$r_without[o$key == "rimDfgDelta"], na.rm = TRUE), vers = pick("versatilityScore", 1000), named = pick("versatilityScore_named", 1000))
  sc <- fromJSON(file.path(dir, paste0(NAME, "_second_checks.json")), simplifyVector = FALSE); res$sc <- sc
  res$own$shot_share <- 100 * sc$shots_own_team / sc$shots; res$own$rim_share <- 100 * sc$rim_shots_own_team / sc$rim_shots; res$own$position_share <- 100 * sc$site_position_differs / sc$named_shooters_shots
  res$runs <- fromJSON(file.path(dir, paste0(NAME, "_runs.json")), simplifyVector = FALSE)
  h <- read.csv(file.path(dir, paste0(NAME, "_handcheck.csv")), colClasses = "character")
  res$handcheck <- list(drawn = nrow(h), read = sum(nzchar(h$seen)), wrong = sum(h$verdict != "correct"), plays = sum(h$kind == "late-game play"), shots = sum(h$kind != "late-game play"))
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
    if (any(grepl("@@", out, fixed = TRUE))) problems <- c(problems, paste0(f, ": open marker @@ on line ", paste(grep("@@", out, fixed = TRUE), collapse = ", ")))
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
  r2 <- res; r2$text$clutchPoints$top <- "0.99 (0.98 to 1.00) at 10"
  with_line <- function(x) stats::setNames(list(c(tm, x)), f)
  cases <- list(changed_figure = render(TRUE, res = r2), typed_number = render(TRUE, templates = with_line("A figure typed by hand: 0.42.")),
    missing_key = render(TRUE, templates = with_line("{{stats.no_such_key|%.2f}}")),
    bad_literal = render(TRUE, literals = rbind(lit, data.frame(file = f, line = "1", token = "1.5", class = "figure"))), posted_body = render(TRUE, posted_body = "edited by hand"),
    open_marker = render(TRUE, templates = with_line("Result: @@RESULT@@")))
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
