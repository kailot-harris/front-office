# Renders the write-up of the 2003-2025 quarterback-backup backtest (NFL_analytics#490), and the PR body of both studies, from their JSON files.
#   Rscript tools/qb_backup_history_render.R            write
#   Rscript tools/qb_backup_history_render.R --check    exit 1 on any difference or typed figure
source("tools/qb_backup_rule_render.R")
render_history <- function(dir, check = FALSE) render(dir, "qb_backup_history", check, files = c("_study.md", "_pr_body.md"),
  extra = list(r26 = "qb_backup_rule_study_results.json", v26 = "qb_backup_rule_verification.json"))
if (sys.nframe() == 0) {
  p <- render_history("docs/research", check = "--check" %in% commandArgs(TRUE))
  cat("banned-word hits:", if (length(attr(p, "banned"))) paste0("\n  ", attr(p, "banned")) else "none", "\n")
  if (length(p)) { cat("PROBLEMS\n", paste0("  ", p, "\n")); quit(status = 1) }
  cat("render ok\n")
}
