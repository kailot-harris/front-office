# ==============================================================================
# tests/test_postseason.R - postseason.json (front-office#287, PA-1 NFL Postseason page).
# Offline, base R plus jsonlite; writes only to tempdir(). cache/ is untracked, so every rule
# runs against a synthetic schedule, ledger and playoff picture; only the committed JSON is
# read from the repo.
#   1. no postseason games yet -> not_set, empty rounds, no seeds
#   2. a bracket in progress: states, seeds from playoff_picture, forecast kinds
#   3. grading uses only genuine pre-game ledger rows; a final game without one stays ungraded
#   4. seeds are dropped when the Wild Card schedule disagrees with them
#   5. complete once the Super Bowl is final; neutral site flagged
#   6. the committed JSON, the pipeline and manifest wiring, betting vocabulary
#   7. the projected field (postseason_projected_field.json, NFL_analytics#507): clubs, records,
#      pairings, next out, level clubs; when it is withheld
#   8. the projected field's file, writer and wiring
# Run: Rscript tests/test_postseason.R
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
source("export_postseason.R")
log_warn <- function(msg, ...) invisible(NULL)

utc <- function(x) as.POSIXct(x, tz = "UTC")
game <- function(game_id, game_type, gameday, gametime, away, home, away_score = NA, home_score = NA,
                 location = "Home", season = 2026L) {
  data.frame(season = season, game_id = game_id, game_type = game_type, gameday = gameday,
             gametime = gametime, away_team = away, home_team = home, away_score = away_score,
             home_score = home_score, location = location, stringsAsFactors = FALSE)
}
# Regular season: one final game per pair is enough for records; all final.
reg <- rbind(
  game("2026_18_MIA_BUF", "REG", "2027-01-03", "13:00", "MIA", "BUF", 10, 24),
  game("2026_18_KC_DEN", "REG", "2027-01-03", "16:25", "KC", "DEN", 20, 17),
  game("2026_18_DAL_PHI", "REG", "2027-01-03", "13:00", "DAL", "PHI", 14, 14),
  game("2026_18_GB_DET", "REG", "2027-01-03", "16:25", "GB", "DET", 21, 28)
)
afc <- c("BUF", "DEN", "HOU", "BAL", "LAC", "PIT", "KC")
nfc <- c("SEA", "PHI", "DET", "TB", "LA", "GB", "SF")
seed_rows <- function(teams) lapply(seq_along(teams), function(i) list(seed = i, team = teams[i]))
picture <- list(afc_seeds = seed_rows(afc), nfc_seeds = seed_rows(nfc))
wc <- rbind(
  game("2026_19_KC_DEN", "WC", "2027-01-09", "16:30", "KC", "DEN", 13, 27),    # final, genuine row (DEN favoured)
  game("2026_19_PIT_HOU", "WC", "2027-01-09", "20:00", "PIT", "HOU", 24, 21),  # final, genuine row (HOU favoured) -> miss
  game("2026_19_LAC_BAL", "WC", "2027-01-10", "13:00", "LAC", "BAL", 20, 17),  # final, no genuine row -> ungraded
  game("2026_19_SF_PHI", "WC", "2027-01-10", "16:30", "SF", "PHI"),            # kicked off, no score yet
  game("2026_19_GB_DET", "WC", "2027-01-11", "20:00", "GB", "DET"),            # scheduled, current projection
  game("2026_19_LA_TB", "WC", "2027-01-11", "16:30", "LA", "TB")               # scheduled, nothing
)
ledger <- list(rows = list(
  list(game_id = "2026_19_KC_DEN", kind = "genuine", home_win_probability = 0.64, forecast_generated_at = "2027-01-09T12:00:00Z"),
  list(game_id = "2026_19_PIT_HOU", kind = "genuine", home_win_probability = 0.58, forecast_generated_at = "2027-01-09T12:00:00Z"),
  list(game_id = "2026_19_LAC_BAL", kind = "backtest", home_win_probability = 0.70, forecast_generated_at = "2027-01-12T12:00:00Z")
))
projected <- data.frame(season = 2026L, game_id = c("2026_19_GB_DET", "2026_19_LAC_BAL"),
                        home_win_prob = c(0.6123, 0.55), stringsAsFactors = FALSE)
names_map <- list(DEN = "Denver Broncos", KC = "Kansas City Chiefs")
NOW <- utc("2027-01-10 22:00:00")  # 17:00 Eastern: SF at PHI kicked off at 16:30

# 1. not_set ------------------------------------------------------------------------------
r0 <- build_postseason(reg, ledger = NULL, projected = NULL, picture = picture, season = 2026L, now = NOW)
ok("1a no postseason games -> not_set", identical(r0$status, "not_set"))
ok("1b four rounds, all empty", length(r0$rounds) == 4L && all(vapply(r0$rounds, function(r) length(r$games), 0L) == 0L))
ok("1c round order WC, DIV, CON, SB", identical(vapply(r0$rounds, `[[`, "", "code"), c("WC", "DIV", "CON", "SB")))
ok("1d no seeds before the bracket exists", identical(r0$seeds_verified, FALSE))
ok("1e regular season complete flag", isTRUE(r0$regular_season_complete))
r0b <- build_postseason(rbind(reg, game("2026_18_NE_NYJ", "REG", "2027-01-04", "13:00", "NE", "NYJ")),
                        picture = picture, season = 2026L, now = NOW)
ok("1f an unplayed regular-season game -> not complete", identical(r0b$regular_season_complete, FALSE))

# 2. in progress -------------------------------------------------------------------------
sched <- rbind(reg, wc)
r1 <- build_postseason(sched, ledger = ledger, projected = projected, picture = picture, names = names_map,
                       season = 2026L, now = NOW)
g1 <- r1$rounds[[1]]$games
by_id <- setNames(g1, vapply(g1, `[[`, "", "game_id"))
ok("2a status in_progress", identical(r1$status, "in_progress"))
ok("2b six Wild Card games, sorted by kickoff", length(g1) == 6L && identical(g1[[1]]$game_id, "2026_19_KC_DEN"))
ok("2c seeds verified", isTRUE(r1$seeds_verified))
ok("2d seeds attached (DEN 2, KC 7)", identical(by_id[["2026_19_KC_DEN"]]$home$seed, 2L) && identical(by_id[["2026_19_KC_DEN"]]$away$seed, 7L))
ok("2e team names from standings, abbreviation fallback",
   identical(by_id[["2026_19_KC_DEN"]]$home$name, "Denver Broncos") && identical(by_id[["2026_19_SF_PHI"]]$home$name, "PHI"))
ok("2f regular-season records with ties", identical(by_id[["2026_19_SF_PHI"]]$home$record, "0-0-1") && identical(by_id[["2026_19_KC_DEN"]]$home$record, "0-1"))
ok("2g states", identical(by_id[["2026_19_KC_DEN"]]$state, "final") &&
     identical(by_id[["2026_19_SF_PHI"]]$state, "in_progress") && identical(by_id[["2026_19_GB_DET"]]$state, "scheduled"))
ok("2h conference from the home team", identical(by_id[["2026_19_KC_DEN"]]$conference, "AFC") && identical(by_id[["2026_19_GB_DET"]]$conference, "NFC"))
ok("2i scheduled game shows the current projection",
   identical(by_id[["2026_19_GB_DET"]]$forecast$kind, "current") && isTRUE(all.equal(by_id[["2026_19_GB_DET"]]$forecast$home_win_probability, 0.612)))
ok("2j a game with nothing to show has no forecast", identical(by_id[["2026_19_LA_TB"]]$forecast, NA))
ok("2k kickoff is UTC ISO", identical(by_id[["2026_19_KC_DEN"]]$kickoff, "2027-01-09T21:30:00Z"))

# 3. grading ------------------------------------------------------------------------------
ok("3a correct pick graded", isTRUE(by_id[["2026_19_KC_DEN"]]$forecast_correct) && identical(by_id[["2026_19_KC_DEN"]]$forecast$kind, "pregame"))
ok("3b missed pick graded", identical(by_id[["2026_19_PIT_HOU"]]$forecast_correct, FALSE))
ok("3c final game without a genuine row: no forecast, ungraded (backtest and current rows ignored)",
   identical(by_id[["2026_19_LAC_BAL"]]$forecast, NA) && is.na(by_id[["2026_19_LAC_BAL"]]$forecast_correct))
ok("3d summary counts", identical(r1$summary$graded, 2L) && identical(r1$summary$correct, 1L) &&
     r1$summary$games_final == 3L && r1$summary$games_scheduled == 6L)
ok("3e winner recorded", identical(by_id[["2026_19_PIT_HOU"]]$winner, "PIT"))

# 4. seeds that disagree with the schedule are dropped -----------------------------------
bad <- picture; bad$afc_seeds <- seed_rows(c("BUF", "HOU", "DEN", "BAL", "LAC", "PIT", "KC"))
r2 <- build_postseason(sched, picture = bad, season = 2026L, now = NOW)
ok("4a mismatched seeds -> seeds_verified false", identical(r2$seeds_verified, FALSE))
ok("4b games still listed, seeds NA", length(r2$rounds[[1]]$games) == 6L && is.na(r2$rounds[[1]]$games[[1]]$home$seed))
r2b <- build_postseason(sched, picture = NULL, season = 2026L, now = NOW)
ok("4c no playoff picture -> no seeds", identical(r2b$seeds_verified, FALSE))

# 5. complete -----------------------------------------------------------------------------
sb <- game("2026_22_DEN_SEA", "SB", "2027-02-07", "18:30", "DEN", "SEA", 24, 20, location = "Neutral")
r3 <- build_postseason(rbind(sched, sb), picture = picture, season = 2026L, now = utc("2027-02-09 12:00:00"))
sbg <- r3$rounds[[4]]$games[[1]]
ok("5a complete once the Super Bowl is final", identical(r3$status, "complete"))
ok("5b Super Bowl: neutral site, no conference", isTRUE(sbg$neutral_site) && is.na(sbg$conference))
ok("5c Super Bowl winner is the away side", identical(sbg$winner, "DEN"))

# JSON round trip keeps nulls
js <- fromJSON(as.character(ps_to_json(r1)), simplifyVector = FALSE)
jg <- Filter(function(g) identical(g$game_id, "2026_19_LA_TB"), js$rounds[[1]]$games)[[1]]
ok("5d JSON: missing forecast is null", "forecast" %in% names(jg) && is.null(jg$forecast))

# 6. committed JSON and wiring -----------------------------------------------------------
committed <- file.path("web", "public", "data", "postseason.json")
ok("6a committed postseason.json exists", file.exists(committed))
if (file.exists(committed)) {
  cj <- fromJSON(committed, simplifyVector = FALSE)
  ok("6b schema_version and sport", identical(cj$schema_version, 1L) && identical(cj$sport, "nfl"))
  ok("6c status is a known value", cj$status %in% c("not_set", "in_progress", "complete"))
  ok("6d four rounds", length(cj$rounds) == 4L)
}
pipe <- paste(readLines("run_full_pipeline.R", warn = FALSE), collapse = "\n")
ok("6e pipeline stage registered after the forecast ledger",
   grepl('run_stage\\("export_postseason.R"', pipe) &&
     regexpr('run_stage\\("export_postseason.R"', pipe) > regexpr('run_stage\\("export_forecast_ledger.R"', pipe))
ok("6f config declares WEB_JSON_POSTSEASON", exists("WEB_JSON_POSTSEASON") && basename(WEB_JSON_POSTSEASON) == "postseason.json")
mf <- paste(readLines(file.path("tools", "write_data_manifest.R"), warn = FALSE), collapse = "\n")
ok("6g manifest description and spec", lengths(regmatches(mf, gregexpr('"postseason.json"', mf))) >= 2L)
banned <- "\\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spread|spreads|gambling)\\b|over/under|implied_probability"
src <- paste(readLines("export_postseason.R", warn = FALSE), collapse = "\n")
ok("6h no betting vocabulary in the stage or its output",
   !grepl(banned, src, ignore.case = TRUE) && (!file.exists(committed) ||
     !grepl(banned, paste(readLines(committed, warn = FALSE), collapse = "\n"), ignore.case = TRUE)))

# 7. projected field ----------------------------------------------------------------------
# A few completed games per club. Records are read from the games, not typed in. CLE's 0-0-1 is
# level with 1-1 on win percentage, so that group has no single record.
rg <- function(wk, away, home, as, hs) game(sprintf("2026_%02d_%s_%s", wk, away, home), "REG", "2026-11-01", "13:00", away, home, as, hs)
reg7 <- rbind(
  rg(1, "MIA", "BUF", 10, 20), rg(2, "BUF", "NYJ", 20, 10),   # BUF 2-0
  rg(1, "LV", "DEN", 10, 20),  rg(2, "TEN", "DEN", 10, 20),   # DEN 2-0
  rg(1, "TEN", "HOU", 10, 20), rg(2, "HOU", "LV", 10, 20),    # HOU 1-1, LV 1-1, TEN 0-2
  rg(1, "BAL", "CLE", 17, 17), rg(2, "NYJ", "BAL", 20, 10),   # BAL 0-1-1, CLE 0-0-1, NYJ 1-1
  rg(3, "LAC", "MIA", 20, 10), rg(4, "PIT", "LAC", 10, 20),   # LAC 2-0, PIT 0-1, MIA 0-2
  rg(3, "KC", "TEN", 20, 10),  rg(5, "KC", "PIT", 10, 20),    # KC 1-1, PIT 1-1
  rg(1, "DAL", "PHI", 14, 14), rg(1, "GB", "DET", 21, 28), rg(1, "SF", "SEA", 10, 20),
  rg(1, "NO", "TB", 10, 20),   rg(2, "LA", "GB", 10, 20),  rg(2, "NO", "LA", 10, 20),
  rg(2, "SF", "ARI", 20, 10)
)
rec7 <- ps_record_table(reg7)
ok("7a record table: wins, losses, ties, win_pct", rec7$BAL$record == "0-1-1" && isTRUE(all.equal(rec7$BAL$win_pct, 0.25)) &&
     rec7$BAL$games == 2L && rec7$LAC$record == "2-0")
prow <- function(teams) lapply(seq_along(teams), function(i) list(
  seed = i, team = teams[i], team_name = paste("Club", teams[i]), division = unname(NFL_DIVISIONS[teams[i]]),
  role = if (i <= 4) "division_winner" else "wildcard", win_pct = round(rec7[[teams[i]]]$win_pct, 3)))
pic7 <- list(generated_at = "2026-12-27T09:25:02Z", season = 2026L,
             afc_seeds = prow(c("BUF", "DEN", "HOU", "BAL", "LAC", "KC", "PIT")),
             nfc_seeds = prow(c("SEA", "DET", "TB", "PHI", "GB", "LA", "SF")),
             afc_bubble = list(list(team = "NYJ", team_name = "Club NYJ", playoff_prob = 0.491),
                               list(team = "CLE", team_name = "Club CLE", playoff_prob = 0)),
             nfc_bubble = list())
st7 <- list(teams = lapply(names(rec7), function(t) list(team = t, team_name = paste("Club", t), playoff_prob = 0.5,
                                                         games_played = rec7[[t]]$games)))
f7 <- build_projected_field(reg7, picture = pic7, standings = st7, season = 2026L, now = NOW)
ok("7b status projected with the picture's as-of time", identical(f7$status, "projected") && identical(f7$as_of, "2026-12-27T09:25:02Z") &&
     identical(f7$generated_at, "2027-01-10T22:00:00Z"))
a7 <- f7$conferences[[1]]
ok("7c AFC then NFC, seven clubs each in seed order", identical(vapply(f7$conferences, `[[`, "", "conference"), c("AFC", "NFC")) &&
     all(vapply(f7$conferences, function(x) identical(vapply(x$seeds, `[[`, 0L, "seed"), 1:7), NA)))
ok("7d club row: record, role, playoff probability", identical(a7$seeds[[4]]$record, "0-1-1") && identical(a7$seeds[[4]]$role, "division_winner") &&
     identical(a7$seeds[[5]]$role, "wildcard") && identical(a7$seeds[[5]]$playoff_prob, 0.5))
ok("7e wild-card pairings 2v7, 3v6, 4v5", identical(a7$wild_card, list(list(home_seed = 2L, away_seed = 7L),
   list(home_seed = 3L, away_seed = 6L), list(home_seed = 4L, away_seed = 5L))))
ok("7f next out keeps only clubs with a chance left", length(a7$next_out) == 1L && identical(a7$next_out[[1]]$team, "NYJ"))
lv <- a7$level_on_record
ok("7g level clubs in seed order, clubs outside named apart, division winners never compared with wild cards",
   length(lv) == 2L && identical(unlist(lv[[1]]$in_field), c("BUF", "DEN")) && length(lv[[1]]$out) == 0L &&
     identical(unlist(lv[[2]]$in_field), c("KC", "PIT")) && identical(sort(unlist(lv[[2]]$out)), c("CLE", "LV", "NYJ")) &&
     is.na(lv[[2]]$record), paste(as.character(ps_to_json(lv)), collapse = ""))
txt7 <- as.character(ps_to_json(f7))
ok("7h no game id, forecast or win chance anywhere in it", !grepl("game_id|forecast|win_prob|kickoff", txt7))
ok("7i lists stay lists in JSON (no out, no next_out)", is.list(fromJSON(txt7, simplifyVector = FALSE)$conferences[[2]]$next_out) &&
     grepl('"next_out": \\[\\]', txt7))

# withheld: each case is a status, never a stop and never clubs
withheld <- function(x, status) identical(x$status, status) && length(x$conferences) == 0L
pic_bad <- pic7; pic_bad$afc_seeds[[1]]$win_pct <- 0.5
ok("7j a record that disagrees with the seeds' win_pct -> not_available", withheld(build_projected_field(reg7, pic_bad, st7, 2026L), "not_available"))
st_bad <- st7
for (i in seq_along(st_bad$teams)) if (st_bad$teams[[i]]$team == "BUF") st_bad$teams[[i]]$games_played <- 9L
ok("7k games played disagrees for a club in the field -> not_available",
   withheld(build_projected_field(reg7, pic7, st_bad, 2026L), "not_available"))
ok("7l missing picture, or one from another season -> not_available",
   withheld(build_projected_field(reg7, NULL, st7, 2026L), "not_available") &&
     withheld(build_projected_field(reg7, modifyList(pic7, list(season = 2025L)), st7, 2026L), "not_available"))
none <- reg7; none$home_score <- NA; none$away_score <- NA
ok("7m no completed games -> no_games", withheld(build_projected_field(none, pic7, st7, 2026L), "no_games"))
wc6 <- function(n) do.call(rbind, lapply(seq_len(n), function(i) wc[i, ]))
ok("7n five wild-card games scheduled -> still projected; six -> bracket_set",
   identical(build_projected_field(rbind(reg7, wc6(5)), pic7, st7, 2026L)$status, "projected") &&
     withheld(build_projected_field(rbind(reg7, wc6(6)), pic7, st7, 2026L), "bracket_set"))
# all six pairings from the seeds themselves: the bye clubs are named only once that check passes
six <- do.call(rbind, unlist(lapply(c("afc_seeds", "nfc_seeds"), function(k) lapply(2:4, function(h) {
  p <- pic7[[k]]; a <- p[[9 - h]]$team; b <- p[[h]]$team
  game(sprintf("2026_19_%s_%s", a, b), "WC", "2027-01-09", "16:30", a, b, NA, NA)
})), recursive = FALSE))
b7 <- build_projected_field(rbind(reg7, six), pic7, st7, 2026L)$byes
ok("7n2 bracket_set names the two bye clubs with seed, name and record",
   identical(vapply(b7, `[[`, "", "team"), c("BUF", "SEA")) && identical(b7[[1]]$record, "2-0") &&
     identical(b7[[1]]$name, "Club BUF") && identical(b7[[1]]$seed, 1L))
ok("7n3 no bye club when the seeds do not match the schedule",
   length(build_projected_field(rbind(reg7, wc6(6)), pic7, st7, 2026L)$byes) == 0L)
st_na <- st7; st_na$teams <- lapply(st_na$teams, function(t) { t["playoff_prob"] <- list(NULL); t })
ok("7o missing playoff probability stays missing", is.na(build_projected_field(reg7, pic7, st_na, 2026L)$conferences[[1]]$seeds[[1]]$playoff_prob))
ok("7p postseason.json is unaffected: still not_set, no games",
   identical(build_postseason(reg7, picture = pic7, season = 2026L, now = NOW)$status, "not_set"))

# 8. the projected field's file and wiring -------------------------------------------------
td <- file.path(tempdir(), "pf"); dir.create(td, showWarnings = FALSE)
saveRDS(reg7, file.path(td, "s.rds"))
writeLines(ps_to_json(pic7), file.path(td, "p.json")); writeLines(ps_to_json(st7), file.path(td, "st.json"))
out8 <- file.path(td, "out.json")
invisible(run_export_projected_field(out8, file.path(td, "s.rds"), file.path(td, "p.json"), file.path(td, "st.json"), season = 2026L))
ok("8a writes a readable file equal to the build", identical(fromJSON(out8, simplifyVector = FALSE)$conferences[[1]]$seeds[[5]]$team, "LAC"))
ok("8b leaves no temporary files behind", identical(sort(list.files(td, all.files = TRUE, no.. = TRUE)), c("out.json", "p.json", "s.rds", "st.json")))
ok("8c written through R/atomic_write.R", grepl("write_lines_atomic\\(ps_to_json\\(res\\), out_file", src))
ok("8d config, pipeline stage after export_web_datasets.R, manifest description and spec",
   identical(basename(WEB_JSON_POSTSEASON_PROJECTED), "postseason_projected_field.json") &&
     regexpr('call_fn = "run_export_projected_field"', pipe) > regexpr('run_stage\\("export_web_datasets.R"', pipe) &&
     grepl("output = WEB_JSON_POSTSEASON_PROJECTED, strict_output = TRUE", pipe) &&
     lengths(regmatches(mf, gregexpr('"postseason_projected_field.json"', mf))) >= 2L)
pfc <- file.path("web", "public", "data", "postseason_projected_field.json")
ok("8e committed file exists and has no betting vocabulary", file.exists(pfc) &&
     !grepl(banned, paste(readLines(pfc, warn = FALSE), collapse = "\n"), ignore.case = TRUE))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
