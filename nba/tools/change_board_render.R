# ==============================================================================
# tools/change_board_render.R - render the Change board write-up and PR body from
# the results JSON (stat-study v1.3, verification recipe 1; NBA_analytics#613, #620).
#
# Which study: env CB_RULES_JSON (default docs/research/change_board_rules.json, #613); every
# file below is prefixed with the rules' `name` (<name> = change_board, change_board_stats).
# Templates: docs/research/<name>.md.tmpl, <name>_pr_body.md.tmpl.
# Every figure is {{key.path|sprintf-format}} ({{key.path|format|na}}: null renders "n/a") bound to docs/research/<name>_results.json
# (array elements by 1-based index). Numbers typed outside a placeholder must be listed in
# docs/research/<name>_literals.csv (file, line, token, class: year/season/issue/section).
# Files bound when present: <name>_rederive.json, _addendum.json, _minutes_results.json
# (#613 Amendment 1), _handcheck.csv, _listed_real.csv.
#
# Usage: Rscript tools/change_board_render.R            # write the rendered files
#        Rscript tools/change_board_render.R --check    # fail on any difference or typed number
#        Rscript tools/change_board_render.R --selftest # show the checks failing on planted errors
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
DIR <- "docs/research"
RULES_JSON <- { p <- Sys.getenv("CB_RULES_JSON"); if (nzchar(p)) p else file.path(DIR, "change_board_rules.json") }
RULES_ <- fromJSON(RULES_JSON, simplifyVector = FALSE)
NAME <- RULES_$name
MINUTES_STUDY <- !is.null(RULES_$amendment_1$stats)
source("tools/change_board_study_lib.R"); cbs_lock_script("tools/change_board_render.R", "change_board_render")   # owner 2026-12-24: runs only under the compute lock
if (is.null(NAME) || !nzchar(NAME)) stop("rules file has no name: ", RULES_JSON)
OUTPUTS <- c(writeup = paste0(NAME, ".md"), pr_body = paste0(NAME, "_pr_body.md"))
LITERAL_CLASSES <- c("year", "season", "issue", "section")
TERMS <- c("md5", "sha1", "sha256", "utf-8")   # words that contain digits; never a figure
BANNED <- c("caused", "because", "best", "won the game for", "spread", "odds", "line", "value", "edge",
            "slightly better", "a small gain", "leans", "significant", "bet", "betting", "wager", "will", "breakout")

get_key <- function(x, path) {
  for (k in strsplit(path, ".", fixed = TRUE)[[1]]) {
    if (grepl("^[0-9]+$", k)) {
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
    f <- if (length(parts) > 1 && nzchar(parts[2])) parts[2] else NULL
    # {{key|fmt|na}}: a null value (no real listing to divide by, no check for that view) renders as
    # "n/a" instead of failing; a key that does not exist still fails.
    if (length(parts) > 2 && parts[3] == "na") { v <- tryCatch(get_key(res, parts[1]), error = function(e) if (grepl("is null", conditionMessage(e))) NULL else stop(e))
      return(if (is.null(v)) "n/a" else fmt_value(v, f)) }
    fmt_value(get_key(res, parts[1]), f)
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
# The results JSON, plus the second derivation (change_board_rederive.json), the figures added
# after the run by tools/change_board_addendum.R (change_board_addendum.json), the hand-check
# counts (change_board_handcheck.csv), post-hoc counts from the listed rows
# (change_board_listed_real.csv; found by the hand-check, exploratory) and the rules commit
# (git log of the rules JSON), and the fixed-minutes check (change_board_minutes_results.json,
# rules Amendment 1; tools/change_board_minutes_check.R).
opt_json <- function(dir, suffix) { f <- file.path(dir, paste0(NAME, suffix)); if (file.exists(f)) fromJSON(f, simplifyVector = FALSE) else NULL }
load_results <- function(dir = DIR) {
  res <- fromJSON(file.path(dir, paste0(NAME, "_results.json")), simplifyVector = FALSE)
  res$rederive <- opt_json(dir, "_rederive.json")
  res$addendum <- opt_json(dir, "_addendum.json")   # #613 fix round 1: added after the run
  res$owner_decision <- opt_json(dir, "_owner_decision.json")   # owner 2026-12-24: the shown views
  res$crosscheck <- opt_json(dir, "_crosscheck.json")   # #620 study fix round 1: checks added after the review
  # #613 rules Amendment 1 (the fixed-minutes check) is the amendment_1 that names stats; #620's amendment_1
  # is a rules amendment with no check of its own, so no minutes results and no -Samendment_1 receipt.
  res$minutes <- if (MINUTES_STUDY) opt_json(dir, "_minutes_results.json") else NULL
  hf <- file.path(dir, paste0(NAME, "_handcheck.csv"))
  if (file.exists(hf)) { h <- read.csv(hf, stringsAsFactors = FALSE)
    res$handcheck <- list(drawn = nrow(h), read = sum(nzchar(h$seen)), correct = sum(h$verdict == "correct"),
                          wrong = sum(h$verdict %in% c("false positive", "false negative")), unclear = sum(h$verdict == "unclear")) }
  L <- read.csv(file.path(dir, paste0(NAME, "_listed_real.csv")), stringsAsFactors = FALSE)
  if (!"earlier" %in% names(L)) { L$earlier <- L$earlier36; L$recent <- L$recent36 }   # #613 CSV: per-36 column names
  zs <- L$earlier == 0 | L$recent == 0
  res$posthoc <- list(listed = nrow(L), zero_side = sum(zs), zero_side_blk = sum(zs & L$stat == "blk"), zero_side_fg3m = sum(zs & L$stat == "fg3m"))
  # Rules receipts (fix round 2): the original rules are the commit that added the rules JSON (the first
  # run's rules); Amendment 1 is the commit that added its "amendment_1" block. Neither moves when the file
  # changes later. receipt_problems() checks each against the run that used it.
  rules <- shQuote(file.path(dir, paste0(NAME, "_rules.json")))
  res$audit$rules_commit <- system(paste("git log --diff-filter=A --format=%H --", rules), intern = TRUE)
  if (is.null(res$minutes)) return(res)
  res$minutes$audit$rules_commit <- utils::tail(system2("git", c("log", "--format=%H", "-Samendment_1", "--", rules), stdout = TRUE), 1L)
  res$minutes$audit$rules_commit_time <- system(paste("git log -1 --format=%ad --date=format:%H:%M:%S", res$minutes$audit$rules_commit), intern = TRUE)
  # Figures for the fixed-minutes write-up from the committed CSVs (fix round 2, review of the
  # fixed-minutes check, findings 2 and 3): shuffled-season means per view, the views within a set
  # tolerance of them, and the busiest view without its busiest night. Exploratory, not pre-set.
  res$minutes_post <- minutes_post(dir, res)
  res
}
MINUTES_TOLERANCE <- 0.04   # "about as often as shuffled seasons": at most this much a night above
minutes_post <- function(dir, res) {
  cn <- read.csv(file.path(dir, paste0(NAME, "_minutes_nightly_counts.csv")), stringsAsFactors = FALSE)
  s1 <- read.csv(file.path(dir, paste0(NAME, "_nightly_counts.csv")), stringsAsFactors = FALSE); s1 <- s1[s1$run == "shuffle1", ]
  bv <- res$minutes$primary$by_view
  views <- lapply(bv, function(v) {
    sm <- mean(s1$listed[s1$stat == v$stat & s1$window == v$window])
    list(stat = v$stat, window = v$window, mean = v$mean, shuffled_mean = sm, excess = v$mean - sm,
         within = v$mean - sm <= MINUTES_TOLERANCE + 1e-9, above_tenth = isTRUE(v$ratio > 0.1))
  })
  long <- max(vapply(bv, function(v) as.numeric(v$window), 0))
  above_long <- vapply(Filter(function(v) v$above_tenth && v$window == long, views), `[[`, "", "stat")
  mv <- strsplit(res$minutes$primary$max_view, " ")[[1]]
  x <- cn[cn$stat == mv[1] & cn$window == as.integer(mv[2]), ]; top <- which.max(x$listed)
  list(tolerance = MINUTES_TOLERANCE, views = views, n_views = length(views),
       n_within = sum(vapply(views, `[[`, TRUE, "within")),
       above_long = paste(above_long, collapse = ", "), n_above_long = length(above_long), long_window = long,
       max_view_top_night = x$night[top], max_view_top_listed = x$listed[top], max_view_top_season = x$season[top],
       max_view_other_nights = nrow(x) - 1L, max_view_other_listed = sum(x$listed[-top]),
       max_view_mean_without_top = mean(x$listed[-top]))
}
# A run's rules commit must be in its history; Amendment 1 must not be in the first run's history.
receipt_problems <- function(res) {
  anc <- function(a, b) system2("git", c("merge-base", "--is-ancestor", a, b)) == 0L
  p <- character()
  if (!anc(res$audit$rules_commit, res$audit$source_commit)) p <- c(p, "rules commit is not in the first run's history")
  if (is.null(res$minutes)) return(p)
  if (anc(res$minutes$audit$rules_commit, res$audit$source_commit)) p <- c(p, "the first run's rules commit is Amendment 1 or later")
  if (!anc(res$minutes$audit$rules_commit, res$minutes$audit$source_commit)) p <- c(p, "Amendment 1 is not in the fixed-minutes run's history")
  if (identical(res$audit$rules_commit, res$minutes$audit$rules_commit)) p <- c(p, "the two rules commits are the same")
  p
}
render <- function(dir = DIR, check = FALSE, posted_body = NULL, res = NULL, literals = NULL, templates = NULL) {
  if (is.null(res)) res <- load_results(dir)
  if (is.null(literals)) literals <- read.csv(file.path(dir, paste0(NAME, "_literals.csv")), colClasses = "character")
  problems <- receipt_problems(res); hits <- character()
  for (f in OUTPUTS) {
    tmpl <- if (!is.null(templates[[f]])) templates[[f]] else readLines(file.path(dir, paste0(f, ".tmpl")), warn = FALSE, encoding = "UTF-8")
    p <- check_literals(typed_numbers(tmpl), literals, res, f); if (length(p)) problems <- c(problems, paste0(f, ": ", p))
    out <- tryCatch(fill(tmpl, res), error = function(e) { problems <<- c(problems, paste0(f, ": ", conditionMessage(e))); NULL })
    if (is.null(out)) next
    path <- file.path(dir, f); hits <- c(hits, banned_hits(out, f))
    if (check) { if (!file.exists(path) || !identical(out, readLines(path, warn = FALSE, encoding = "UTF-8"))) problems <- c(problems, paste(f, "differs from a fresh render of the committed JSON"))
    } else writeLines(out, path, useBytes = TRUE)
  }
  if (!is.null(posted_body)) {
    rendered <- paste(readLines(file.path(dir, OUTPUTS[["pr_body"]]), warn = FALSE), collapse = "\n")
    if (!identical(trimws(gsub("\r", "", posted_body)), trimws(rendered))) problems <- c(problems, "posted PR body differs from the rendered file")
  }
  structure(problems, banned = hits)
}

# Each check shown failing once on a planted error (recipes, "Every check").
selftest <- function() {
  res <- load_results()
  lit <- read.csv(file.path(DIR, paste0(NAME, "_literals.csv")), colClasses = "character")
  tm <- lapply(stats::setNames(OUTPUTS, OUTPUTS), function(f) readLines(file.path(DIR, paste0(f, ".tmpl")), warn = FALSE, encoding = "UTF-8"))
  base <- render(check = TRUE)
  cases <- list()
  # A figure moved in the JSON: #613's primary.max_mean, or for a study whose write-up does not show it (#620) a figure
  # its write-up shows (owner_decision.nights). Moving a key no template reads would catch nothing.
  r2 <- res
  if (any(grepl("{{primary.max_mean", unlist(tm), fixed = TRUE))) r2$primary$max_mean <- r2$primary$max_mean + 0.5 else r2$owner_decision$nights <- r2$owner_decision$nights + 1L
  cases$changed_figure <- render(check = TRUE, res = r2)
  t2 <- tm; t2[[1]] <- c(t2[[1]], "A figure typed by hand: 0.42.")                 # a typed number
  cases$typed_number <- render(check = TRUE, templates = t2)
  t3 <- tm; t3[[1]] <- c(t3[[1]], "{{primary.no_such_key|%.2f}}")                   # a missing key
  cases$missing_key <- render(check = TRUE, templates = t3)
  l4 <- rbind(lit, data.frame(file = OUTPUTS[[1]], line = "1", token = "1.5", class = "figure"))   # a bad literal class
  cases$bad_literal_class <- render(check = TRUE, literals = l4)
  if (!is.null(res$minutes)) {
    r5 <- res; r5$audit$rules_commit <- res$minutes$audit$rules_commit              # rules commits swapped
    r5$minutes$audit$rules_commit <- res$audit$rules_commit
    cases$swapped_rules_commits <- render(check = TRUE, res = r5)
  } else {
    r5 <- res; r5$audit$source_commit <- "0000000000000000000000000000000000000000"  # a run commit without the rules
    cases$rules_not_in_run <- render(check = TRUE, res = r5)
  }
  cat("baseline problems:", length(base), "\n")
  for (k in names(cases)) cat(sprintf("%-18s caught: %s (%d problems)\n", k, length(cases[[k]]) > 0, length(cases[[k]])))
  ok <- length(base) == 0 && all(vapply(cases, length, 0L) > 0)
  if (!ok) stop("selftest failed")
  cat("SELFTEST PASSED\n")
}

args <- commandArgs(trailingOnly = TRUE)
if ("--selftest" %in% args) { selftest(); cbs_exit(0L) }
check <- "--check" %in% args
pb <- if (length(i <- grep("^--posted-body=", args))) paste(readLines(sub("^--posted-body=", "", args[i]), warn = FALSE), collapse = "\n") else NULL
p <- render(check = check, posted_body = pb)
b <- attr(p, "banned")
if (length(b)) { cat("banned words for the review to rule on:\n"); cat(paste0("  ", b), sep = "\n") }
if (length(p)) { cat(paste0("PROBLEM: ", p), sep = "\n"); cbs_exit(1L) }
cat(if (check) "render check passed\n" else "rendered\n")
