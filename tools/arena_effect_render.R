# tools/arena_effect_render.R - render the arena-effect write-up and PR body from the
# results JSON (stat-study v1.3, verification recipe 1; NBA_analytics#626). Helpers are
# copied from tools/change_board_render.R. Every figure in a template is
# {{key.path|sprintf-format}}; other numbers must be listed in arena_effect_literals.csv.
# Usage: Rscript tools/arena_effect_render.R [--check | --selftest] [--posted-body=<file>]
suppressPackageStartupMessages(library(jsonlite))
DIR <- "docs/research"; NAME <- "arena_effect"; OUTPUTS <- paste0(NAME, c("_study.md", "_pr_body.md"))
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
# The results JSON plus counts from the committed hand-check and second-derivation CSVs.
load_results <- function(dir = DIR) {
  res <- fromJSON(file.path(dir, paste0(NAME, "_study_results.json")), simplifyVector = FALSE)
  h <- read.csv(file.path(dir, paste0(NAME, "_handcheck.csv")), stringsAsFactors = FALSE)
  res$handcheck <- list(fresh = sum(h$group == "fresh"), in_progress = sum(h$group == "in progress"), read = sum(nzchar(h$seen)), wrong = sum(h$verdict != "correct"))
  d <- read.csv(file.path(dir, paste0(NAME, "_second_derivation.csv")))
  res$second <- list(figures = nrow(d), largest_difference = max(abs(d$difference)))
  q <- res$data_quality; g <- function(k) unlist(lapply(q, `[[`, k)); fresh <- g("season") %in% unlist(res$settings$seasons_fresh)
  res$data_summary <- list(shots = sum(g("shots")[fresh]), games = sum(g("games")[fresh]), dropped_exhibition = sum(g("dropped_exhibition_shots")[fresh]),
    default_low = 100 * min(g("default_location_share")[fresh]), default_high = 100 * max(g("default_location_share")[fresh]),
    nba_games = sum(g("nba_games")[seq_len(sum(fresh))]), nba_matched = sum(g("nba_games_matched")[seq_len(sum(fresh))]))
  ci <- do.call(rbind, lapply(res$primary$checks_diff, unlist)); res$check_range <- list(n = nrow(ci), nearest = max(ci[, 2]), farthest = min(ci[, 1]))
  res$explore <- fromJSON(file.path(dir, paste0(NAME, "_previous_gap.json")), simplifyVector = FALSE)$measures
  res$pct <- list(share_rim_max = 100 * res$measures$share_rim$largest_change, share_rim_mean = 100 * res$measures$share_rim$mean_change,
    share_paint_max = 100 * res$measures$share_paint$largest_change, share_paint_mean = 100 * res$measures$share_paint$mean_change,
    player_max = 100 * res$player_rim_shift$largest_change, player_sd = 100 * res$player_rim_shift$sd_shift)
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
  r2 <- res; r2$measures$share_rim$diff$est <- r2$measures$share_rim$diff$est + 0.1
  with_line <- function(x) stats::setNames(list(c(tm, x)), f)
  cases <- list(changed_figure = render(TRUE, res = r2), typed_number = render(TRUE, templates = with_line("A figure typed by hand: 0.42.")),
    missing_key = render(TRUE, templates = with_line("{{measures.no_such_key|%.2f}}")),
    bad_literal = render(TRUE, literals = rbind(lit, data.frame(file = f, line = "1", token = "1.5", class = "figure"))), posted_body = render(TRUE, posted_body = "edited by hand"))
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
