# The render check must fail on planted errors (works on a temporary copy; the committed files are not touched).
# CI starts the R job when a test names a changed file (.github/scripts/ci-changes.sh). Files read here:
#   qb_backup_rule_facts.json
#   qb_backup_rule_literals.csv
#   qb_backup_rule_rules.json
#   qb_backup_rule_study.md
#   qb_backup_rule_study.md.tmpl
#   qb_backup_rule_study_results.json
#   qb_backup_rule_verification.json
source("tools/qb_backup_rule_render.R")
fresh <- function() { d <- tempfile("qbr"); dir.create(d); file.copy(list.files("docs/research", "^qb_backup_rule_", full.names = TRUE), d); d }
edit <- function(f, from, to) { x <- readLines(f, encoding = "UTF-8"); y <- sub(from, to, x, fixed = TRUE); stopifnot(!identical(x, y)); writeLines(y, f, useBytes = TRUE) }
N <- "qb_backup_rule"
stopifnot(length(render(fresh(), N, TRUE)) == 0)
d <- fresh(); edit(file.path(d, paste0(N, "_study.md")), "0.2075", "0.2057"); stopifnot(any(grepl("differs", render(d, N, TRUE))))
d <- fresh(); edit(file.path(d, paste0(N, "_study_results.json")), "0.207523", "0.217523"); stopifnot(any(grepl("differs", render(d, N, TRUE))))
d <- fresh(); edit(file.path(d, paste0(N, "_study.md.tmpl")), "## Answer", "## Answer 0.31"); stopifnot(any(grepl("typed number", render(d, N, TRUE))))
d <- fresh(); edit(file.path(d, paste0(N, "_study.md.tmpl")), "{{population.scored", "{{population.none"); stopifnot(inherits(try(render(d, N, TRUE), silent = TRUE), "try-error"))
cat("qb_backup_rule_render tests passed\n")
