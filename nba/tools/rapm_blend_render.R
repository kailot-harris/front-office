# ==============================================================================
# tools/rapm_blend_render.R
#
# Recipe 1 renderer for docs/research/rapm_blend_study.md and
# rapm_blend_pr_body.md. Supports --check, typed_numbers(), check_literals(),
# BANNED word list, posted_body comparison, and explicit failure on JSON null.
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
})

args <- commandArgs(trailingOnly = TRUE)
check_mode <- "--check" %in% args
posted_arg <- args[grepl("^--posted-body=", args)]
posted_body_path <- if (length(posted_arg) > 0L) sub("^--posted-body=", "", posted_arg[1]) else NULL

res <- jsonlite::fromJSON("docs/research/rapm_blend_study_results.json", simplifyVector = FALSE)

get_val <- function(key) {
  parts <- strsplit(key, "\\.")[[1]]
  cur <- res
  for (p in parts) {
    if (!p %in% names(cur)) stop(sprintf("Missing JSON key: %s", key))
    cur <- cur[[p]]
  }
  if (is.null(cur)) stop(sprintf("JSON key is null: %s", key))
  cur
}

fmt_val <- function(val, fmt) {
  if (fmt == "str") return(as.character(val))
  if (fmt == "int") return(as.character(as.integer(val)))
  if (fmt == "f2")  return(sprintf("%.2f", as.numeric(val)))
  if (fmt == "f4")  return(sprintf("%.4f", as.numeric(val)))
  stop(sprintf("Unknown format: %s", fmt))
}

render_tmpl <- function(tmpl_path) {
  txt <- paste(readLines(tmpl_path, warn = FALSE), collapse = "\n")
  m <- gregexpr("\\{\\{[a-zA-Z0-9_\\.]+\\|[a-z0-9]+\\}\\}", txt, perl = TRUE)
  matches <- regmatches(txt, m)[[1]]
  for (tok in unique(matches)) {
    inner <- sub("^\\{\\{", "", sub("\\}\\}$", "", tok))
    kv <- strsplit(inner, "\\|")[[1]]
    rep_val <- fmt_val(get_val(kv[1]), kv[2])
    txt <- gsub(tok, rep_val, txt, fixed = TRUE)
  }
  paste0(txt, "\n")
}

typed_numbers <- function(tmpl_path) {
  lines <- readLines(tmpl_path, warn = FALSE)
  out <- list()
  for (ln in seq_along(lines)) {
    stripped <- gsub("\\{\\{[a-zA-Z0-9_\\.]+\\|[a-z0-9]+\\}\\}", "", lines[ln], perl = TRUE)
    m <- gregexpr("\\b[0-9]+(?:-[0-9]+|\\.[0-9]+)?\\b", stripped, perl = TRUE)
    toks <- regmatches(stripped, m)[[1]]
    for (tk in toks) {
      out[[length(out) + 1L]] <- data.frame(
        file = basename(tmpl_path),
        line = ln,
        token = tk,
        stringsAsFactors = FALSE
      )
    }
  }
  if (length(out) == 0L) return(data.frame(file = character(0), line = integer(0), token = character(0)))
  do.call(rbind, out)
}

check_literals <- function(tmpl_paths, literals_path) {
  lits <- read.csv(literals_path, stringsAsFactors = FALSE)
  stopifnot(all(c("file", "line", "token", "class") %in% names(lits)))
  allowed_classes <- c("year", "season", "issue", "section")
  bad_cls <- setdiff(unique(lits$class), allowed_classes)
  if (length(bad_cls) > 0L) {
    stop(sprintf("Disallowed literal class(es): %s", paste(bad_cls, collapse = ", ")))
  }
  typed <- do.call(rbind, lapply(tmpl_paths, typed_numbers))
  if (nrow(typed) == 0L) return(invisible(TRUE))
  for (i in seq_len(nrow(typed))) {
    hit <- lits$file == typed$file[i] & as.integer(lits$line) == typed$line[i] & as.character(lits$token) == typed$token[i]
    if (!any(hit)) {
      stop(sprintf("Unlisted literal '%s' in %s:%d", typed$token[i], typed$file[i], typed$line[i]))
    }
  }
  invisible(TRUE)
}

BANNED <- c("caused", "because", "best", "won the game for", "spread", "odds", "line",
            "value", "edge", "slightly better", "a small gain", "leans", "significant",
            "bet", "bets")

check_banned <- function(txt, label) {
  hits <- character(0)
  low <- tolower(txt)
  for (w in BANNED) {
    if (grepl(paste0("\\b", w, "\\b"), low, perl = TRUE)) {
      hits <- c(hits, sprintf("%s: banned word '%s'", label, w))
    }
  }
  hits
}

study_md <- render_tmpl("docs/research/rapm_blend_study.md.tmpl")
pr_md    <- render_tmpl("docs/research/rapm_blend_pr_body.md.tmpl")

if (check_mode) {
  old_study <- paste(readLines("docs/research/rapm_blend_study.md", warn = FALSE), collapse = "\n")
  old_pr    <- paste(readLines("docs/research/rapm_blend_pr_body.md", warn = FALSE), collapse = "\n")
  problems  <- character(0)
  if (!identical(trimws(study_md), trimws(old_study))) problems <- c(problems, "rapm_blend_study.md differs")
  if (!identical(trimws(pr_md), trimws(old_pr))) problems <- c(problems, "rapm_blend_pr_body.md differs")
  if (!is.null(posted_body_path)) {
    posted <- paste(readLines(posted_body_path, warn = FALSE), collapse = "\n")
    if (!identical(trimws(pr_md), trimws(posted))) problems <- c(problems, "posted_body differs from rapm_blend_pr_body.md")
  }
  check_literals(c("docs/research/rapm_blend_study.md.tmpl", "docs/research/rapm_blend_pr_body.md.tmpl"),
                 "docs/research/rapm_blend_literals.csv")
  banned_hits <- c(check_banned(study_md, "study.md"), check_banned(pr_md, "pr_body.md"))
  attr(problems, "banned") <- banned_hits
  if (length(banned_hits) > 0L) {
    cat("BANNED_HITS:\n", paste(banned_hits, collapse = "\n"), "\n")
  }
  if (length(problems) > 0L) stop(paste(problems, collapse = "; "))
  cat("PASS: rapm_blend_render.R --check\n")
} else {
  writeLines(strsplit(study_md, "\n")[[1]], "docs/research/rapm_blend_study.md")
  writeLines(strsplit(pr_md, "\n")[[1]], "docs/research/rapm_blend_pr_body.md")
  cat("Rendered rapm_blend_study.md and rapm_blend_pr_body.md\n")
}
