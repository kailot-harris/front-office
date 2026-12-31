# ==============================================================================
# tests/test_refresh_postseason.R  (NFL_analytics#516)
#
# A results refresh records playoff finals in postseason.json, the file the live wall,
# Live today, Matchups and /postseason read, and leaves every regular-season figure alone.
#
# Offline: planted files in a temp dir, injected csv reader.
# Run: Rscript tests/test_refresh_postseason.R
# ==============================================================================

suppressWarnings(suppressPackageStartupMessages(library(jsonlite)))
source("config.R")
source("export_postseason.R")
source("tools/refresh_live_results.R")

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  cat(sprintf("[%s] %s%s\n", if (isTRUE(cond)) "PASS" else "FAIL", label,
              if (!is.null(detail)) paste0("  -- ", detail) else ""))
  if (!isTRUE(cond)) failures <<- failures + 1L
}

cat("=== NFL refresh: playoff finals (#516) ===\n\n")

tmp <- file.path(tempdir(), "test_nfl_516_postseason")
unlink(tmp, recursive = TRUE)
dir.create(file.path(tmp, "games"), recursive = TRUE)
f <- function(x) file.path(tmp, x)
bytes <- function(p) readChar(p, file.info(p)$size, useBytes = TRUE)

# A regular-season payload with nothing left to change, and its diagnostics.
reg <- list(game_id = "2026_18_KC_DEN", season = 2026L, week = 18L, gameday = "2027-01-03", home_team = "DEN",
            away_team = "KC", home_win_prob = 0.6, projected_margin = 3, is_completed = TRUE, has_box_score = FALSE,
            has_game_detail = FALSE, home_score = 24L, away_score = 20L, actual_winner = "DEN")
writeLines(toJSON(list(season = 2026L, active_week = 18L, total_games = 1L, matchups = list(reg)),
                  auto_unbox = TRUE, pretty = TRUE, na = "null"), f("matchups_current_week.json"))
writeLines("{\"n_games_graded\": [1]}", f("model_diagnostics.json"))

# postseason.json exactly as the exporter writes it, from a planted schedule.
row <- function(id, type, date, away, home, as_ = NA, hs = NA)
  data.frame(game_id = id, season = 2026L, game_type = type, gameday = date, gametime = "16:30", away_team = away,
             home_team = home, away_score = as_, home_score = hs, location = "Home", stringsAsFactors = FALSE)
sched <- rbind(
  row("2026_18_KC_DEN", "REG", "2027-01-03", "KC", "DEN", 20L, 24L),
  row("2026_19_KC_DEN", "WC", "2027-01-09", "KC", "DEN"),
  row("2026_19_GB_DET", "WC", "2027-01-10", "GB", "DET"),
  row("2026_19_LAC_BAL", "WC", "2027-01-10", "LAC", "BAL", 17L, 20L),
  row("2026_19_SF_SEA", "WC", "2027-01-11", "SF", "SEA"),
  row("2026_22_KC_DET", "SB", "2027-02-14", "KC", "DET"))
gen <- function(id, p) list(kind = "genuine", game_id = id, home_win_probability = p, forecast_generated_at = "2027-01-08T12:00:00Z")
ledger <- list(rows = list(gen("2026_19_KC_DEN", 0.612345), gen("2026_22_KC_DET", 0.4)))
projected <- data.frame(game_id = "2026_19_GB_DET", season = 2026L, home_win_prob = 0.55)
post0 <- build_postseason(sched, ledger = ledger, projected = projected, season = 2026L, now = as.POSIXct("2027-01-09 12:00:00", tz = "UTC"))
reset <- function() writeLines(ps_to_json(post0), f("postseason.json"), useBytes = TRUE)

run <- function(...) {
  res <- data.frame(game_id = character(0), season = integer(0), home_score = integer(0), away_score = integer(0))
  for (g in list(...)) res <- rbind(res, data.frame(game_id = g[[1]], season = 2026L, home_score = g[[2]], away_score = g[[3]]))
  refresh_live_results(2026L, matchups_path = f("matchups_current_week.json"), diagnostics_path = f("model_diagnostics.json"),
                       csv_reader = function(u) res, now = as.POSIXct("2027-01-10 12:00:00", tz = "UTC"))
}
read_post <- function() fromJSON(f("postseason.json"), simplifyVector = FALSE)
game <- function(id) for (r in read_post()$rounds) for (g in r$games) if (g$game_id == id) return(g)

# --- nothing new: the file keeps its exact bytes ------------------------------
reset()
before <- bytes(f("postseason.json"))
r <- run(list("2026_19_LAC_BAL", 20L, 17L))
ok("RP-01 with no new playoff final the file is byte-identical", identical(before, bytes(f("postseason.json"))))
ok("RP-02 and is not reported as changed", !any(grepl("postseason", r$files)))

# --- finals -------------------------------------------------------------------
matchups_before <- bytes(f("matchups_current_week.json")); diag_before <- bytes(f("model_diagnostics.json"))
r <- run(list("2026_19_KC_DEN", 27L, 13L), list("2026_19_GB_DET", 21L, 24L))
g <- game("2026_19_KC_DEN")
ok("RP-03 a finished playoff game is final with its score and winner",
   identical(g$state, "final") && identical(g$home_score, 27L) && identical(g$away_score, 13L) && identical(g$winner, "DEN"))
ok("RP-04 its pre-game forecast is graded and otherwise unchanged",
   isTRUE(g$forecast_correct) && identical(g$forecast$home_win_probability, 0.612345) && identical(g$forecast$kind, "pregame"))
g <- game("2026_19_GB_DET")
ok("RP-05 a game with only a current forecast is final but not graded",
   identical(g$state, "final") && identical(g$winner, "GB") && is.null(g$forecast_correct))
g <- game("2026_19_SF_SEA")
ok("RP-06 an unfinished game is untouched", identical(g$state, "scheduled") && is.null(g$home_score) && is.null(g$winner))
s <- read_post()$summary
ok("RP-07 the playoff summary counts the finals", s$games_scheduled == 5L && s$games_final == 3L && s$graded == 1L && s$correct == 1L)
ok("RP-08 the file is listed as changed", any(grepl("postseason\\.json$", r$files)))
ok("RP-09 regular-season records and diagnostics keep their exact bytes",
   identical(matchups_before, bytes(f("matchups_current_week.json"))) && identical(diag_before, bytes(f("model_diagnostics.json"))) && r$n_changed == 0L)
ok("RP-10 the status stays in progress until the Super Bowl is final", identical(read_post()$status, "in_progress"))

# --- the refresh writes what the next export would write ----------------------
fin <- sched
fin[fin$game_id == "2026_19_KC_DEN", c("home_score", "away_score")] <- c(27L, 13L)
fin[fin$game_id == "2026_22_KC_DET", c("home_score", "away_score")] <- c(31L, 28L)
reset()
invisible(run(list("2026_19_KC_DEN", 27L, 13L), list("2026_22_KC_DET", 31L, 28L)))
writeLines(ps_to_json(build_postseason(fin, ledger = ledger, projected = projected, season = 2026L,
                                       now = as.POSIXct("2027-01-09 12:00:00", tz = "UTC"))), f("expected.json"), useBytes = TRUE)
ok("RP-11 the result is byte-identical to a full export of the same scores (status complete, a wrong pick counted)",
   identical(bytes(f("postseason.json")), bytes(f("expected.json"))) && identical(read_post()$status, "complete") &&
     identical(game("2026_22_KC_DET")$forecast_correct, FALSE))

# --- never blocks the score refresh -------------------------------------------
unlink(f("postseason.json"))
ok("RP-12 no postseason.json: the refresh still runs and writes none",
   !inherits(try(run(list("2026_19_KC_DEN", 27L, 13L)), silent = TRUE), "try-error") && !file.exists(f("postseason.json")))
writeLines("{ not json", f("postseason.json"))
ok("RP-13 an unreadable postseason.json is left alone and does not stop the refresh",
   !inherits(try(suppressWarnings(run(list("2026_19_KC_DEN", 27L, 13L))), silent = TRUE), "try-error") && identical(readLines(f("postseason.json")), "{ not json"))

# --- the published file and the workflow that commits it ------------------------
p <- WEB_JSON_POSTSEASON
ok("RP-14 the published file survives a read and write unchanged",
   identical(as.character(.rlr_post_json_text(fromJSON(p, simplifyVector = FALSE))), paste(readLines(p, warn = FALSE), collapse = "\n")))
wf <- readLines(".github/workflows/refresh-results.yml", warn = FALSE)
ok("RP-15 refresh-results.yml checks and commits postseason.json",
   any(grepl("git status --porcelain.*web/public/data/postseason\\.json", wf)) && any(grepl("git add .*web/public/data/postseason\\.json", wf)))

unlink(tmp, recursive = TRUE)
cat(sprintf("\n%s\n", if (failures == 0L) "ALL PASSED" else sprintf("%d FAILED", failures)))
if (failures > 0L) quit(status = 1L)
