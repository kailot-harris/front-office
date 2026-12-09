# tests/test_teams_index.R  (front-office#314, MT-3 of My Teams #308)
# Offline tests for tools/build_teams_index.R: the shape the shared My Teams loader reads,
# derivation from the crosswalk, the stop-without-writing guards, the published file and
# its data_manifest.json entry, and that every landing_digest.json team is in the index.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("tools/build_teams_index.R")

# --- derivation from a crosswalk built from config.R ----------------------------------
cw <- list(teams = data.frame(
  nflverse_abbr = NFL_ESPN_TEAM_CROSSWALK$nflverse_abbr,
  espn_abbr = NFL_ESPN_TEAM_CROSSWALK$espn_abbr,
  espn_team_id = NFL_ESPN_TEAM_CROSSWALK$espn_team_id,
  team_name = unname(NFL_TEAMS[NFL_ESPN_TEAM_CROSSWALK$nflverse_abbr]),
  stringsAsFactors = FALSE))
now <- as.POSIXct("2026-12-09 15:00:00", tz = "UTC")
ix <- build_teams_index(cw[c("teams")], now)
codes <- vapply(ix$teams, `[[`, "", "team")
ok("TI-1 one row per NFL_TEAMS club", length(ix$teams) == NFL_TEAM_COUNT && setequal(codes, names(NFL_TEAMS)))
ok("TI-2 rows sorted by team", identical(codes, sort(codes)))
ok("TI-3 each row has exactly team, name, short_name, espn_abbr",
   all(vapply(ix$teams, function(r) identical(names(r), c("team", "name", "short_name", "espn_abbr")), logical(1))))
kc <- ix$teams[[which(codes == "KC")]]
ok("TI-4 KC row", identical(kc, list(team = "KC", name = "Kansas City Chiefs", short_name = "Chiefs", espn_abbr = "KC")))
la <- ix$teams[[which(codes == "LA")]]
ok("TI-5 team is the nflverse abbreviation, espn_abbr the ESPN one (LA / LAR)",
   identical(la$team, "LA") && identical(la$espn_abbr, "LAR") && identical(la$short_name, "Rams"))
ok("TI-6 short_name of a numeric nickname (49ers)", identical(ti_short_name("San Francisco 49ers"), "49ers"))
ok("TI-7 generated_at is the run time in UTC", identical(ix$generated_at, "2026-12-09T15:00:00Z"))

# --- guards: stop without writing ------------------------------------------------------
short <- cw; short$teams <- short$teams[-1, ]
ok("TI-8 stops when a club is missing", inherits(tryCatch(build_teams_index(short, now), error = identity), "error"))
dup <- cw; dup$teams <- rbind(dup$teams, dup$teams[1, ])
ok("TI-9 stops on a duplicated club", inherits(tryCatch(build_teams_index(dup, now), error = identity), "error"))
blank <- cw; blank$teams$team_name[3] <- ""
ok("TI-10 stops on an empty name", inherits(tryCatch(build_teams_index(blank, now), error = identity), "error"))
ok("TI-11 stops on a crosswalk with no teams table",
   inherits(tryCatch(build_teams_index(list(teams = NULL), now), error = identity), "error"))
tmp <- tempfile("ti_"); dir.create(tmp)
ok("TI-12 run_build_teams_index stops (writes nothing) without a crosswalk",
   inherits(tryCatch(run_build_teams_index(tmp, now), error = identity), "error") &&
     !file.exists(file.path(tmp, TEAMS_INDEX_FILENAME)))
writeLines(jsonlite::toJSON(cw, auto_unbox = TRUE), file.path(tmp, TEAMS_INDEX_CROSSWALK))
out <- run_build_teams_index(tmp, now)
rt <- jsonlite::fromJSON(out, simplifyVector = FALSE)
ok("TI-13 written file round-trips: top-level generated_at and teams only",
   identical(names(rt), c("generated_at", "teams")) && length(rt$teams) == NFL_TEAM_COUNT)
unlink(tmp, recursive = TRUE)

# --- the published file ----------------------------------------------------------------
pub <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "teams_index.json"), simplifyVector = TRUE)
pub_cw <- jsonlite::fromJSON(WEB_JSON_TEAM_CROSSWALK, simplifyVector = TRUE)
rebuilt <- build_teams_index(pub_cw, now)
ok("TI-14 published teams_index.json equals a rebuild from the published crosswalk (generated_at aside)",
   identical(jsonlite::toJSON(rebuilt$teams, auto_unbox = TRUE),
             jsonlite::toJSON(jsonlite::fromJSON(file.path(WEB_DATA_DIR, "teams_index.json"),
                                                 simplifyVector = FALSE)$teams, auto_unbox = TRUE)))
dg <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "landing_digest.json"), simplifyVector = FALSE)
digest_teams <- unique(c(unlist(lapply(c(dg$today, dg$yesterday), function(g) c(g$home, g$away))),
                         unlist(lapply(dg$movers$windows, function(w) vapply(w$items, `[[`, "", "team")))))
ok("TI-15 every landing_digest.json team abbreviation is in teams_index.json",
   length(digest_teams) > 0 && all(digest_teams %in% pub$teams$team))

# --- manifest --------------------------------------------------------------------------
Sys.setenv(NFL_SKIP_MANIFEST_AUTORUN = "1")
source("tools/write_data_manifest.R")
man <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "data_manifest.json"), simplifyVector = FALSE)
e <- man$datasets[["teams_index.json"]]
ok("TI-16 data_manifest.json lists teams_index.json with its builder and description",
   !is.null(e) && identical(e$builder, "tools/build_teams_index.R") &&
     identical(e$description, DM_DESCRIPTIONS[["teams_index.json"]]) &&
     identical(e$stamp_source, "payload:generated_at") && identical(e$lifecycle, "live"))
ok("TI-17 run_full_pipeline.R runs the producer after export_live_params.R", local({
  src <- readLines("run_full_pipeline.R", warn = FALSE)
  a <- grep('run_stage("export_live_params.R"', src, fixed = TRUE)
  b <- grep('file.path("tools", "build_teams_index.R")', src, fixed = TRUE)
  length(a) == 1 && length(b) == 1 && b > a && any(grepl('call_fn = "run_build_teams_index"', src, fixed = TRUE))
}))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0) quit(status = 1)
