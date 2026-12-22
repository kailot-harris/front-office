# ==============================================================================
# tests/test_change_board_wiring.R - Change board wiring checks (read-only)
# Reads the publish gate, the pipeline runner, the manifest writer and the real
# published boards; writes nothing. Kept apart from tests/test_change_board.R,
# whose fixture runs write temporary files.
# Usage: Rscript tests/test_change_board_wiring.R
# ==============================================================================
f <- sub("^--file=", "", commandArgs(FALSE)[grepl("^--file=", commandArgs(FALSE))])
if (length(f) == 1L) setwd(file.path(dirname(normalizePath(f)), ".."))
passes <- 0L; failures <- 0L
ok <- function(label, cond) if (isTRUE(cond)) { passes <<- passes + 1L; cat("  PASS ", label, "\n") } else { failures <<- failures + 1L; cat("  FAIL ", label, "\n") }
source("R/hot_players.R"); source("R/change_board.R")
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1"); e <- new.env(parent = globalenv())
sys.source("build_change_board.R", envir = e); Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN"); attach(e, warn.conflicts = FALSE)
src <- new.env(); local({ setwd_old <- getwd(); on.exit(setwd(setwd_old)); sys.source("tools/publish_web.R", envir = src) })

cat("\n[8] Wiring\n")
pwb <- setNames(src$.PW_BOARDS, vapply(src$.PW_BOARDS, `[[`, "", "file"))
ok("publish gate board parts match the builders' (HP_BOARD_PARTS, CB_BOARD_PARTS)",
   identical(pwb[["hot_players.json"]]$parts, HP_BOARD_PARTS) && identical(pwb[["change_board.json"]]$parts, CB_BOARD_PARTS))
shapes <- list(list(date_display = "date"), list(), list(date_display = "date", boards = list()), list(boards = list()),
               list(date_display = c("date", "week")), list(date_display = 1), jsonlite::fromJSON("web/public/data/change_board.json", simplifyVector = FALSE),
               jsonlite::fromJSON("web/public/data/hot_players.json", simplifyVector = FALSE))
ok("publish gate Change board check agrees with cb_is_board on every shape (and Hot Players has none)",
   identical(vapply(shapes, function(j) isTRUE(pwb[["change_board.json"]]$check(j)), logical(1)), vapply(shapes, function(j) isTRUE(cb_is_board(j)), logical(1))) &&
     identical(vapply(shapes, function(j) isTRUE(cb_is_board(j)), logical(1)), c(TRUE, FALSE, FALSE, FALSE, FALSE, FALSE, TRUE, FALSE)) && is.null(pwb[["hot_players.json"]]$check))
run <- readLines("run_full_pipeline.R", warn = FALSE); man <- paste(readLines("tools/write_data_manifest.R", warn = FALSE), collapse = "\n")
ok("pipeline stage declared once, in its own tryCatch (not run_stage)", sum(grepl('source("build_change_board.R"', run, fixed = TRUE)) == 1 && !any(grepl('run_stage("build_change_board.R"', run, fixed = TRUE)))
ok("a failed stage logs the marker the publish gate reads", any(grepl(">>> [CHANGE-BOARD-FAILED] keeping the last good change_board.json", run, fixed = TRUE)))
ok("the stage runs after Hot Players", which(grepl('source("build_change_board.R"', run, fixed = TRUE)) > which(grepl('source("build_hot_players.R"', run, fixed = TRUE)))
ok("manifest has the description and the builder entry", lengths(regmatches(man, gregexpr('"change_board.json"', man))) == 2 && grepl('"change_board.json" *= list\\(builder = "build_change_board.R", *max_lag_days = 2L', man))
pw <- new.env(); sys.source("tools/write_data_manifest.R", envir = pw)
ok("manifest entry is not game-dated (no coverage extractor), lag 2 days", is.null(pw$DM_COVERAGE[["change_board.json"]]) && pw$DM_SPEC[["change_board.json"]]$max_lag_days == 2L)

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1)
