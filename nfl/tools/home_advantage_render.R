# ==============================================================================
# tools/home_advantage_render.R
# Renders a markdown template for the home advantage study (NFL_analytics#439), filling every
# `{{ expr }}` with an R expression evaluated against the committed results JSON, so that no
# figure in the write-up or PR body is typed by hand.
#
#   Rscript tools/home_advantage_render.R <template> <out>           write <out>
#   Rscript tools/home_advantage_render.R --check <template> <out>   exit 1 if <out> differs
#
# In expressions: `r` = results, `fz` = frozen settings, `fit` = fit-phase file, and
# `sp` = post-hoc supplement, `am` = dated amendment (post hoc), n(x, d) number to d decimals, pc(x, d) percent, iv(lo, hi, d) "lo to hi", ivb(x, d) an
# interval list with its block count, cnt(x) whole number with thousands separator.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
args <- commandArgs(TRUE)
check <- identical(args[1], "--check")
if (check) args <- args[-1]
if (length(args) != 2) stop("usage: home_advantage_render.R [--check] <template> <out>")
dir <- file.path("docs", "research")
r <- fromJSON(file.path(dir, "home_advantage_study_results.json"), simplifyVector = TRUE)
fz <- fromJSON(file.path(dir, "home_advantage_frozen.json"))
fit <- fromJSON(file.path(dir, "home_advantage_fit.json"))
sp <- fromJSON(file.path(dir, "home_advantage_supplement.json"))
am <- fromJSON(file.path(dir, "home_advantage_amendment.json"))
ru <- fromJSON(file.path(dir, "home_advantage_rules.json"))
source(file.path("R", "atomic_write.R"))
ne <- r$audit$neutral_and_elsewhere           # neutral and played-elsewhere games
sc <- r$audit$season_counts                    # per-season counts

n <- function(x, d = 2) {
  if (length(x) != 1 || is.na(x)) stop("render: expected one number")
  s <- formatC(round(x, d), format = "f", digits = d, big.mark = ",")
  sub("^-", "−", s)
}
pc <- function(x, d = 1) paste0(n(100 * x, d), "%")
cnt <- function(x) n(x, 0)
iv <- function(lo, hi, d = 2) paste(n(lo, d), "to", n(hi, d))
ivb <- function(x, d = 4) paste0(iv(x$lo, x$hi, d), " (", cnt(x$n_blocks), " blocks",
                                  if (x$n_blocks < 30) ", fewer than 30" else "", ")")
# Detectable size: half the width of an interval (differences smaller than this cannot be told apart).
hw <- function(x, d = 4) n((x$hi - x$lo) / 2, d)

render <- function(lines) {
  out <- character(length(lines))
  for (i in seq_along(lines)) {
    s <- lines[i]
    repeat {
      m <- regexpr("\\{\\{(.*?)\\}\\}", s, perl = TRUE)
      if (m < 0) break
      expr <- substr(s, m + 2, m + attr(m, "match.length") - 3)
      val <- tryCatch(as.character(eval(parse(text = expr))),
                      error = function(e) stop(sprintf("line %d: {{%s}}: %s", i, expr, conditionMessage(e))))
      if (length(val) != 1) stop(sprintf("line %d: {{%s}} gave %d values", i, expr, length(val)))
      s <- paste0(substr(s, 1, m - 1), val, substr(s, m + attr(m, "match.length"), nchar(s)))
    }
    out[i] <- s
  }
  out
}
# Typed numbers: outside {{ }} and `code`, a template may hold only years, small whole numbers
# (0 to 5: part numbers, list items) and the rule constants below, each with its source. Any
# other number must come from a JSON file through a placeholder; the render stops otherwise.
TYPED_OK <- c(
  "0.5", "0.7",          # rules: early-read and rank bars for r
  "30",                  # rules: fewer than 30 blocks or games is labelled / too few to judge
  "95",                  # rules: 95% intervals
  "0.1",                 # supplement grid step
  "1.2",                 # stat-study v1.2
  "1e-12", "1e-4", "1e-6")  # tolerances and the log-loss clamp, stated in rules and script
typed_numbers <- function(lines) {
  bad <- character(0)
  for (i in seq_along(lines)) {
    s <- gsub("\\{\\{.*?\\}\\}", " ", lines[i], perl = TRUE)
    s <- gsub("`[^`]*`", " ", s)
    s <- gsub("\\]\\([^)]*\\)", "]", s)
    s <- gsub("#[0-9]+", " ", s)
    s <- gsub("[0-9]{4}-[0-9]{2}-[0-9]{2}", " ", s)          # dates
    s <- gsub("[0-9]{1,2}:[0-9]{2}(:[0-9]{2})?", " ", s)      # local times
    s <- gsub("^\\s*[0-9]+\\. ", " ", s)
    tok <- regmatches(s, gregexpr("(?<![A-Za-z0-9_.])[0-9][0-9,]*(\\.[0-9]+)?(e-?[0-9]+)?(?![A-Za-z0-9_])", s, perl = TRUE))[[1]]
    tok <- sub("[.,]+$", "", tok)
    for (t in tok) {
      v <- suppressWarnings(as.numeric(gsub(",", "", t)))
      year <- grepl("^(19|20)[0-9]{2}$", t)
      small <- grepl("^[0-5]$", t)
      if (!(year || small || t %in% TYPED_OK)) bad <- c(bad, sprintf("line %d: %s", i, t))
    }
  }
  bad
}
tmpl <- readLines(args[1], encoding = "UTF-8", warn = FALSE)
typed <- typed_numbers(tmpl)
if (length(typed)) {
  message("TYPED NUMBERS in ", args[1], " (use a placeholder):\n  ", paste(typed, collapse = "\n  "))
  quit(save = "no", status = 1)
}
txt <- render(tmpl)
txt <- unlist(strsplit(paste(txt, collapse = "\n"), "\n", fixed = TRUE))
if (check) {
  cur <- readLines(args[2], encoding = "UTF-8", warn = FALSE)
  if (!identical(cur, txt)) {
    bad <- which(cur[seq_len(min(length(cur), length(txt)))] != txt[seq_len(min(length(cur), length(txt)))])
    message("MISMATCH in ", args[2], ": lines ", paste(head(bad, 10), collapse = ", "),
            if (length(cur) != length(txt)) " (line counts differ)" else "")
    quit(save = "no", status = 1)
  }
  message("OK: ", args[2], " matches the results JSON")
} else {
  write_lines_atomic(enc2utf8(txt), args[2])
  message("written: ", args[2])
}
