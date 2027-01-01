# Renders the write-up of the quarterback-backup rule study (NFL_analytics#490) from its JSON files.
#   Rscript tools/qb_backup_rule_render.R            write
#   Rscript tools/qb_backup_rule_render.R --check    exit 1 on any difference or typed figure
# From stat-study v1.3, recipe 1. Keys: the results JSON, plus `v` (verification), `facts` and `rules`.
# The PR body covers both studies and is rendered by tools/qb_backup_history_render.R; there `r26` holds this study's results.
suppressPackageStartupMessages(library(jsonlite))
LITERAL_CLASSES <- c("year", "season", "issue", "section")
TERMS <- c("md5", "sha1", "sha256", "utf-8")
get_key <- function(x, path) {
  for (k in strsplit(path, ".", fixed = TRUE)[[1]]) {
    if (grepl("^[0-9]+$", k)) { i <- as.integer(k); if (i > length(x)) stop("no JSON key: ", path); x <- x[[i]]
    } else { if (!k %in% names(x)) stop("no JSON key: ", path); x <- x[[k]] }
    if (is.null(x)) stop("JSON key is null: ", path)
  }
  x
}
json_numbers <- function(x) { v <- suppressWarnings(as.numeric(unlist(x, use.names = FALSE))); v[is.finite(v)] }
fill <- function(tmpl, res) {
  m <- gregexpr("\\{\\{[^}]+\\}\\}", tmpl)
  regmatches(tmpl, m) <- lapply(regmatches(tmpl, m), function(ph) vapply(ph, function(p) {
    parts <- strsplit(gsub("^\\{\\{|\\}\\}$", "", p), "|", fixed = TRUE)[[1]]
    v <- get_key(res, parts[1])
    if (length(parts) == 1) as.character(v) else if (parts[2] == "big") format(v, big.mark = ",") else sprintf(parts[2], v)
  }, ""))
  tmpl
}
typed_numbers <- function(tmpl) {
  bare <- gsub("\\{\\{[^}]+\\}\\}", " ", tmpl)
  bare <- gsub(paste0("\\b(", paste(TERMS, collapse = "|"), ")\\b"), " ", bare, ignore.case = TRUE)
  hits <- gregexpr("[-+]?[0-9][0-9,]*(\\.[0-9]+)?", bare)
  out <- do.call(rbind, lapply(seq_along(bare), function(i) { tk <- regmatches(bare[i], hits[i])[[1]]
    if (length(tk)) data.frame(line = i, token = tk) else NULL }))
  if (is.null(out)) data.frame(line = integer(), token = character()) else out
}
check_literals <- function(t, literals, res, f) {
  bad <- character()
  if (any(!literals$class %in% LITERAL_CLASSES)) bad <- "literal class not allowed"
  jv <- json_numbers(res[setdiff(names(res), c("settings", "audit"))])
  for (r in seq_len(nrow(literals))) {
    tk <- gsub(",", "", sub("^[-+]", "", literals$token[r])); if (!grepl(".", tk, fixed = TRUE)) next
    d <- nchar(sub("^[^.]*\\.", "", tk))
    if (any(abs(round(abs(jv), d) - as.numeric(tk)) < 1e-12)) bad <- c(bad, paste("literal equals a result:", literals$token[r]))
  }
  miss <- t[!paste(f, t$line, t$token) %in% paste(literals$file, literals$line, literals$token), ]
  if (nrow(miss)) bad <- c(bad, paste0("typed number not allowed: line ", miss$line, " ", miss$token))
  bad
}
# Study wording only; the repo's own policy guard covers its word list.
BANNED <- c("caused", "because", "best", "won the game for", "line", "value", "edge", "slightly better", "a small gain", "leans", "significant")
render <- function(dir, name, check = FALSE, files = "_study.md", extra = NULL) {
  js <- function(x) fromJSON(file.path(dir, paste0(name, x)), simplifyVector = FALSE)
  res <- c(js("_study_results.json"), list(v = js("_verification.json"), facts = js("_facts.json"), rules = js("_rules.json")),
    lapply(extra, function(f) fromJSON(file.path(dir, f), simplifyVector = FALSE)))
  literals <- read.csv(file.path(dir, paste0(name, "_literals.csv")), colClasses = "character")
  problems <- character(); hits <- character()
  for (f in paste0(name, files)) {
    tmpl <- readLines(file.path(dir, paste0(f, ".tmpl")), warn = FALSE, encoding = "UTF-8")
    bad <- check_literals(typed_numbers(tmpl), literals, res, f); if (length(bad)) problems <- c(problems, paste0(f, ": ", bad))
    out <- fill(tmpl, res); path <- file.path(dir, f)
    for (w in BANNED) { i <- grep(paste0("\\b", w, "\\b"), out, ignore.case = TRUE); if (length(i)) hits <- c(hits, paste0(f, ": '", w, "' on ", paste(i, collapse = ","))) }
    if (!check) { con <- file(path, "wb"); writeLines(enc2utf8(out), con, useBytes = TRUE); close(con)
    } else if (!file.exists(path) || !identical(out, readLines(path, warn = FALSE, encoding = "UTF-8"))) problems <- c(problems, paste(f, "differs from a fresh render"))
  }
  structure(problems, banned = hits)
}
if (sys.nframe() == 0) {
  p <- render("docs/research", "qb_backup_rule", check = "--check" %in% commandArgs(TRUE))
  cat("banned-word hits:", if (length(attr(p, "banned"))) paste0("\n  ", attr(p, "banned")) else "none", "\n")
  if (length(p)) { cat("PROBLEMS\n", paste0("  ", p, "\n")); quit(status = 1) }
  cat("render ok\n")
}
