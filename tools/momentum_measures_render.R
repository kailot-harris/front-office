# ==============================================================================
# tools/momentum_measures_render.R — Recipe 1 renderer & verifier (#156)
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

LITERAL_CLASSES <- c("year", "season", "issue", "section")
TERMS <- c("md5", "sha1", "sha256", "utf-8")

get_key <- function(x, path) {
  for (k in strsplit(path, ".", fixed = TRUE)[[1]]) {
    if (grepl("^[0-9]+$", k)) {
      i <- as.integer(k)
      if ((!is.list(x) && !is.atomic(x)) || i > length(x)) stop("no JSON key: ", path)
      x <- x[[i]]
    } else {
      if (!k %in% names(x)) stop("no JSON key: ", path)
      x <- x[[k]]
    }
    if (is.null(x)) stop("JSON key is null: ", path)
  }
  x
}

json_numbers <- function(x) {
  v <- unlist(x, use.names = FALSE)
  v <- suppressWarnings(as.numeric(v))
  v[is.finite(v)]
}

fill <- function(tmpl, res) {
  m <- gregexpr("\\{\\{[^}]+\\}\\}", tmpl)
  regmatches(tmpl, m) <- lapply(regmatches(tmpl, m), function(ph) {
    vapply(ph, function(p) {
      parts <- strsplit(gsub("^\\{\\{|\\}\\}$", "", p), "|", fixed = TRUE)[[1]]
      v <- get_key(res, parts[1])
      if (length(parts) > 1) sprintf(parts[2], v) else as.character(v)
    }, "")
  })
  tmpl
}

typed_numbers <- function(tmpl) {
  bare <- gsub("\\{\\{[^}]+\\}\\}", " ", tmpl)
  bare <- gsub(paste0("\\b(", paste(TERMS, collapse = "|"), ")\\b"), " ", bare, ignore.case = TRUE)
  hits <- gregexpr("[-+]?[0-9][0-9,]*(\\.[0-9]+)?", bare)
  out <- do.call(rbind, lapply(seq_along(bare), function(i) {
    tk <- regmatches(bare[i], hits[i])[[1]]
    if (length(tk)) data.frame(line = i, token = tk, stringsAsFactors = FALSE) else NULL
  }))
  if (is.null(out)) data.frame(line = integer(), token = character()) else out
}

check_literals <- function(t, literals, res, f) {
  bad <- character()
  if (any(!literals$class %in% LITERAL_CLASSES)) {
    bad <- c(bad, paste("literal class not allowed:", unique(literals$class[!literals$class %in% LITERAL_CLASSES])))
  }
  jv <- json_numbers(res[setdiff(names(res), c("settings", "audit"))])
  for (r in seq_len(nrow(literals))) {
    tk <- gsub(",", "", sub("^[-+]", "", literals$token[r]))
    if (!grepl(".", tk, fixed = TRUE)) next
    d <- nchar(sub("^[^.]*\\.", "", tk))
    if (any(abs(round(abs(jv), d) - as.numeric(tk)) < 1e-12)) {
      bad <- c(bad, paste0("literal equals a result value: line ", literals$line[r], " ", literals$token[r]))
    }
  }
  key <- paste(literals$file, literals$line, literals$token)
  miss <- if (nrow(t)) t[!paste(f, t$line, t$token) %in% key, ] else t
  if (nrow(miss)) bad <- c(bad, paste0("typed number not allowed: line ", miss$line, " ", miss$token))
  bad
}

BANNED <- c(
  "caused", "because", "best", "won the game for", "spread", "odds", "line",
  "value", "edge", "slightly better", "a small gain", "leans", "significant"
)

banned_hits <- function(lines, f, words = BANNED) {
  out <- character()
  for (w in words) {
    i <- grep(paste0("\\b", w, "\\b"), lines, ignore.case = TRUE)
    if (length(i)) out <- c(out, paste0(f, ": banned word '", w, "' on line ", i))
  }
  out
}

render <- function(dir, name, check = FALSE, posted_body = NULL) {
  res <- fromJSON(file.path(dir, paste0(name, "_study_results.json")), simplifyVector = FALSE)
  literals <- utils::read.csv(file.path(dir, paste0(name, "_literals.csv")), colClasses = "character")
  problems <- character()
  hits <- character()
  for (f in paste0(name, c("_study.md", "_pr_body.md"))) {
    tmpl <- readLines(file.path(dir, paste0(f, ".tmpl")), warn = FALSE)
    problems <- c(problems, paste0(f, ": ", check_literals(typed_numbers(tmpl), literals, res, f)))
    out <- fill(tmpl, res)
    path <- file.path(dir, f)
    hits <- c(hits, banned_hits(out, f))
    if (check) {
      if (!file.exists(path) || !identical(out, readLines(path, warn = FALSE))) {
        problems <- c(problems, paste(f, "differs from a fresh render"))
      }
    } else {
      writeLines(out, path)
    }
  }
  if (!is.null(posted_body)) {
    rendered <- paste(readLines(file.path(dir, paste0(name, "_pr_body.md")), warn = FALSE), collapse = "\n")
    if (!identical(trimws(gsub("\r", "", posted_body)), trimws(rendered))) {
      problems <- c(problems, "posted PR body differs from the rendered file")
    }
  }
  structure(problems[!grepl(": $", problems)], banned = hits)
}

if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  check_mode <- "--check" %in% args
  pb_eq <- grep("^--posted-body=", args, value = TRUE)
  pb_idx <- match("--posted-body", args)
  posted_path <- if (length(pb_eq)) {
    sub("^--posted-body=", "", pb_eq[1])
  } else if (!is.na(pb_idx) && length(args) > pb_idx) {
    args[pb_idx + 1L]
  } else {
    NULL
  }
  posted <- if (!is.null(posted_path)) {
    if (!file.exists(posted_path)) stop("Missing --posted-body file: ", posted_path)
    paste(readLines(posted_path, warn = FALSE), collapse = "\n")
  } else {
    NULL
  }
  probs <- render("docs/research", "momentum_measures", check = check_mode, posted_body = posted)
  bh <- attr(probs, "banned")
  if (length(bh)) cat("Banned word hits:\n", paste(" -", bh, collapse = "\n"), "\n")
  if (length(probs)) stop(paste(probs, collapse = "\n"))
  cat("Render", if (check_mode) "check" else "write", "passed.\n")
}
