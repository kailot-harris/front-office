# Rehearsal of tools/arena_effect_study.R on synthetic files with a planted building
# effect on rim share (NBA_analytics#626). Usage: Rscript tools/arena_effect_rehearsal.R <empty folder>
library(jsonlite); source("tests/arena_effect_synthetic.R")
dir <- commandArgs(TRUE)[1]; if (is.na(dir)) stop("give a folder"); dir.create(dir, recursive = TRUE, showWarnings = FALSE)
if (length(list.files(dir))) stop("folder is not empty: ", dir)
r <- fromJSON("docs/research/arena_effect_rules.json"); set.seed(r$seed); st <- list()
for (y in c(r$seasons_fresh, r$season_explored, r$season_in_progress)) { s <- ae_synth_season(y)
  saveRDS(s$espn, file.path(dir, sprintf(if (y >= 2026) "nba_pbp_%d.rds" else "pbp_%d.rds", y)))
  if (y <= r$season_explored) saveRDS(s$nba, file.path(dir, sprintf("drs_shots_%d.rds", y)))
  if (y >= 2026) st[[as.character(y)]] <- s$stints }
saveRDS(do.call(rbind, st), file.path(dir, "stint_lineups.rds"))
f <- r$data_files$file; r$data_files <- data.frame(file = f, bytes = file.size(file.path(dir, f)), md5 = unname(tools::md5sum(file.path(dir, f))))
write_json(r, file.path(dir, "arena_effect_rules.json"), auto_unbox = TRUE, pretty = TRUE, digits = 4)
Sys.setenv(ARENA_REHEARSAL = dir); source("tools/arena_effect_study.R")
v <- res$verdicts; stopifnot("planted effect not found" = startsWith(v$primary, "worse"), "adjustment did not help" = startsWith(v$adj_gain$share_rim, "better"),
  "false finding in an accuracy measure" = !any(startsWith(unlist(v$diff[grepl("^acc_", names(v$diff))]), "worse")))
cat("REHEARSAL PASSED\n")
