# ==============================================================================
# tests/test_home_by_state_render.R - the #564 write-up is the render of its template
#
# Every figure in docs/research/home_by_state_study.md must come from a keyed token in
# home_by_state_study.template.md. This test (1) re-renders and compares, and (2) fails
# on any decimal number written into the template outside a token or comment.
# Usage: Rscript tests/test_home_by_state_render.R   (from the repo root or tests/)
# ==============================================================================
REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)
failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
tpl <- paste(readLines("docs/research/home_by_state_study.template.md", encoding = "UTF-8", warn = FALSE), collapse = "\n")
bare <- gsub("<!--.*?-->", "", gsub("\\{\\{.*?\\}\\}", "", tpl))
bare <- gsub("`[^`]*`", "", bare)                   # code spans: file names, commits, function names
dec <- regmatches(bare, gregexpr("(?<![0-9A-Za-z_.])-?[0-9]+\\.[0-9]+(?![0-9])", bare, perl = TRUE))[[1]]
allowed <- c("2.40", "0.5", "0.7", "1.96", "2.8")    # rule and method constants
bad <- setdiff(dec, allowed)
ok(paste0("template has no bare decimal figures (found: ", paste(bad, collapse = ", "), ")"), length(bad) == 0)
rc <- system2(file.path(R.home("bin"), "Rscript"), c("tools/home_by_state_render.R", "--check"), stdout = TRUE, stderr = TRUE)
st <- attr(rc, "status")
ok(paste("write-up equals the render of its template:", paste(rc, collapse = " ")), is.null(st) || st == 0)
cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0) quit(status = 1)
