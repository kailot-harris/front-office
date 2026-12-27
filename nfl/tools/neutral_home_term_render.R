# ==============================================================================
# tools/neutral_home_term_render.R - fills the write-up and PR body of the neutral-site study
# (NFL_analytics#498) from the committed results, so no figure is typed by hand.
#   Rscript tools/neutral_home_term_render.R            write both files
#   Rscript tools/neutral_home_term_render.R --check    exit 1 if either differs, or a template
#                                                       holds a number not in the literals list
# `{{ expr }}` is R code: r = results JSON, ru = rules JSON, n(x, d) = number to d decimals.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
check <- "--check" %in% commandArgs(TRUE)
at <- function(f) file.path("docs/research", paste0("neutral_home_term_", f))
r <- fromJSON(at("study_results.json")); ru <- fromJSON(at("rules.json"))
literals <- read.csv(at("literals.csv"), colClasses = "character")$text

n <- function(x, d = 0) {
  if (length(x) != 1 || is.na(x)) stop("expected one number")
  s <- formatC(round(x, d), format = "f", digits = d, big.mark = ",")
  if (grepl("^-0\\.?0*$", s)) s <- sub("^-", "", s)
  sub("^-", "\u2212", s)
}
pc <- function(k, of) sprintf("%s of %s (%s%%)", n(k), n(of), n(100 * k / of, 1))
row_of <- function(cmp, check = "all games in the set", block = "home_team_season") {
  t <- r$comparisons[[cmp]]$intervals; t[t$check == check & t$block == block, ] }
# "estimate (low to high; k blocks)"
iv <- function(cmp, check = "all games in the set", block = "home_team_season", d = 4) {
  x <- row_of(cmp, check, block); stopifnot(nrow(x) == 1)
  sprintf("%s (%s to %s; %s %s blocks%s)", n(x$estimate, d), n(x$lo, d), n(x$hi, d), n(x$n_blocks),
          if (block == "season") "season" else "home-club season", if (x$n_blocks < 30) ", optimistic" else "") }
lines_of <- function(x) paste(x, collapse = "\n")

banned <- "\\b(caus\\w+|because|best|edge|value|spread|line|odds|bet\\w*|wager\\w*|slightly|shrunk|leans)\\b"
bad <- FALSE
for (f in c("study.md", "pr_body.md")) {
  tmpl <- paste(readLines(at(paste0(f, ".tmpl")), encoding = "UTF-8", warn = FALSE), collapse = "\n")
  bare <- gsub("\\{\\{.*?\\}\\}", " ", tmpl, perl = TRUE)
  for (l in literals[order(-nchar(literals))]) bare <- gsub(l, " ", bare, fixed = TRUE)
  typed <- regmatches(bare, gregexpr("[^\\s]*[0-9][^\\s]*", bare, perl = TRUE))[[1]]
  if (length(typed)) { bad <- TRUE; message(f, ": typed numbers not in the literals list: ", paste(unique(typed), collapse = " | ")) }
  repeat {
    m <- regexpr("\\{\\{.*?\\}\\}", tmpl, perl = TRUE)
    if (m < 0) break
    e <- substr(tmpl, m + 2, m + attr(m, "match.length") - 3)
    v <- as.character(eval(parse(text = e)))
    if (length(v) != 1 || is.na(v)) stop("{{", e, "}} did not give one value")
    tmpl <- paste0(substr(tmpl, 1, m - 1), v, substr(tmpl, m + attr(m, "match.length"), nchar(tmpl)))
  }
  words <- unique(tolower(regmatches(tmpl, gregexpr(banned, tmpl, ignore.case = TRUE, perl = TRUE))[[1]]))
  cat(f, "- words for the review to rule on:", if (length(words)) paste(words, collapse = ", ") else "none", "\n")
  out <- strsplit(enc2utf8(tmpl), "\n", fixed = TRUE)[[1]]
  if (!check) write_lines_atomic(out, at(f))
  else if (!identical(readLines(at(f), encoding = "UTF-8", warn = FALSE), out)) { bad <- TRUE; message(f, ": differs from the results") }
}
if (bad) quit(status = 1)
cat(if (check) "render check passed\n" else "written\n")
