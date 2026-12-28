# ==============================================================================
# tests/test_flow_athlete_check.R - the flow archive athlete id guard (WNBA_analytics#421)
#
# Offline: base R + jsonlite, temp folders only, no cache/ reads, no network.
# Every name and sentence here is invented.
#   1. flow_name_in_text(): suffixes, hyphens, possessives, accents, absence.
#   2. flow_check_game(): fails on an id not in the game's box score, on a game
#      with no box rows, on an id with two names; only reports a name absent from
#      its description, marking known renames and listed provider exceptions.
#   3. run_live_wp_curves(): a game that fails the guard is not written and the
#      run stops with an error; a clean game is written.
#
# Usage: Rscript tests/test_flow_athlete_check.R
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE) else base
})
setwd(REPO_ROOT)
Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = "1")
source("build_live_wp_curves.R")   # sources R/flow_athlete_check.R

failures <- 0L
checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  [PASS] %s\n", label)) else {
    failures <<- failures + 1L
    cat(sprintf("  [FAIL] %s\n", label))
  }
}

# ---- 1. Name in description ---------------------------------------------------

ok("surname found", flow_name_in_text("Ann Quill", "Ann Quill makes layup"))
ok("surname found without first name", flow_name_in_text("Ann Quill", "Quill defensive rebound"))
ok("suffix dropped", flow_name_in_text("Bea Rook Jr.", "Bea Rook misses jumper"))
ok("hyphen part found", flow_name_in_text("Cara Lark-Moss", "Cara Moss enters the game"))
ok("whole hyphenated surname found", flow_name_in_text("Cara Lark-Moss", "Cara Lark-Moss personal foul"))
ok("possessive with a space found", flow_name_in_text("Dee Vane", "Ann Quill blocks Dee Vane 's layup"))
ok("accents ignored", flow_name_in_text("Eva Pr\u00e9vost", "Eva Prevost makes free throw 1 of 2"))
ok("multi-word surname found", flow_name_in_text("Fay Van Holt", "Fay Van Holt steals"))
ok("same first name, other surname: absent", !flow_name_in_text("Gia Penn", "Gia Ward misses jumper"))
ok("empty name counts as named", flow_name_in_text("", "Gia Ward misses jumper"))

# ---- 2. One archive -------------------------------------------------------------

play <- function(order, ids, names, text)
  list(order = order, text = text, athleteIds = I(ids), wnba = list(athleteNames = I(names)))
arch <- list(gameId = "900000421", date = "2026-06-10", plays = list(
  play(0L, c("11", "22"), c("Ann Quill", "Gia Penn"), "Ann Quill makes layup (Gia Ward assists)"),
  play(1L, "22", "Gia Penn", "Gia Ward defensive rebound"),
  play(2L, "33", "Hal Stone", "Hal Stone personal foul")))
box <- c("11", "22", "33")
renames <- data.frame(athlete_id = "22", last_date_with_earlier_name = "2026-07-01", stringsAsFactors = FALSE)
no_ex <- data.frame(game_id = character(0), play_order = character(0), athlete_id = character(0), reason = character(0))
no_rn <- renames[0, ]

r <- flow_check_game(arch, box, renames = no_rn, exceptions = no_ex)
ok("clean ids pass", r$ok)
ok("absent names reported, not failed (2 plays, unexplained)",
   nrow(r$absent) == 2L && all(r$absent$status == "unexplained") && identical(r$absent$play_order, c(0L, 1L)))

r <- flow_check_game(arch, box, renames = renames, exceptions = no_ex)
ok("known rename before its date is marked known_rename", r$ok && all(r$absent$status == "known_rename"))
arch_late <- arch; arch_late$date <- "2026-07-02"
r <- flow_check_game(arch_late, box, renames = renames, exceptions = no_ex)
ok("known rename after its date stays unexplained", all(r$absent$status == "unexplained"))
arch_cut <- arch; arch_cut$date <- "2026-07-01"
r <- flow_check_game(arch_cut, box, renames = renames, exceptions = no_ex)
ok("known rename on its cut date itself is known_rename (<=)", all(r$absent$status == "known_rename"))
ex_other <- data.frame(game_id = "900000421", play_order = "1", athlete_id = "11", reason = "invented", stringsAsFactors = FALSE)
r <- flow_check_game(arch, box, renames = no_rn, exceptions = ex_other)
ok("exception for another athlete on the same play does not match", all(r$absent$status == "unexplained"))
ex <- data.frame(game_id = "900000421", play_order = "1", athlete_id = "22", reason = "invented", stringsAsFactors = FALSE)
r <- flow_check_game(arch, box, renames = no_rn, exceptions = ex)
ok("listed provider exception is marked", identical(r$absent$status, c("unexplained", "known_provider_exception")))

r <- flow_check_game(arch, c("11", "22"), renames = no_rn, exceptions = no_ex)
ok("id not in the box score fails the game", !r$ok && any(r$failures$check == "id_not_in_box" & r$failures$athlete_id == "33"))
r <- flow_check_game(arch, NULL, renames = no_rn, exceptions = no_ex)
ok("a game with no box rows fails closed", !r$ok && any(r$failures$check == "no_box_score"))
r <- flow_check_game(arch, box, names_on_disk = list("33" = c("Hal Stoner" = "2026-05-01")), renames = no_rn, exceptions = no_ex)
ok("id with another name on disk fails", !r$ok && any(r$failures$check == "id_has_two_names" & r$failures$athlete_id == "33"))
arch2 <- arch; arch2$plays[[3]]$wnba$athleteNames <- I("Hal Stoner"); arch2$plays[[4]] <- play(3L, "33", "Hal Stone", "Hal Stone steals")
r <- flow_check_game(arch2, box, renames = no_rn, exceptions = no_ex)
ok("id with two names in one game fails", !r$ok && any(r$failures$check == "id_has_two_names"))

r <- flow_check_game(arch, box, names_on_disk = list("33" = c("Hal Stoner" = "2026-05-01")), renames = data.frame(
  athlete_id = "33", last_date_with_earlier_name = "2026-05-01", stringsAsFactors = FALSE), exceptions = no_ex)
ok("an id on the renames list may carry two names", r$ok)
r <- flow_check_game(arch, box, names_on_disk = list("33" = c("Hal Stoner" = "2026-05-01")), renames = no_rn, exceptions = no_ex)
ok("the two-names refusal names the remedy", any(grepl("flow_known_renames.csv", r$failures$detail)))
r <- flow_check_game(arch, box, names_on_disk = list("33" = c("Hal Stoner" = "2026-05-01", "Hal Stoned" = "2026-05-02")),
  renames = data.frame(athlete_id = "33", last_date_with_earlier_name = "2026-05-01", stringsAsFactors = FALSE), exceptions = no_ex)
ok("a listed id with three names fails (exactly two allowed)", !r$ok && any(r$failures$check == "id_has_two_names"))
arch_old <- list(gameId = "900000422", date = "2026-07-01", plays = list(play(0L, "33", "Hal Old", "Hal Old steals")))
rn33 <- data.frame(athlete_id = "33", last_date_with_earlier_name = "2026-06-01", stringsAsFactors = FALSE)
r <- flow_check_game(arch_old, box, names_on_disk = list("33" = c("Hal Old" = "2026-05-01", "Hal Stone" = "2026-08-01")),
                     renames = rn33, exceptions = no_ex)
ok("the earlier name on a game after the cut fails", !r$ok && any(r$failures$check == "earlier_name_after_cut"))
arch_new <- arch_old; arch_new$plays[[1]] <- play(0L, "33", "Hal Stone", "Hal Stone steals")
r <- flow_check_game(arch_new, box, names_on_disk = list("33" = c("Hal Old" = "2026-05-01", "Hal Stone" = "2026-08-01")),
                     renames = rn33, exceptions = no_ex)
ok("the current name on a game after the cut passes", r$ok)
box_named <- c("Ann Quill" = "11", "Gia Penn" = "22", "Hal Stone" = "33", "Gia Ward" = "44")
r <- flow_check_game(arch, box_named, renames = renames, exceptions = no_ex)
ok("before the cut, a description naming another box player is unexplained, not a rename",
   all(r$absent$status == "unexplained"))
r <- flow_check_game(arch, box_named[1:3], renames = renames, exceptions = no_ex)
ok("before the cut, with no other box player named, it is a known rename", all(r$absent$status == "known_rename"))
rn99 <- data.frame(athlete_id = "99", last_date_with_earlier_name = "2026-07-01", stringsAsFactors = FALSE)
r <- flow_check_game(arch, box, renames = rn99, exceptions = no_ex)
ok("a rename row matches only its own id", all(r$absent$status == "unexplained"))

arch_null <- arch; arch_null$plays[[1]]$athleteIds <- list(NULL, "22")
r <- flow_check_game(arch_null, box, renames = no_rn, exceptions = no_ex)
ok("a null athlete id fails closed (malformed_play)", !r$ok && any(r$failures$check == "malformed_play"))
arch_short <- arch; arch_short$plays[[1]]$wnba$athleteNames <- I("Ann Quill")
r <- flow_check_game(arch_short, box, renames = no_rn, exceptions = no_ex)
ok("ids and names of different lengths fail closed", !r$ok && any(r$failures$check == "malformed_play"))
arch_noorder <- arch; arch_noorder$plays[[2]]$order <- NULL
r <- tryCatch(flow_check_game(arch_noorder, box, renames = no_rn, exceptions = no_ex), error = function(e) NULL)
ok("a play with no order fails closed, no crash", !is.null(r) && !r$ok && any(r$failures$check == "malformed_play"))

# ---- 3. The archiver refuses a failing game -------------------------------------

fx_rows <- jsonlite::fromJSON("tests/fixtures/flow/guard_game.json")$rows
mk_game <- function(gid, ids) {
  g <- as.data.frame(lapply(fx_rows, function(v) unlist(lapply(v, function(x) if (is.null(x)) NA else x))),
                     stringsAsFactors = FALSE)
  g$period_number <- as.integer(g$period_number); g$score_value <- as.integer(g$score_value)
  g$points_attempted <- as.integer(g$points_attempted); g$team_id <- as.character(g$team_id)
  g$athlete_name_1 <- as.character(g$athlete_name_1)
  cbind(data.frame(game_id = gid, season = 2026L, game_date = "2026-06-01",
                   home_team_id = "16", away_team_id = "18", home_team_abbrev = "WSH", away_team_abbrev = "DAL",
                   home_team_name = "Washington", home_team_mascot = "Mystics", away_team_name = "Dallas",
                   away_team_mascot = "Wings", stringsAsFactors = FALSE),
        g, data.frame(athlete_id_1 = c(ids, NA, NA), athlete_id_2 = NA_character_, athlete_id_3 = NA_character_,
                      athlete_name_2 = NA_character_, athlete_name_3 = NA_character_, wallclock = NA_character_,
                      stringsAsFactors = FALSE))
}

tmp <- tempfile("flow421_"); dir.create(tmp)
pbp <- rbind(mk_game("900000001", c("11", "33")), mk_game("900000002", c("11", "99")))
saveRDS(pbp, file.path(tmp, "pbp.rds"))
saveRDS(data.frame(game_id = rep(c("900000001", "900000002"), each = 2), season = 2026L,
                   athlete_id = rep(c("11", "33"), 2), stringsAsFactors = FALSE), file.path(tmp, "box.rds"))
writeLines(jsonlite::toJSON(list(season = 2026L, matchups = list()), auto_unbox = TRUE), file.path(tmp, "slates.json"))
Sys.setenv(WNBA_PBP_SEASON_RDS = file.path(tmp, "pbp.rds"), WNBA_PLAYER_BOX_RDS = file.path(tmp, "box.rds"))
WEB_FLOW_DIR <- file.path(tmp, "flow"); WEB_JSON_LIVE_PARAMS <- file.path(tmp, "live_params.json")
WEB_JSON_MATCHUPS_SLATES <- file.path(tmp, "slates.json")
err <- tryCatch({ run_live_wp_curves(season = 2026L); NULL }, error = function(e) conditionMessage(e))
ok("run stops with an error naming the guard", !is.null(err) && grepl("athlete id check", err))
ok("with no old file kept, the error does not speak of a mixed folder", !grepl("previous file", err))
ok("the clean game is written", file.exists(file.path(WEB_FLOW_DIR, "900000001.json")))
ok("the game with an id off its box score is not written", !file.exists(file.path(WEB_FLOW_DIR, "900000002.json")))
# The builder checks names against archives on disk (on_disk is passed).
unlink(WEB_FLOW_DIR, recursive = TRUE); dir.create(WEB_FLOW_DIR)
stale <- list(gameId = "900000009", date = "2026-05-01", plays = list(play(0L, "33", "Hal Stoner", "Hal Stoner steals")))
writeLines(jsonlite::toJSON(stale, auto_unbox = TRUE), file.path(WEB_FLOW_DIR, "900000009.json"))
saveRDS(mk_game("900000001", c("11", "33")), file.path(tmp, "pbp.rds"))
err <- tryCatch({ run_live_wp_curves(season = 2026L); NULL }, error = function(e) conditionMessage(e))
ok("builder refuses an id whose name differs from an archive on disk", !is.null(err) &&
   !file.exists(file.path(WEB_FLOW_DIR, "900000001.json")))
FLOW_KNOWN_RENAMES_CSV <- file.path(tmp, "renames.csv")
writeLines(c("athlete_id,last_date_with_earlier_name", "33,2026-05-01"), FLOW_KNOWN_RENAMES_CSV)
err <- tryCatch({ run_live_wp_curves(season = 2026L); NULL }, error = function(e) conditionMessage(e))
ok("after adding the id to the renames list the game is written", is.null(err) &&
   file.exists(file.path(WEB_FLOW_DIR, "900000001.json")))
FLOW_KNOWN_RENAMES_CSV <- file.path("data", "flow_known_renames.csv")

# --rebuild leaves the games being rebuilt out of the name scan.
old <- jsonlite::fromJSON(file.path(WEB_FLOW_DIR, "900000001.json"), simplifyVector = FALSE)
old$plays[[2]]$wnba$athleteNames <- list("Hal Stoner")
writeLines(jsonlite::toJSON(old, auto_unbox = TRUE, null = "null"), file.path(WEB_FLOW_DIR, "900000001.json"))
invisible(file.remove(file.path(WEB_FLOW_DIR, "900000009.json")))
err <- tryCatch({ run_live_wp_curves(season = 2026L, rebuild = TRUE); NULL }, error = function(e) conditionMessage(e))
ok("--rebuild is not refused by the old file of the game being rebuilt", is.null(err))

# Converted archives (WNBA_analytics#431): --rebuild keeps a file that carries a textVersion.
conv <- file.path(WEB_FLOW_DIR, "900000001.json")
txt <- readLines(conv, warn = FALSE)
ok("a rebuilt-from-R archive has no textVersion", !flow_has_text_version(conv))
writeLines(sub("\"generatedAt\":(\"[^\"]*\"),", "\"generatedAt\":\\1,\"textVersion\":1,", txt), conv)
ok("textVersion is detected", flow_has_text_version(conv))
before <- readLines(conv, warn = FALSE)
res <- run_live_wp_curves(season = 2026L, rebuild = TRUE)
ok("--rebuild keeps the converted archive byte for byte", identical(readLines(conv, warn = FALSE), before))
ok("--rebuild reports it as kept, not written", identical(res$kept_converted, "900000001") && res$written == 0L)
res <- run_live_wp_curves(season = 2026L, rebuild = TRUE, force_text = TRUE)
ok("--force-text rewrites it", res$written == 1L && !flow_has_text_version(conv))

# The box rows are filtered to the season: another season's rows for the game do not count.
saveRDS(data.frame(game_id = "900000001", season = 2025L, athlete_id = c("11", "33"), stringsAsFactors = FALSE),
        file.path(tmp, "box.rds"))
err <- tryCatch({ run_live_wp_curves(season = 2026L, rebuild = TRUE); NULL }, error = function(e) conditionMessage(e))
ok("box rows of another season do not pass the game; refusal says the old file is kept",
   !is.null(err) && grepl("keep their previous file", err))

unlink(tmp, recursive = TRUE)
Sys.unsetenv(c("WNBA_PBP_SEASON_RDS", "WNBA_PLAYER_BOX_RDS"))

cat(sprintf("\n%d checks, %d failed\n", checks, failures))
if (failures > 0L) quit(status = 1L)
