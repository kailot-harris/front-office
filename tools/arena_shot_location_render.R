# ==============================================================================
# tools/arena_shot_location_render.R - writes the #627 write-up and PR body from
# the results JSON (stat-study v1.3, recipe 1).
# Usage: Rscript tools/arena_shot_location_render.R [--check | --self-test]
# ==============================================================================
library(jsonlite); source("R/defensive_onoff.R"); source("R/team_shot_defence.R"); source("R/arena_shot_location.R")   # for the zone cutoffs named in the text
LITERAL_CLASSES <- c("year", "season", "issue", "section")
TERMS <- c("md5", "sha1", "sha256", "utf-8")   # words that contain digits; never a figure

get_key <- function(x, path) {
  for (k in strsplit(path, ".", fixed = TRUE)[[1]]) {
    if (grepl("^[0-9]+$", k)) {                         # unnamed array element, 1-based
      i <- as.integer(k); if (!is.list(x) && !is.atomic(x) || i > length(x)) stop("no JSON key: ", path)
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

fill <- function(tmpl, res) {
  m <- gregexpr("\\{\\{[^}]+\\}\\}", tmpl)
  regmatches(tmpl, m) <- lapply(regmatches(tmpl, m), function(ph) vapply(ph, function(p) {
    parts <- strsplit(gsub("^\\{\\{|\\}\\}$", "", p), "|", fixed = TRUE)[[1]]
    v <- get_key(res, parts[1]); if (length(parts) > 1) if (parts[2] == "%,d") format(as.integer(v), big.mark = ",") else sprintf(parts[2], if (grepl("d$", parts[2])) as.integer(v) else as.numeric(v)) else as.character(v)
  }, ""))
  tmpl
}

typed_numbers <- function(tmpl) {               # code spans are NOT exempt
  bare <- gsub("\\{\\{[^}]+\\}\\}", " ", tmpl)
  bare <- gsub(paste0("\\b(", paste(TERMS, collapse = "|"), ")\\b"), " ", bare, ignore.case = TRUE)   # names, not figures
  hits <- gregexpr("[-+]?[0-9][0-9,]*(\\.[0-9]+)?", bare)
  out <- do.call(rbind, lapply(seq_along(bare), function(i) {
    tk <- regmatches(bare[i], hits[i])[[1]]
    if (length(tk)) data.frame(line = i, token = tk, stringsAsFactors = FALSE) else NULL }))
  if (is.null(out)) data.frame(line = integer(), token = character()) else out
}

check_literals <- function(t, literals, res, f) {
  bad <- character()
  if (any(!literals$class %in% LITERAL_CLASSES)) bad <- c(bad, paste("literal class not allowed:", unique(literals$class[!literals$class %in% LITERAL_CLASSES])))
  jv <- json_numbers(res[setdiff(names(res), c("settings", "audit"))])   # results only: settings/audit hold the issue, seasons, shas
  for (r in seq_len(nrow(literals))) {          # a listed token WITH a decimal point equal to a result value fails
    tk <- gsub(",", "", sub("^[-+]", "", literals$token[r])); if (!grepl(".", tk, fixed = TRUE)) next
    d <- nchar(sub("^[^.]*\\.", "", tk))
    if (any(abs(round(abs(jv), d) - as.numeric(tk)) < 1e-12)) bad <- c(bad, paste0("literal equals a result value: line ", literals$line[r], " ", literals$token[r]))
  }
  key <- paste(literals$file, literals$line, literals$token)
  miss <- if (nrow(t)) t[!paste(f, t$line, t$token) %in% key, ] else t
  if (nrow(miss)) bad <- c(bad, paste0("typed number not allowed: line ", miss$line, " ", miss$token))
  bad
}

# Section 9 and 11 words. Hits are listed, not failed: the review file rules on each.
BANNED <- c("caused", "because", "best", "won the game for", "spread", "odds", "line", "value", "edge",
            "slightly better", "a small gain", "leans", "significant")
banned_hits <- function(lines, f, words = BANNED) {
  out <- character()
  for (w in words) { i <- grep(paste0("\\b", w, "\\b"), lines, ignore.case = TRUE)
    if (length(i)) out <- c(out, paste0(f, ": banned word '", w, "' on line ", i)) }
  out
}

render <- function(dir, name, check = FALSE, posted_body = NULL) {
  res <- fromJSON(file.path(dir, paste0(name, "_study_results.json")), simplifyVector = FALSE)
  res$rederive <- fromJSON(file.path(dir, paste0(name, "_rederive.json")), simplifyVector = FALSE)
  res$cut <- list(rim = ASL_RIM_FT, lane = ASL_LANE_SPLIT_FT, deep = ASL_DEEP_FT, far = ASL_FAR_FT, top = ASL_TOP_DEG)
  res$extras <- fromJSON(file.path(dir, paste0(name, "_extras.json")), simplifyVector = FALSE)
  res$cut$hoop <- -espn_raw_to_legacy(25, 0)$y / 10; res$cut$hoop_stats <- res$cut$hoop + res$results$sources$median_dy   # hoop height on ESPN's raw scale
  res$versions <- fromJSON(file.path(dir, paste0(name, "_versions.json")), simplifyVector = FALSE)
  hc <- read.csv(file.path(dir, paste0(name, "_handcheck.csv")))
  res$handcheck <- list(drawn = nrow(hc), read = sum(nzchar(hc$seen)), wrong = sum(grepl("^false", hc$verdict)), unclear = sum(hc$verdict == "unclear"))
  res$handcheck$judged <- res$handcheck$read - res$handcheck$unclear; res$handcheck$wrong_pct <- 100 * res$handcheck$wrong / res$handcheck$judged
  literals <- read.csv(file.path(dir, paste0(name, "_literals.csv")), colClasses = "character")
  problems <- character(); hits <- character()
  for (f in paste0(name, c("_study.md", "_pr_body.md"))) {
    tmpl <- readLines(file.path(dir, paste0(f, ".tmpl")), warn = FALSE)
    problems <- c(problems, paste0(f, ": ", check_literals(typed_numbers(tmpl), literals, res, f)))
    out <- unlist(lapply(fill(tmpl, res), function(z) if (nzchar(z)) strsplit(z, "\n", fixed = TRUE)[[1]] else "")); path <- file.path(dir, f); hits <- c(hits, banned_hits(out, f))
    if (check) { if (!file.exists(path) || !identical(out, readLines(path, warn = FALSE))) problems <- c(problems, paste(f, "differs from a fresh render"))
    } else writeLines(out, path)
  }
  if (!is.null(posted_body)) {                   # posted PR body (gh pr view --json body -q .body) vs rendered file
    rendered <- paste(readLines(file.path(dir, paste0(name, "_pr_body.md")), warn = FALSE), collapse = "\n")
    if (!identical(trimws(gsub("\r", "", posted_body)), trimws(rendered))) problems <- c(problems, "posted PR body differs from the rendered file")
  }
  structure(problems[!grepl(": $", problems)], banned = hits)
}

NAME <- "arena_shot_location"; DIR <- "docs/research"; args <- commandArgs(trailingOnly = TRUE)
if ("--self-test" %in% args) {                    # each check shown failing once on a planted error
  tmp <- tempfile(); dir.create(tmp); invisible(file.copy(list.files(DIR, paste0("^", NAME), full.names = TRUE), tmp)); p <- function(x) file.path(tmp, paste0(NAME, x))
  stopifnot(length(render(tmp, NAME, TRUE)) == 0)
  a <- readLines(p("_study.md")); a[grep("^## Answer", a) + 2] <- "edited by hand"; writeLines(a, p("_study.md")); stopifnot(any(grepl("differs", render(tmp, NAME, TRUE))))
  render(tmp, NAME); b <- readLines(p("_study.md.tmpl")); writeLines(c(b, "A typed figure 12.34"), p("_study.md.tmpl")); stopifnot(any(grepl("typed number", render(tmp, NAME, TRUE))))
  stopifnot(inherits(try(fill("{{no.such}}", list(a = 1)), silent = TRUE), "try-error")); cat("PASS: hand edit, typed figure and missing key are all caught\n")
} else {
  pr <- render(DIR, NAME, "--check" %in% args); cat(attr(pr, "banned"), sep = "\n")
  if (length(pr)) { cat(pr, sep = "\n"); quit(status = 1) }; cat("PASS\n")
}
