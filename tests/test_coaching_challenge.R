# ==============================================================================
# tests/test_coaching_challenge.R  (WNBA_analytics#407)
#
# build_coaching_dataset.R must not publish a challenge figure it did not measure.
# Runs the real builder in a throwaway copy of the repo's own files (temp folder,
# no network). Every play-by-play row below is SYNTHETIC, built in this file.
#   1. play-by-play cache missing: the builder stops and the coaching file that
#      was already published is left byte for byte as it was
#   2. cache present but lacking a finished season: the same
#   3. complete cache, one team with no challenges: that team gets no challenge
#      rate, 0 attempts, no in-game percentile and no Coach Impact Rating; teams
#      with challenges keep theirs
# Base R + jsonlite, [PASS]/[FAIL] lines, non-zero exit on failure (repo convention).
# Usage (repo root): Rscript tests/test_coaching_challenge.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE) else base
})
setwd(REPO_ROOT)
source("config.R")

failures <- 0L; checks <- 0L
check <- function(ok, label, detail = NULL) {
  checks <<- checks + 1L
  if (isTRUE(ok)) cat("[PASS]", label, "\n")
  else { failures <<- failures + 1L; cat("[FAIL]", label, if (is.null(detail)) "" else paste("--", detail), "\n") }
}

# ---- a throwaway project: the builder and what it sources, nothing else ----------
make_project <- function() {
  root <- tempfile("coach_"); dir.create(root)
  file.create(file.path(root, ".here"))               # here::here() root marker
  for (f in c("config.R", "logging_utils.R", "wnba_cache_utils.R", "build_coaching_dataset.R")) {
    file.copy(f, file.path(root, f))
  }
  dir.create(file.path(root, "R")); file.copy(list.files("R", full.names = TRUE), file.path(root, "R"))
  if (file.exists(file.path("data", "season_lifecycle.json"))) {
    dir.create(file.path(root, "data")); file.copy(file.path("data", "season_lifecycle.json"), file.path(root, "data"))
  }
  dir.create(file.path(root, "cache"))
  dir.create(file.path(root, "web", "public", "data"), recursive = TRUE)
  root
}
PUBLISHED <- '[{"teamAbbr":"ATL","note":"the file published before this run"}]'
out_path <- function(root) file.path(root, "web", "public", "data", "coaching_metrics.json")
run_builder <- function(root) {
  old <- setwd(root); on.exit(setwd(old))
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), "build_coaching_dataset.R",
                                  stdout = TRUE, stderr = TRUE))
  list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), out = out)
}

NICKNAMES <- c(ATL = "Dream", CHI = "Sky", CON = "Sun", DAL = "Wings", GS = "Valkyries", IND = "Fever",
               LA = "Sparks", LV = "Aces", MIN = "Lynx", NY = "Liberty", PHX = "Mercury", POR = "Fire",
               SEA = "Storm", TOR = "Tempo", WSH = "Mystics")
NO_CHALLENGES <- "WSH"
synthetic_pbp <- function(seasons) {
  teams <- NICKNAMES[setdiff(names(NICKNAMES), NO_CHALLENGES)]
  rows <- expand.grid(nick = unname(teams), k = seq_len(6), stringsAsFactors = FALSE)
  rows$text <- sprintf("%s coach's challenge: %s", rows$nick, ifelse(rows$k <= 2, "call overturned", "call stands"))
  rows$season <- rep_len(as.integer(seasons), nrow(rows))
  filler <- data.frame(nick = "", k = 0L, text = "SYNTHETIC made two point shot", season = as.integer(seasons))
  rbind(rows, filler)[, c("season", "text")]
}

# ---- 1. cache file missing --------------------------------------------------------
root <- make_project(); writeLines(PUBLISHED, out_path(root))
before <- unname(tools::md5sum(out_path(root)))
r1 <- run_builder(root)
check(r1$status != 0L, "CC-01 with no play-by-play cache the builder stops",
      paste(utils::tail(r1$out, 2), collapse = " | "))
check(identical(unname(tools::md5sum(out_path(root))), before),
      "CC-02 and the coaching file already published is unchanged")
check(any(grepl("coaching_metrics.json", r1$out, fixed = TRUE) & grepl("kept", r1$out, fixed = TRUE)),
      "CC-03 and it says the published file was kept, and why", paste(utils::tail(r1$out, 2), collapse = " | "))
check(!file.exists(file.path(root, "cache", "coaching_metrics.rds")), "CC-04 and no coaching cache is written either")

# ---- 2. cache lacks a finished season ----------------------------------------------
saveRDS(synthetic_pbp(ALL_SEASONS[-1]), file.path(root, "cache", "wnba_espn_pbp_cache.rds"))
r2 <- run_builder(root)
check(r2$status != 0L && identical(unname(tools::md5sum(out_path(root))), before),
      "CC-10 a cache lacking a finished season also stops the builder and keeps the published file",
      paste(utils::tail(r2$out, 2), collapse = " | "))
check(any(grepl(as.character(ALL_SEASONS[1]), r2$out, fixed = TRUE) & grepl("kept", r2$out, fixed = TRUE)),
      "CC-11 and the message names the missing season")

# ---- 3. complete cache, one team with no challenges -------------------------------
saveRDS(synthetic_pbp(ALL_SEASONS), file.path(root, "cache", "wnba_espn_pbp_cache.rds"))
r3 <- run_builder(root)
check(r3$status == 0L, "CC-20 with a complete cache the builder runs", paste(utils::tail(r3$out, 3), collapse = " | "))
raw <- if (file.exists(out_path(root))) paste(readLines(out_path(root), warn = FALSE), collapse = "\n") else "[]"
teams <- tryCatch(jsonlite::fromJSON(raw, simplifyVector = FALSE), error = function(e) list())
by_team <- stats::setNames(teams, vapply(teams, function(t) if (is.null(t$teamAbbr)) "" else t$teamAbbr, character(1)))
none <- by_team[[NO_CHALLENGES]]; some <- by_team[["ATL"]]
check(length(teams) == length(NICKNAMES) && !is.null(none) && !is.null(some), "CC-21 every team is in the file")
check(identical(as.integer(none$metrics$challengeAttempts), 0L), "CC-22 the team with no challenges has 0 attempts")
check(is.null(none$metrics$challengeSuccessRate), "CC-23 and no challenge rate (null), not a filled-in number",
      paste(format(none$metrics$challengeSuccessRate), collapse = ""))
check(is.null(none$radarPercentiles$inGameWpa), "CC-24 and no in-game percentile")
check(is.null(none$metrics$coachImpactRating), "CC-25 and no Coach Impact Rating")
check(is.numeric(some$metrics$challengeSuccessRate) && isTRUE(all.equal(some$metrics$challengeSuccessRate, 2 / 6, tolerance = 0.002)) &&
        identical(as.integer(some$metrics$challengeAttempts), 6L),
      "CC-26 a team with challenges keeps its counted rate and attempts")
check(is.numeric(some$radarPercentiles$inGameWpa) && is.numeric(some$metrics$coachImpactRating),
      "CC-27 and its in-game percentile and rating")
check(all(vapply(c('"NA"', "NaN"), function(bad) regexpr(bad, raw, fixed = TRUE) < 0, logical(1))), "CC-28 the file holds no \"NA\" text and no NaN")
rated <- Filter(function(t) !is.null(t$radarPercentiles$inGameWpa), teams)
pcts <- vapply(rated, function(t) as.numeric(t$radarPercentiles$inGameWpa), numeric(1))
check(length(rated) == length(NICKNAMES) - 1L && all(pcts >= 1 & pcts <= 99),
      "CC-29 the in-game percentile is ranked among the teams that have data only")

# ---- the builder's own text ---------------------------------------------------------
src <- readLines("build_coaching_dataset.R", warn = FALSE)
code <- src[!grepl("^\\s*#", src)]
check(!any(grepl("challenge_success\\s*(=|,)\\s*(coalesce\\(challenge_success,\\s*)?0?\\.4", code)) &&
        !any(grepl("coalesce\\(challenge_success", code)),
      "CC-30 the builder has no typed-in challenge rate")

unlink(root, recursive = TRUE)
cat(sprintf("\n%d checks, %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
