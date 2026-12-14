# tests/test_save_daily_inputs.R -- dated roster / injury / rating-SD copies (#515)
# Run: Rscript tests/test_save_daily_inputs.R

root <- normalizePath(".", winslash = "/")
if (!file.exists(file.path(root, "tools", "save_daily_inputs.R"))) root <- normalizePath("..", winslash = "/")
env <- new.env()
sys.source(file.path(root, "tools", "save_daily_inputs.R"), envir = env)
ch <- new.env()
sys.source(file.path(root, "tools", "commit_history.R"), envir = ch)

pass <- 0L; fail <- 0L
check <- function(desc, cond) {
  if (isTRUE(cond)) { pass <<- pass + 1L; cat("  PASS:", desc, "\n") }
  else { fail <<- fail + 1L; cat("  FAIL:", desc, "\n") }
}

sandbox <- function() {
  d <- normalizePath(tempfile("sdi_"), winslash = "/", mustWork = FALSE)
  dir.create(file.path(d, "cache"), recursive = TRUE)
  fx <- utils::read.csv(file.path(root, "tests", "fixtures", "save_daily_inputs_fixture.csv"),
                        stringsAsFactors = FALSE)
  ro <- fx[fx$kind == "roster", ]
  saveRDS(data.frame(team_name = ro$team_name, team_id = ro$team_id, player_id = ro$player_id,
                     player_name = ro$player_name, position = ro$position, jersey = ro$extra,
                     stringsAsFactors = FALSE), file.path(d, "cache", "active_rosters_cache.rds"))
  inj <- fx[fx$kind == "injury", ]
  saveRDS(data.frame(game_date = as.Date(inj$extra), team_name = inj$team_name, player_name = inj$player_name,
                     player_id = inj$player_id, status = inj$position, injury_desc = inj$note,
                     stringsAsFactors = FALSE), file.path(d, "cache", "injury_data_cache.rds"))
  sd <- fx[fx$kind == "rating_sd", ]
  saveRDS(data.frame(team = sd$team_name, ensemble_net_rating = 0, rating_disagreement_sd = as.numeric(sd$extra),
                     stringsAsFactors = FALSE), file.path(d, "cache", "ensemble_team_ratings.rds"))
  d
}
rd <- function(d, f) utils::read.csv(file.path(d, "data", "history", f), colClasses = "character",
                                     na.strings = character(0), stringsAsFactors = FALSE)

nine  <- as.POSIXct("2026-12-14 14:05:00", tz = "UTC")   # 09:05 ET
eve   <- as.POSIXct("2026-12-14 23:10:00", tz = "UTC")   # 18:10 ET
late  <- as.POSIXct("2026-12-15 04:30:00", tz = "UTC")   # 23:30 ET, still Dec 14 in ET
next9 <- as.POSIXct("2026-12-15 14:05:00", tz = "UTC")

cat("== first save of the day ==\n")
d <- sandbox()
res <- env$run_save_daily_inputs(cache_dir = file.path(d, "cache"), repo_root = d, now = nine)
check("all three saved", all(res == "saved"))
r <- rd(d, "roster_history.csv"); i <- rd(d, "injury_history.csv"); s <- rd(d, "rating_sd_history.csv")
check("roster columns", identical(names(r), c("date", "saved_at", "team_name", "team_id", "player_id", "player_name", "position")))
check("roster drops jersey", !"jersey" %in% names(r))
check("injury columns", identical(names(i), c("date", "saved_at", "report_date", "team_name", "player_id", "player_name", "status", "injury_desc")))
check("sd columns", identical(names(s), c("date", "saved_at", "team", "rating_disagreement_sd")))
check("date is the ET day", all(r$date == "2026-12-14"))
check("saved_at is UTC", all(s$saved_at == "2026-12-14T14:05:00Z"))
check("row counts match the caches", nrow(r) == 3 && nrow(i) == 2 && nrow(s) == 2)
check("injury text kept on one line", !any(grepl("[\r\n]", i$injury_desc)))

cat("== one block per run (Slot C 02:16, 09:00, 18:00) ==\n")
slotc <- as.POSIXct("2026-12-14 07:16:00", tz = "UTC")   # 02:16 ET
d0 <- sandbox()
res <- env$run_save_daily_inputs(cache_dir = file.path(d0, "cache"), repo_root = d0, now = slotc)
check("02:16 run saves", all(res == "saved"))
inj <- readRDS(file.path(d0, "cache", "injury_data_cache.rds")); inj$status[1] <- "Questionable"
saveRDS(inj, file.path(d0, "cache", "injury_data_cache.rds"))
res <- env$run_save_daily_inputs(cache_dir = file.path(d0, "cache"), repo_root = d0, now = nine)
check("09:00 run with changed injuries appends its own block", res[["injury"]] == "saved")
check("09:00 run with unchanged rosters and SD appends nothing", res[["roster"]] == "unchanged" && res[["rating_sd"]] == "unchanged")
saveRDS(inj[0, ], file.path(d0, "cache", "injury_data_cache.rds"))
res <- env$run_save_daily_inputs(cache_dir = file.path(d0, "cache"), repo_root = d0, now = eve)
i0 <- rd(d0, "injury_history.csv")
check("18:00 run with an empty injury list appends a marker block", res[["injury"]] == "saved" &&
        sum(i0$saved_at == "2026-12-14T23:10:00Z") == 1 && i0$team_name[i0$saved_at == "2026-12-14T23:10:00Z"] == "")
check("three injury blocks on one date, none rewritten", length(unique(i0$saved_at)) == 3 && all(i0$date == "2026-12-14"))
pick <- function(h, t) { ok <- h$saved_at <= t; h[h$saved_at == max(h$saved_at[ok]), ] }
check("a 09:00 forecast reads the 09:00 block", all(pick(i0, "2026-12-14T14:30:00Z")$saved_at == "2026-12-14T14:05:00Z") &&
        "Questionable" %in% pick(i0, "2026-12-14T14:30:00Z")$status[1])
res <- env$run_save_daily_inputs(cache_dir = file.path(d0, "cache"), repo_root = d0, now = late)
check("a rerun with the same empty list appends nothing", res[["injury"]] == "unchanged")
l_before <- readLines(file.path(d0, "data", "history", "injury_history.csv"))
check("commit_history accepts several blocks on the newest date",
      identical(ch$check_history_rows(l_before[1:3], l_before, "date"), ""))

cat("== unchanged reruns ==\n")
before <- lapply(c("roster_history.csv", "injury_history.csv", "rating_sd_history.csv"),
                 function(f) readLines(file.path(d, "data", "history", f)))
res <- env$run_save_daily_inputs(cache_dir = file.path(d, "cache"), repo_root = d, now = eve)
check("18:00 rerun with identical inputs appends nothing", all(res == "unchanged"))
after <- lapply(c("roster_history.csv", "injury_history.csv", "rating_sd_history.csv"),
                function(f) readLines(file.path(d, "data", "history", f)))
check("files unchanged by the rerun", identical(before, after))
ro <- readRDS(file.path(d, "cache", "active_rosters_cache.rds")); ro$team_name[1] <- "Changed"
saveRDS(ro, file.path(d, "cache", "active_rosters_cache.rds"))

cat("== next day appends ==\n")
res <- env$run_save_daily_inputs(cache_dir = file.path(d, "cache"), repo_root = d, now = next9)
r2 <- rd(d, "roster_history.csv")
check("next day: changed roster saved, unchanged kinds not repeated", res[["roster"]] == "saved" && res[["injury"]] == "unchanged" && res[["rating_sd"]] == "unchanged")
check("old rows kept, new rows appended", nrow(r2) == 6 && identical(r2[1:3, ], r[1:3, ]))
check("new day carries the new roster", "Changed" %in% r2$team_name[r2$date == "2026-12-15"])
for (f in c("roster_history.csv", "injury_history.csv", "rating_sd_history.csv")) {
  old_l <- before[[match(f, c("roster_history.csv", "injury_history.csv", "rating_sd_history.csv"))]]
  new_l <- readLines(file.path(d, "data", "history", f))
  check(sprintf("commit_history accepts the append (%s)", f),
        identical(ch$check_history_rows(old_l, new_l, "date"), ""))
}

cat("== split calls (as run_full_pipeline.R makes them) ==\n")
d2 <- sandbox()
res1 <- env$run_save_daily_inputs(cache_dir = file.path(d2, "cache"), repo_root = d2, now = nine, kinds = c("roster", "injury"))
check("first call writes rosters and injuries only",
      identical(names(res1), c("roster", "injury")) && !file.exists(file.path(d2, "data", "history", "rating_sd_history.csv")))
res2 <- env$run_save_daily_inputs(cache_dir = file.path(d2, "cache"), repo_root = d2, now = nine, kinds = "rating_sd")
check("second call writes the SD", res2[["rating_sd"]] == "saved")

cat("== never fails the pipeline ==\n")
d3 <- sandbox()
unlink(file.path(d3, "cache", "injury_data_cache.rds"))
w <- NULL
res <- withCallingHandlers(
  env$run_save_daily_inputs(cache_dir = file.path(d3, "cache"), repo_root = d3, now = nine),
  warning = function(cnd) { w <<- c(w, conditionMessage(cnd)); invokeRestart("muffleWarning") })
check("missing input warns", length(w) == 1 && grepl("injury: failed", w))
check("other kinds still saved", res[["roster"]] == "saved" && res[["rating_sd"]] == "saved")
saveRDS(data.frame(x = 1), file.path(d3, "cache", "injury_data_cache.rds"))
res <- suppressWarnings(env$run_save_daily_inputs(cache_dir = file.path(d3, "cache"), repo_root = d3, now = next9))
check("wrong columns warns, does not stop", startsWith(res[["injury"]], "failed") && res[["roster"]] == "unchanged")
writeLines("not,the,right,header", file.path(d3, "data", "history", "rating_sd_history.csv"))
res <- suppressWarnings(env$run_save_daily_inputs(cache_dir = file.path(d3, "cache"), repo_root = d3,
                                                   now = as.POSIXct("2026-12-16 14:05:00", tz = "UTC")))
check("unexpected header refuses to append", startsWith(res[["rating_sd"]], "failed"))
check("refused file left as it was", identical(readLines(file.path(d3, "data", "history", "rating_sd_history.csv")),
                                               "not,the,right,header"))
check("no temp files left", !length(list.files(file.path(d3, "data", "history"), pattern = "\\.tmp-")))

cat("== wiring ==\n")
pl <- readLines(file.path(root, "run_full_pipeline.R"))
i_inj <- grep('run_stage\\("injury_scraper.R"', pl)
i_ri  <- grep("run_save_daily_inputs_rosters_injuries", pl)
i_sim <- grep('"season_simulator.R",', pl, fixed = TRUE)
i_sd  <- grep("run_save_daily_inputs_rating_sd", pl)
check("rosters/injuries saved right after injury_scraper.R", length(i_ri) == 1 && i_ri > i_inj && i_ri - i_inj <= 4)
check("rating SD saved after season_simulator.R", length(i_sd) == 1 && i_sd > i_sim[1])
check("commit_history.R lists all three", all(c("data/history/roster_history.csv", "data/history/injury_history.csv",
                                               "data/history/rating_sd_history.csv") %in% names(ch$HISTORY_FILES)))
pw <- paste(readLines(file.path(root, "tools", "publish_web.R")), collapse = "\n")
check("publish_web.R hist_paths lists all three", all(vapply(c("roster_history.csv", "injury_history.csv",
                                                              "rating_sd_history.csv"), grepl, logical(1), x = pw, fixed = TRUE)))

cat(sprintf("\n%d passed, %d failed\n", pass, fail))
if (fail > 0) quit(status = 1)
