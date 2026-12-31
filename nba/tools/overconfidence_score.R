# Overconfidence check, issue 637 step 3. Rules: docs/research/overconfidence_rules.md.
# Rscript tools/overconfidence_score.R --manifest   hash the rebuilt forecasts (reads no result)
# Rscript tools/overconfidence_score.R --score      score them once the manifest is committed
# BT637 = folder holding data/ and seasons/.
suppressPackageStartupMessages(library(jsonlite)); source("tools/season_rebuild_lib.R"); source("tools/overconfidence_lib.R"); source("R/atomic_write.R")
a <- commandArgs(TRUE); B <- Sys.getenv("BT637"); stopifnot(nzchar(B), length(a) == 1, a %in% c("--manifest", "--score"))
MAN <- "docs/research/overconfidence_forecasts.json"; OUT <- "docs/research/overconfidence"
rules <- read_json("docs/research/overconfidence_rules.json", simplifyVector = TRUE)
stopifnot(identical(as.integer(rules$seasons), OC_SEASONS), setequal(rules$checks, OC_CHECKS), setequal(rules$blocks, OC_BLOCKS), rules$smallest_difference$slope == OC_STATS$slope$smallest)
files <- function(s) list.files(file.path(B, "seasons", paste0("season_", s)), "^\\d{4}-\\d{2}-\\d{2}\\.rds$", full.names = TRUE)
manifest <- do.call(rbind, lapply(OC_SEASONS, function(s) {
  z <- read_json(file.path(B, "seasons", paste0("season_", s), "summary.json"), simplifyVector = TRUE); f <- files(s)
  want <- rules$games_planned[[as.character(s)]]
  if (z$runs != z$runs_planned || length(f) != z$runs || z$runs_with_missing_ratings != 0 || isTRUE(z$timing_only) || z$games != want || z$daily_games != want || z$weekly_games != want) stop("season ", s, " is not complete")
  t <- tempfile(); writeLines(paste(basename(f), unname(tools::md5sum(f))), t, sep = "\n")
  data.frame(season = s, commit = z$commit, files = length(f), games = z$games, md5_of_md5s = unname(tools::md5sum(t))) }))
if (a == "--manifest") { write_json_atomic(manifest, MAN, pretty = TRUE, auto_unbox = TRUE); print(manifest); quit(save = "no") }

git <- function(...) system2("git", c(...), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files")
need <- c(MAN, "docs/research/overconfidence_rules.md", "docs/research/overconfidence_rules.json", "docs/research/overconfidence_settings.md", "tools/overconfidence_lib.R", "tools/overconfidence_score.R")
if (length(git("ls-files", need)) != length(need)) stop("rules, settings, scripts and manifest must be committed first")
if (!isTRUE(all.equal(fromJSON(MAN), manifest, check.attributes = FALSE))) stop("the rebuilt forecasts are not the committed ones")
inp <- fromJSON("docs/research/season_rebuild_inputs.json"); now <- unname(tools::md5sum(file.path(B, "data", inp$file)))
if (anyNA(now) || any(now != inp$md5)) stop("a listed input is missing or changed")

load1 <- function(set) oc_prepare(do.call(rbind, lapply(OC_SEASONS, function(s) {
  f <- do.call(rbind, lapply(files(s), function(z) readRDS(z)$forecasts[, c("game_id", "game_date", "season", "predicted_home_win_prob", "as_of", "weekly_run")]))
  oc_join(f, sr_season_games(sr_regular(as.data.frame(arrow::read_parquet(file.path(B, "data/schedule", sprintf("nba_schedule_%d.parquet", s))))), s), set) })))
daily <- load1("daily"); weekly <- load1("weekly")
r <- oc_score(daily, weekly, rules$n_boot, rules$seed)
r <- c(list(settings = rules[c("skill", "issue", "seed", "n_boot")], audit = list(source_commit = git("rev-parse", "HEAD"), games_scored = sum(!daily$cup_final))), r)
dir.create(OUT, showWarnings = FALSE)
i <- match(daily$game_id, weekly$game_id)
write_csv_atomic(cbind(daily[, c("season", "game_id", "game_date", "home", "away", "p", "y", "cup_final", "min_played")], p_weekly = weekly$p[i]), file.path(OUT, "games.csv"), row.names = FALSE)
write_json_atomic(r, file.path(OUT, "results.json"), pretty = TRUE, auto_unbox = TRUE, digits = 8)
cat("gate:", r$gate, "\n"); print(unlist(r$verdict)); print(r$intervals, digits = 3); print(r$by_season, digits = 3); print(r$parts, digits = 3)
