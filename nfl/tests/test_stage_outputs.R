# ==============================================================================
# tests/test_stage_outputs.R
# Offline regression test for NFL_analytics#554 (false "stale stage output" warnings)
#
#   1. Every WEB_DATA_FILES member is declared as the output of exactly one stage,
#      the one that writes it. A second, earlier declaration checks the file
#      before its writer has run.
#   2. A stage that writes only on change (player_wpa.json) may leave the file
#      alone, but only with a rebuild-record note from this run; a stage that
#      does nothing still warns (finding C-2).
#
# run_full_pipeline.R runs stages at top level, so run_stage() and
# .check_stage_output() are taken from its parse tree. Planted stages live in a
# temporary folder.
#
#   Rscript --vanilla tests/test_stage_outputs.R
# ==============================================================================

root_dir <- normalizePath(if (file.exists("config.R")) "." else "..", winslash = "/")
setwd(root_dir)
source("config.R")

failures <- 0L
ok <- function(label, cond) {
  cat(sprintf("[%s] %s\n", if (isTRUE(cond)) "PASS" else "FAIL", label))
  if (!isTRUE(cond)) failures <<- failures + 1L
}

pipeline <- parse("run_full_pipeline.R", keep.source = FALSE)
for (e in pipeline) {
  if (is.call(e) && identical(e[[1L]], as.name("<-")) &&
      as.character(e[[2L]]) %in% c(".noted_since", ".check_stage_output", "run_stage")) eval(e, globalenv())
}
calls <- lapply(Filter(function(e) is.call(e) && identical(e[[1L]], as.name("run_stage")), as.list(pipeline)),
                function(e) match.call(run_stage, e))

# --- 1. one declaration per published file ------------------------------------
declared <- do.call(rbind, lapply(calls, function(mc) {
  out <- if (is.null(mc$output)) NULL else eval(mc$output, globalenv())
  if (!length(out)) return(NULL)
  data.frame(stage = basename(eval(mc$script_name, globalenv())), path = out)
}))
for (f in WEB_DATA_FILES) {
  stages <- declared$stage[declared$path == f]
  ok(sprintf("%s declared by exactly one stage (%s)", basename(f), paste(stages, collapse = ", ")),
     length(stages) == 1L)
}
ok("player_leaders.json is declared by its builder",
   identical(declared$stage[declared$path == WEB_JSON_PLAYER_LEADERS], "build_player_leaders.R"))
ok("momentum_board.json is declared by its builder",
   identical(declared$stage[declared$path == WEB_JSON_MOMENTUM_BOARD], "build_momentum_board.R"))

wpa <- Filter(function(mc) identical(mc$script_name, "build_wpa_dataset.R"), calls)[[1L]]
ok("the WPA stage declares player_wpa.json as written only on change",
   identical(eval(wpa$unchanged_ok, globalenv()), WEB_JSON_PLAYER_WPA))
ok("no other stage declares unchanged_ok",
   sum(vapply(calls, function(mc) !is.null(mc$unchanged_ok), logical(1))) == 1L)

# --- 2. planted stages ----------------------------------------------------------
tmp <- tempfile("stage_outputs_")
dir.create(tmp)
Sys.setenv(NFL_REBUILD_RECORD = file.path(tmp, "rebuild_record.json"))
warned <- character(0)
informed <- character(0)
log_warn <- function(msg, ...) warned <<- c(warned, msg)
log_info <- function(msg, ...) informed <<- c(informed, msg)
log_error <- function(msg, ...) warned <<- c(warned, msg)

out <- file.path(tmp, "planted.json")
script <- file.path(tmp, "planted_stage.R")
writeLines(c(
  "planted_noop <- function() invisible(NULL)",
  "planted_unchanged <- function() rebuild_record_note(out, data_dir = tmp)"), script)
planted <- function(fn, ...) {
  warned <<- character(0)
  informed <<- character(0)
  writeLines("{}", out)
  Sys.setFileTime(out, Sys.time() - 3600)
  suppressMessages(run_stage(script, "Planted stage", call_fn = fn, output = out, ...))
}
stale <- function() any(grepl("Stale stage output", warned))

planted("planted_noop", unchanged_ok = out)
ok("a stage that does nothing warns when there is no record", stale())

rebuild_record_note(out, data_dir = tmp, now = Sys.time() - 3600)
planted("planted_noop", unchanged_ok = out)
ok("a stage that does nothing warns when the record is from an earlier run", stale())

planted("planted_unchanged", unchanged_ok = out)
ok("an unchanged file noted in this run does not warn", length(warned) == 0L)
ok("and is logged as unchanged", any(grepl("Stage output unchanged", informed)))

planted("planted_unchanged")
ok("a stage that did not declare unchanged_ok still warns", stale())

unlink(out)
warned <- character(0)
suppressMessages(run_stage(script, "Planted stage", call_fn = "planted_unchanged",
                           output = out, unchanged_ok = out))
ok("a missing file warns even with unchanged_ok", any(grepl("Declared stage output missing", warned)))

unlink(tmp, recursive = TRUE)
cat(sprintf("\n=== Stage output tests: %d failure(s) ===\n", failures))
quit(status = if (failures == 0L) 0L else 1L)
