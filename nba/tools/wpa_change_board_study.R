# ==============================================================================
# tools/wpa_change_board_study.R - issue 676: tests every night and view, for every run of the rules
# (docs/research/wpa_change_board_rules.json). Writes one file a night to a scratch folder and prints no result;
# tools/wpa_change_board_results.R reads them.
# Usage: Rscript tools/wpa_change_board_study.R <scratch> <group> [workers]
#   main   2025-26, all runs          home   2025-26, figures rebuilt from the other margin form
#   g20    2025-26, only games in which both teams had played 20 or more
#   now    2026-27, in progress, all runs
# Run it under the shared compute lock. No night starts near the no-run hours; a second call goes on from there.
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite); library(parallel) })
a <- commandArgs(TRUE); S <- normalizePath(a[1], "/"); GROUP <- match.arg(a[2], c("main", "home", "g20", "now")); W <- if (length(a) > 2) as.integer(a[3]) else 8L
if (length(system2("git", c("status", "--porcelain", "--untracked-files=no"), stdout = TRUE))) stop("tracked files have uncommitted changes")
SHA <- system2("git", c("rev-parse", "HEAD"), stdout = TRUE)
SRC <- c("R/hot_players.R", "R/change_board_fields.R", "R/change_board.R", "tools/change_board_study_lib.R", "tools/wpa_change_board_lib.R")
for (f in SRC) source(f)
wcb_add_stats(); CPP <- file.path(S, "cpp"); dir.create(CPP, FALSE); wcb_compile(CPP)
rules <- fromJSON("docs/research/wpa_change_board_rules.json", simplifyVector = FALSE)
SEASON <- if (GROUP == "now") 2027L else 2026L
# The files must be the ones the amendments list.
md5_list <- function(dir) { f <- sort(list.files(dir, "\\.json$", full.names = TRUE)); t <- tempfile(); con <- file(t, "wb"); writeLines(paste0(unname(tools::md5sum(f)), "  ", basename(f)), con, sep = "\n"); close(con); unname(tools::md5sum(t)) }
box <- file.path(S, "cache", sprintf("nba_player_box_%d.rds", SEASON))
dir_wpa <- switch(GROUP, now = "web/public/data/wpa_games", home = file.path(S, "backfill_home/season/wpa_games"), file.path(S, "backfill/season/wpa_games"))
want_box <- if (SEASON == 2027L) rules$amendment_7$`files_2026-27`[[2]]$md5 else Filter(function(x) x$file == "nba_player_box_2026.rds", rules$margins$data_files)[[1]]$md5
want_wpa <- switch(GROUP, now = rules$amendment_7$`files_2026-27`[[1]]$md5_of_md5_list, home = NULL, Filter(function(x) x$folder == "wpa_games", rules$amendment_3$files)[[1]]$md5_of_md5_list)
stopifnot(identical(unname(tools::md5sum(box)), want_box)); got <- md5_list(dir_wpa)
if (!is.null(want_wpa) && !identical(got, want_wpa)) stop("game files differ from the listed ones: ", got)

cup <- if (SEASON == 2026L) vapply(rules$margins$excluded_games, `[[`, "", "game_id") else rules$amendment_8$cup_final_2026_27
L <- wcb_load(box, dir_wpa, cup); d <- L$d; NIGHTS <- wcb_nights(L$all)
if (GROUP == "g20") { m <- read.csv(file.path(S, "margins/margins_2025_26.csv"), colClasses = c(game_id = "character"))
  d <- wcb_order(d[d$game_id %in% m$game_id[m$n_home >= 20 & m$n_away >= 20], ]) }
RUNS <- wcb_runs(d, SEASON, full = GROUP %in% c("main", "now"))
OUT <- file.path(S, "board", GROUP); dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
code <- paste(tools::md5sum(c(SRC, "tools/wpa_change_board_shuffle.cpp")), collapse = " "); meta <- file.path(OUT, "meta.rds")
if (file.exists(meta) && !identical(readRDS(meta)$code, code)) stop("this folder holds nights made by other code: use a new scratch folder")
if (!file.exists(meta)) saveRDS(list(code = code, commit = SHA, group = GROUP, season = SEASON, nights = NIGHTS, counts = L$counts, games = length(unique(d$game_id)), wpa_md5 = got, box_md5 = want_box, d = d, runs = RUNS), meta)
done <- function(t) file.path(OUT, paste0(t, ".rds")); todo <- Filter(function(t) !file.exists(done(t)), as.character(NIGHTS))
cat(GROUP, "nights", length(NIGHTS), "to do", length(todo), "player-games", nrow(d), "runs", length(RUNS), "commit", substr(SHA, 1, 8), "\n")
closed <- function() { h <- format(Sys.time(), "%H%M"); (h >= "0135" && h < "0300") || (h >= "0350" && h < "0930") || (h >= "1735" && h < "1845") }
cl <- makePSOCKcluster(W); T0 <- Sys.time()
clusterExport(cl, c("SRC", "d", "RUNS", "OUT", "done", "closed"))
invisible(clusterEvalQ(cl, { for (f in SRC) source(f); wcb_add_stats(); wcb_compile(tempdir()); NULL }))
r <- tryCatch(parLapplyLB(cl, todo, function(t) { if (closed()) return("closed")
  o <- wcb_night(d, RUNS, t); f <- done(t); saveRDS(list(night = t, rows = o), paste0(f, ".part")); file.rename(paste0(f, ".part"), f); "ok" }, chunk.size = 1L), finally = stopCluster(cl))
cat("nights done", sum(unlist(r) == "ok"), "not started (closed hours)", sum(unlist(r) == "closed"), "minutes", round(as.numeric(Sys.time() - T0, units = "mins"), 1), "\n")
if (any(unlist(r) == "closed")) quit(status = 3L)
