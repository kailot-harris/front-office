# ==============================================================================
# tests/test_sync_rosters_position.R - every roster position is G, F, C or NA
# (NBA_analytics#674)
#
# Runs the real sync_active_rosters() with the two web calls replaced by
# fixtures, then reads the cache file it writes and takes it through
# season_simulator.R's attach_roster_ids(), the step that puts the position into
# projections_season_players.json (which the clutch, defense, player DNA and
# playoff builders read). Player names are made up.
#
# Usage: Rscript tests/test_sync_rosters_position.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})

failures <- 0L
checks   <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

# --- load the stage without running it, and point its output at a temp folder
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
env <- new.env(parent = globalenv())
suppressMessages(suppressWarnings(source(file.path(REPO_ROOT, "sync_rosters.R"), local = env)))
env$CACHE_DIR <- tempfile("sync_rosters_")
dir.create(env$CACHE_DIR)

# --- fixtures in the shape resp_body_json(simplifyVector = TRUE) returns
raw_a <- c("G", "F", "C", "PF", "SF", "PG", "SG", "G-F", "F-C", "c")
want_a <- c("G", "F", "C", "F", "F", "G", "G", "G", "F", "C")
raw_b <- c("F", "X", "", NA)
athletes <- function(first_id, positions) {
  n <- length(positions)
  a <- data.frame(id = as.character(first_id + seq_len(n)),
                  displayName = paste("Test Player", LETTERS[first_id / 100], letters[seq_len(n)]),
                  jersey = as.character(seq_len(n)), stringsAsFactors = FALSE)
  a$position <- data.frame(abbreviation = positions, stringsAsFactors = FALSE)
  a
}
no_position <- athletes(300, c("G", "F"))
no_position$position <- NULL
teams <- data.frame(id = c("1", "2", "3"), name = c("Hawks", "Celtics", "Nets"), stringsAsFactors = FALSE)
responses <- list(
  teams = list(sports = list(leagues = list(list(teams = list(list(team = teams)))))),
  "1" = list(athletes = athletes(100, raw_a)),
  "2" = list(athletes = athletes(200, raw_b)),
  "3" = list(athletes = no_position))
env$request        <- function(url) url
env$req_timeout    <- function(req, ...) req
env$req_perform    <- function(req, ...) req
env$resp_body_json <- function(resp, ...) {
  id <- sub("^.*/teams/([0-9]+)/roster$", "\\1", resp)
  if (identical(id, resp)) responses$teams else responses[[id]]
}

msgs <- character(0)
invisible(capture.output(withCallingHandlers(
  env$sync_active_rosters(),
  message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") })))
roster <- readRDS(file.path(env$CACHE_DIR, "active_rosters_cache.rds"))
pos_of <- function(ids) roster$position[match(ids, roster$player_id)]

cat("\n== the roster cache ==\n")
ok("all 16 players are kept", nrow(roster) == 16L)
ok("no position outside G, F, C or missing", all(roster$position %in% c("G", "F", "C", NA)))
ok("PF is stored as F (the #674 listing)", identical(pos_of(104L), "F"))
ok("every known listing maps to its group", identical(pos_of(100L + seq_along(raw_a)), want_a))
ok("an unknown or empty listing is missing, not guessed", identical(pos_of(201:204), c("F", NA, NA, NA)))
ok("a team with no position field is kept, positions missing", identical(pos_of(301:302), c(NA_character_, NA_character_)))

cat("\n== nothing passes silently ==\n")
warned <- grep("^>>> \\[WARN\\] sync_rosters\\.R: ", msgs, value = TRUE)
ok("one [WARN] line per player without a group", length(warned) == 5L)
ok("the line names the player, the id and the raw value",
   any(grepl("Test Player B b (Celtics, id 202) has position 'X'", warned, fixed = TRUE)))
mapped <- grep("^>>> \\[ROSTER\\] ", msgs, value = TRUE)
ok("one [ROSTER] line per changed listing", length(mapped) == 7L)
ok("a plain G, F or C logs nothing", !any(grepl("id 10[123])", msgs)))

cat("\n== the position the projections publish ==\n")
sim <- parse(file.path(REPO_ROOT, "season_simulator.R"))
is_fn <- vapply(sim, function(e) is.call(e) && identical(e[[1]], as.name("<-")) &&
                  identical(e[[2]], as.name("attach_roster_ids")), logical(1))
ok("attach_roster_ids() found in season_simulator.R", sum(is_fn) == 1L)
eval(sim[[which(is_fn)[1]]])
players <- attach_roster_ids(data.frame(player_name = roster$player_name, stringsAsFactors = FALSE), roster)
ok("every projected position is G, F, C or null", all(players$position %in% c("G", "F", "C", NA)))
ok("the PF player is projected as F", identical(players$position[players$player_id == "104"], "F"))

unlink(env$CACHE_DIR, recursive = TRUE)
cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
