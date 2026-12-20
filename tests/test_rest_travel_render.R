# ==============================================================================
# tests/test_rest_travel_render.R - the rest-and-travel write-up equals the rendering of its
# template from the committed results JSONs (NBA_analytics#570, added after review of PR 574).
# Needs no cache: reads docs/research/rest_travel_*.json and the template only, so CI catches a
# later hand edit of docs/research/rest_travel_study.md or a figure typed into a template.
# Usage: Rscript tests/test_rest_travel_render.R
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
source(file.path("tools", "rest_travel_render.R"))
D <- file.path("docs", "research")
fails <- 0L
ck <- rt_check_writeup(file.path(D, "rest_travel_study.template.md"), file.path(D, "rest_travel_study.md"), D)
pr <- rt_template_problems(file.path(D, "rest_travel_pr_body.template.md"))
for (p in c(ck$problems, pr)) { cat("FAIL:", p, "\n"); fails <- fails + 1L }
invisible(rt_render(file.path(D, "rest_travel_pr_body.template.md"), D))   # every PR-body key resolves
# the checker itself must catch a hand edit and a typed decimal
tmp <- tempfile(fileext = ".md"); writeLines(sub("\n$", "", sub("8,396", "8,397", ck$text, fixed = TRUE)), tmp)
if (!length(rt_check_writeup(file.path(D, "rest_travel_study.template.md"), tmp, D)$problems)) { cat("FAIL: a hand edit was not caught\n"); fails <- fails + 1L }
tt <- tempfile(fileext = ".md"); writeLines(c("lambda was 1.05 and two of them"), tt)
if (length(rt_template_problems(tt)) < 2) { cat("FAIL: a typed decimal or number word was not caught\n"); fails <- fails + 1L }
# quoted-constant rule: a decimal in a code span passes only if it is a listed constant found in its source file
tq <- tempfile(fileext = ".md"); writeLines("home term `2.40`, sigma `11.8`", tq)
if (length(rt_template_problems(tq))) { cat("FAIL: a quoted production constant was refused\n"); fails <- fails + 1L }
writeLines("a result in code `1.05`", tq)
if (!length(rt_template_problems(tq))) { cat("FAIL: a decimal hidden in a code span was not caught\n"); fails <- fails + 1L }
cat(sprintf("%d figures rendered from JSON keys; %d failures\n", ck$figures, fails))
if (fails) quit(status = 1)
