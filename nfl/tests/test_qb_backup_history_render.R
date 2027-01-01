# The render check must fail on planted errors (works on a temporary copy; the committed files are not touched).
# CI starts the R job when a test names a changed file (.github/scripts/ci-changes.sh). Files read here:
#   qb_backup_history_facts.json
#   qb_backup_history_literals.csv
#   qb_backup_history_pr_body.md
#   qb_backup_history_pr_body.md.tmpl
#   qb_backup_history_rules.json
#   qb_backup_history_study.md
#   qb_backup_history_study.md.tmpl
#   qb_backup_history_study_results.json
#   qb_backup_history_verification.json
#   qb_backup_rule_facts.json
#   qb_backup_rule_literals.csv
#   qb_backup_rule_rules.json
#   qb_backup_rule_study.md
#   qb_backup_rule_study.md.tmpl
#   qb_backup_rule_study_results.json
#   qb_backup_rule_verification.json
source("tools/qb_backup_history_render.R")
fresh <- function() { d <- tempfile("qbr"); dir.create(d); file.copy(list.files("docs/research", "^qb_backup_(history|rule)_", full.names = TRUE), d); d }
edit <- function(f, from, to) { x <- readLines(f, encoding = "UTF-8"); y <- sub(from, to, x, fixed = TRUE); stopifnot(!identical(x, y)); writeLines(y, f, useBytes = TRUE) }
N <- "qb_backup_history"
stopifnot(length(render_history(fresh(), TRUE)) == 0)
d <- fresh(); edit(file.path(d, paste0(N, "_study.md")), "0.2203", "0.2230"); stopifnot(any(grepl("differs", render_history(d, TRUE))))
d <- fresh(); edit(file.path(d, paste0(N, "_study_results.json")), "0.220288", "0.230288"); stopifnot(any(grepl("differs", render_history(d, TRUE))))
d <- fresh(); edit(file.path(d, paste0(N, "_study.md.tmpl")), "## Answer", "## Answer 0.31"); stopifnot(any(grepl("typed number", render_history(d, TRUE))))
d <- fresh(); edit(file.path(d, paste0(N, "_study.md.tmpl")), "{{population.scored", "{{population.none"); stopifnot(inherits(try(render_history(d, TRUE), silent = TRUE), "try-error"))
# The PR body also quotes the 2026 study, so a change there must be caught too.
d <- fresh(); edit(file.path(d, "qb_backup_rule_study_results.json"), "0.207523", "0.217523"); stopifnot(any(grepl("pr_body.md differs", render_history(d, TRUE))))
cat("qb_backup_history_render tests passed\n")
