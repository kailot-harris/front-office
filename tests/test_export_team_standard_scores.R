# tests/test_export_team_standard_scores.R  (NFL_analytics#458)
# export_web_datasets.R must run the team standard-score steps (front-office#479,
# NFL_analytics#436) on every export. Until #458 they sat behind
# `if (exists("attach_..."))` while R/team_standard_scores.R was only sourced
# later in the run, so both steps were skipped silently on every pipeline run.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
root <- normalizePath(if (basename(getwd()) == "tests") ".." else getwd(), winslash = "/")
setwd(root)

# Source the exporter the way run_full_pipeline.R does, in a fresh R session
# (this script), and check the functions exist BEFORE run_export_web_datasets()
# is called: that is the state the two steps see.
suppressPackageStartupMessages(source("config.R"))
ok("setup: team functions are not defined before the exporter is sourced",
   !exists("attach_team_epa_standard_scores", mode = "function") &&
     !exists("attach_standings_standard_scores", mode = "function"))
suppressPackageStartupMessages(source("export_web_datasets.R"))
ok("sourcing export_web_datasets.R defines attach_standings_standard_scores()",
   exists("attach_standings_standard_scores", mode = "function"))
ok("sourcing export_web_datasets.R defines attach_team_epa_standard_scores()",
   exists("attach_team_epa_standard_scores", mode = "function"))

src <- readLines("export_web_datasets.R", warn = FALSE)
ok("no team standard-score step is guarded by exists() (a silent skip)",
   !any(grepl('exists\\("attach_(standings|team_epa)_standard_scores"', src)))
ok("a missing players file is a log_warn, not a quiet message()",
   any(grepl('log_warn("[STANDARD SCORES] R/players_standard_scores.R not found', src, fixed = TRUE)) &&
     !any(grepl('message(">>> [STANDARD SCORES] R/players_standard_scores.R not found', src, fixed = TRUE)))
ok("a failed team standard-score step is logged with log_warn, not skipped quietly",
   sum(grepl("log_warn\\(.*TEAM STANDARD SCORES", src)) >= 2)

# The functions the exporter now calls produce the fields #436 published.
rows <- list(list(team = "KC", games_in_sample = 4L, off_epa_per_play = 0.1),
             list(team = "BUF", games_in_sample = 4L, off_epa_per_play = 0.2))
ep <- attach_team_epa_standard_scores(rows, 2026L)
want <- as.vector(outer(c("off_epa_per_play", "def_epa_per_play", "net_epa_per_play",
                          "off_success_rate", "def_success_rate"),
                        c("_percentile_league", "_z_league"), paste0))
ok("team_epa rows gain the 10 #436 fields", all(want %in% names(ep$rows[[1]])))
ok("team_epa sidecar block has the 5 stats", setequal(names(ep$block$standard_scores$stats),
                                                     c("off_epa_per_play", "def_epa_per_play", "net_epa_per_play",
                                                       "off_success_rate", "def_success_rate")))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0) quit(status = 1)
