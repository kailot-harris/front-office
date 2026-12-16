# ==============================================================================
# tests/test_player_names.R - player_names.json, one full name per player (NFL_analytics#433).
# Offline, base R plus jsonlite; writes only to tempdir(). The nflverse caches are untracked and
# CI has none, so every case runs against synthetic rows; only the committed JSON is read.
#   1. the short-form pattern: "T.Lawrence" is one, "A.J. Brown" and "C.J. Stroud" are not
#   2. canonical names: first usable source wins; a short form in a source is never used
#   3. the table: ids, ESPN crosswalk, ambiguity dropped, unresolved counted, floors stop()
#   4. applying names by id: a table name replaces the source name; an unknown id keeps it
#   5. the committed JSON, the pipeline stage order and the manifest registration
# Run: Rscript tests/test_player_names.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("logging_utils.R")
source("export_player_names.R")

# ---- 1. the pattern -------------------------------------------------------------------------
ok("PN-01 play-by-play short forms match",
   all(pn_is_short_form(c("T.Lawrence", "A.Rodgers", "J.J.McCarthy", "A.O'Connell", "M.Penix Jr.", "G.Desrosiers"))))
ok("PN-02 full names, including ones that begin with initials, do not match",
   !any(pn_is_short_form(c("Trevor Lawrence", "A.J. Brown", "C.J. Stroud", "J. Michael Sturdivant", "J.J. Jansen", "Kenneth Walker III", NA, ""))))

# ---- 2. canonical names ----------------------------------------------------------------------
src <- list(
  a = data.frame(gsis_id = c("g1", "g2", "g3", "g4"), name = c("Trevor Lawrence", "A.Rodgers", NA, ""), stringsAsFactors = FALSE),
  b = data.frame(gsis_id = c("g2", "g3", "g5"), name = c("Aaron Rodgers", "Cam Ward", "P.Short"), stringsAsFactors = FALSE))
nm <- pn_canonical_names(c("g1", "g2", "g3", "g4", "g5"), src)
ok("PN-03 the first source with a usable full name wins", identical(nm$name[1:3], c("Trevor Lawrence", "Aaron Rodgers", "Cam Ward")))
ok("PN-04 a name only a short form or blank is left NA, never invented", all(is.na(nm$name[4:5])))
ok("PN-05 the name's source is recorded", identical(nm$name_source[1:3], c("a", "b", "b")))

# ---- 3. the table ----------------------------------------------------------------------------
NOW <- as.POSIXct("2026-12-16 12:00:00", tz = "UTC")
S <- CURRENT_SEASON
mk <- function(n, ..., prefix = "00-00") {
  ids <- sprintf("%s%05d", prefix, seq_len(n))
  d <- data.frame(gsis_id = ids, display_name = sprintf("First%d Last%d", seq_len(n), seq_len(n)),
                  short_name = sprintf("F.Last%d", seq_len(n)), espn_id = as.character(1000 + seq_len(n)),
                  pfr_id = sprintf("Pfr%dxx00", seq_len(n)), latest_team = "KC", last_season = S,
                  status = "ACT", stringsAsFactors = FALSE)
  over <- list(...)
  for (k in names(over)) d[[k]] <- over[[k]]
  d
}
p <- mk(40)
stats <- data.frame(player_id = p$gsis_id, player_name = p$short_name, player_display_name = p$display_name, season = S,
                    stringsAsFactors = FALSE)
cw <- NULL
tb <- pn_build_table(p, season = S, stats = stats, crosswalk = cw, now = NOW, commit = "abc")
ok("PN-06 one row per player, sorted by id, full name and ids present",
   tb$player_count == 40L && identical(vapply(tb$players, function(r) r$id, ""), sort(p$gsis_id)) &&
     tb$players[[1]]$name == "First1 Last1" && tb$players[[1]]$espn == "1001" && tb$players[[1]]$pfr == "Pfr1xx00")
ok("PN-07 the short forms seen are kept for that player", identical(as.character(tb$players[[1]]$short), "F.Last1"))
ok("PN-08 envelope carries schema, season, counts and match rate",
   tb$schema_version == PLAYER_NAMES_SCHEMA_VERSION && tb$season == S && tb$unresolved == 0L && tb$espn_match_rate == 1 &&
     identical(tb$generated_at, "2026-12-16T12:00:00Z"))
# a player not on the roster and with no stats this season is left out
old <- mk(3, last_season = S - 1L, prefix = "00-01"); p2 <- rbind(p, old)
tb2 <- pn_build_table(p2, season = S, stats = stats, now = NOW)
ok("PN-09 players last seen in an earlier season are not in the table", tb2$player_count == 40L)
# a player with a stat line but only a short display name is unresolved, counted, and left out
bad <- p; bad$display_name[1] <- "F.Last1"
st_bad <- stats; st_bad$player_display_name[1] <- "F.Last1"
tb3 <- tryCatch(pn_build_table(bad, season = S, stats = st_bad, now = NOW, min_stats_rate = 0.5), error = function(e) e)
ok("PN-10 an unresolved player is counted and never given an invented name",
   !inherits(tb3, "error") && tb3$unresolved == 1L && tb3$player_count == 39L)
tb3b <- tryCatch(pn_build_table(bad, season = S, stats = st_bad, now = NOW, min_stats_rate = 0.99), error = function(e) e)
ok("PN-11 the stats floor stop()s rather than publish a table the builders cannot join", inherits(tb3b, "error"))
# one ESPN id on two players is dropped for both
dup <- p; dup$espn_id[2] <- dup$espn_id[1]
tb4 <- pn_build_table(dup, season = S, stats = stats, now = NOW)
ok("PN-12 an ESPN id two players share is blank for both", is.null(tb4$players[[1]]$espn) && is.null(tb4$players[[2]]$espn))
# the ESPN floor
noespn <- p; noespn$espn_id <- NA_character_
tb5 <- tryCatch(pn_build_table(noespn, season = S, stats = stats, now = NOW), error = function(e) e)
ok("PN-13 the ESPN match-rate floor stop()s", inherits(tb5, "error"))
# ESPN fallback from the crosswalk
half <- p; half$espn_id[1:5] <- NA
cwf <- data.frame(gsis_id = p$gsis_id[1:5], espn_id = as.character(2000 + 1:5), pfr_id = NA_character_, stringsAsFactors = FALSE)
tb6 <- pn_build_table(half, season = S, stats = stats, crosswalk = cwf, now = NOW)
ok("PN-14 the ff crosswalk fills an ESPN id load_players() lacks", tb6$players[[1]]$espn == "2001")
# roster name used when load_players() has a short display name
r_only <- p; r_only$display_name[2] <- "F.Last2"
ro <- data.frame(gsis_id = p$gsis_id[2], full_name = "Second Person", stringsAsFactors = FALSE)
tb7 <- pn_build_table(r_only, season = S, stats = NULL, rosters = ro, now = NOW)
ok("PN-15 the roster full name backs up a short display name", tb7$players[[2]]$name == "Second Person")

# ---- 4. applying names by id -------------------------------------------------------------------
tab <- data.frame(id = c("g1", "g2"), name = c("Trevor Lawrence", "Aaron Rodgers"), stringsAsFactors = FALSE)
res <- pn_apply_names(c("g2", "g1", "gX", "gY"), c("A.Rodgers", "T.Lawrence", "Real Name", "Q.Short"), tab, label = "t")
ok("PN-16 names come from the table by id, never by the name they replace",
   identical(res$names, c("Aaron Rodgers", "Trevor Lawrence", "Real Name", "Q.Short")))
ok("PN-17 unknown ids keep the source name and the short ones are counted",
   res$from_table == 2L && res$kept_source == 2L && res$kept_short == 1L)
ok("PN-18 no table keeps every source name", identical(pn_apply_names("g1", "T.Lawrence", NULL)$names, "T.Lawrence"))

# ---- 5. the committed file, the stage and the manifest -----------------------------------------
f <- WEB_JSON_PLAYER_NAMES
if (file.exists(f)) {
  j <- fromJSON(f, simplifyVector = FALSE)
  nms <- vapply(j$players, function(r) r$name, "")
  ids <- vapply(j$players, function(r) r$id, "")
  ok("PN-19 committed table: no duplicate ids and no short-form name", !anyDuplicated(ids) && !any(pn_is_short_form(nms)))
  ok("PN-20 committed table: row count matches the envelope and ESPN rate is above the floor",
     j$player_count == length(j$players) && j$espn_match_rate >= PLAYER_NAMES_MIN_ESPN_RATE)
} else ok("PN-19 committed table exists", FALSE, f)
pipe <- readLines("run_full_pipeline.R", warn = FALSE)
i_names <- grep('run_stage\\("export_player_names.R"', pipe)
i_dna <- grep('run_stage\\("build_player_dna_dataset.R"', pipe)
i_mom <- grep('run_stage\\("build_momentum_board.R"', pipe)
i_rush <- grep('run_stage\\("build_rusher_lanes.R"', pipe)
ok("PN-21 the names stage runs before Play Style, Momentum and rushing, as strict output",
   length(i_names) == 1L && length(i_dna) == 1L && length(i_mom) == 1L && length(i_rush) == 1L &&
     i_names < i_dna && i_names < i_mom && i_names < i_rush &&
     any(grepl("WEB_JSON_PLAYER_NAMES, strict_output = TRUE", pipe[i_names + 0:2], fixed = TRUE)))
man <- readLines("tools/write_data_manifest.R", warn = FALSE)
ok("PN-22 the manifest describes and maps player_names.json", sum(grepl('"player_names.json"', man, fixed = TRUE)) == 2L)
for (b in c("build_player_dna_dataset.R", "build_momentum_board.R", "build_rusher_lanes.R")) {
  ok(sprintf("PN-23 %s reads the names table by id", b), any(grepl("pn_apply_names(", readLines(b, warn = FALSE), fixed = TRUE)))
}

cat(sprintf("\n%s (%d failure%s)\n", if (failures == 0L) "ALL PASS" else "FAILED", failures, if (failures == 1L) "" else "s"))
if (failures > 0L) quit(status = 1L)
