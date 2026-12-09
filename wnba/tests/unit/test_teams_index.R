# ==============================================================================
# test_teams_index.R  (front-office#315, MT-4)
# tools/build_teams_index.R and the published web/public/data/teams_index.json:
# shape, one row per config.R WNBA_TEAMS franchise, abbreviations that match
# landing_digest.json / matchups_slates.json / ratings_history.csv, and its
# data-manifest entry and lifecycle. Offline: no cache/ reads (inline fixtures).
# Run: Rscript --vanilla tests/unit/test_teams_index.R
# ==============================================================================

local({
  a <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", a[grepl("^--file=", a)])
  root <- if (length(f) == 1 && file.exists(f)) dirname(dirname(dirname(normalizePath(f, winslash = "/")))) else getwd()
  while (!file.exists(file.path(root, "config.R")) && dirname(root) != root) root <- dirname(root)
  setwd(root)
})
suppressPackageStartupMessages(library(jsonlite))
source("logging_utils.R")
source("config.R")
source(file.path("tools", "build_teams_index.R"))

.fails <- 0L
check <- function(label, ok, detail = NULL) {
  ok <- isTRUE(ok)
  cat(sprintf("[%s] %s\n", if (ok) "PASS" else "FAIL", label))
  if (!ok) {
    .fails <<- .fails + 1L
    if (length(detail)) cat(paste0("       ", detail, collapse = "\n"), "\n")
  }
}

cat("\n-- 1. builder (pure) --\n")
p <- build_teams_index(WNBA_TEAMS, ti_espn_abbr_lookup(NULL), as.POSIXct("2026-12-09 12:00:00", tz = "UTC"))
check("generated_at is a UTC stamp", identical(p$generated_at, "2026-12-09T12:00:00Z"))
check("one row per WNBA_TEAMS franchise, same order",
      identical(vapply(p$teams, `[[`, "", "team"), names(WNBA_TEAMS)))
check("name is WNBA_TEAMS' full name",
      identical(vapply(p$teams, `[[`, "", "name"), unname(WNBA_TEAMS)))
check("short_name is the nickname (last word)",
      identical(ti_short_name(c("Las Vegas Aces", "Golden State Valkyries", "Portland Fire")),
                c("Aces", "Valkyries", "Fire")))
check("no espn_abbr without the roster cache",
      all(vapply(p$teams, function(r) is.null(r$espn_abbr), logical(1))))
ros <- data.frame(team_abbreviation = c("LV", "LV", "CON", "XX"),
                  team_name = c("Las Vegas Aces", "Las Vegas Aces", "Connecticut Sun", "Not A Team"),
                  stringsAsFactors = FALSE)
p2 <- build_teams_index(WNBA_TEAMS, ti_espn_abbr_lookup(ros))
by <- setNames(p2$teams, vapply(p2$teams, `[[`, "", "team"))
check("espn_abbr comes from the roster cache rows, by full name",
      identical(by$LV$espn_abbr, "LV") && identical(by$CON$espn_abbr, "CON") && is.null(by$ATL$espn_abbr))
check("a team the cache does not know adds no row", !"XX" %in% names(by) && length(p2$teams) == length(WNBA_TEAMS))
check("malformed roster rows give an empty lookup",
      length(ti_espn_abbr_lookup(data.frame(a = 1))) == 0L)
check("duplicate abbreviations are refused",
      inherits(tryCatch(build_teams_index(c(LV = "A", LV = "B")), error = function(e) e), "error"))

cat("\n-- 2. write + read back --\n")
tmp <- tempfile(fileext = ".json")
write_teams_index(p2, tmp)
back <- fromJSON(tmp, simplifyVector = FALSE)
check("round trip keeps the shape {generated_at, teams[]}",
      identical(sort(names(back)), c("generated_at", "teams")) && length(back$teams) == length(WNBA_TEAMS))
check("rows carry team, name, short_name (+ espn_abbr when known)",
      all(vapply(back$teams, function(r) all(c("team", "name", "short_name") %in% names(r)) &&
                   all(names(r) %in% c("team", "name", "short_name", "espn_abbr")), logical(1))))

cat("\n-- 3. published teams_index.json --\n")
pub_path <- file.path("web", "public", "data", "teams_index.json")
check("teams_index.json is published", file.exists(pub_path))
pub <- fromJSON(pub_path, simplifyVector = FALSE)
pub_teams <- vapply(pub$teams, `[[`, "", "team")
check(sprintf("lists every current team (%d) and nothing else", length(WNBA_TEAMS)),
      setequal(pub_teams, names(WNBA_TEAMS)) && !anyDuplicated(pub_teams), pub_teams)
check("names match config.R WNBA_TEAMS",
      identical(unname(WNBA_TEAMS[pub_teams]), vapply(pub$teams, `[[`, "", "name")))
check("generated_at is an ISO UTC stamp", grepl("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$", pub$generated_at, perl = TRUE))
check("expansion teams are listed (POR, TOR, GS)", all(c("POR", "TOR", "GS") %in% pub_teams))

cat("\n-- 4. abbreviations match the data that names teams --\n")
ld <- fromJSON(file.path("web", "public", "data", "landing_digest.json"), simplifyVector = FALSE)
ld_codes <- unique(c(
  unlist(lapply(c(ld$today, ld$yesterday), function(g) c(g$home, g$away))),
  unlist(lapply(ld$movers$windows, function(w) vapply(w$items, function(i) as.character(i$team), ""))))
)
check(sprintf("every landing_digest.json team code is in teams_index (%d codes in today/yesterday/movers)", length(ld_codes)),
      all(ld_codes %in% pub_teams), setdiff(ld_codes, pub_teams))
ms <- fromJSON(file.path("web", "public", "data", "matchups_slates.json"), simplifyVector = TRUE)
ms_codes <- unique(c(ms$matchups$home_team, ms$matchups$away_team))
check(sprintf("matchups_slates.json (the digest's game spine) uses exactly these codes (%d)", length(ms_codes)),
      length(ms_codes) > 0 && all(ms_codes %in% pub_teams), setdiff(ms_codes, pub_teams))
rh_path <- file.path("data", "history", "ratings_history.csv")
if (file.exists(rh_path)) {
  rh <- unique(read.csv(rh_path, stringsAsFactors = FALSE)$team)
  check(sprintf("ratings_history.csv (the digest's movers source) codes are in teams_index (%d)", length(rh)),
        all(rh %in% pub_teams), setdiff(rh, pub_teams))
}

cat("\n-- 5. manifest + lifecycle --\n")
man <- fromJSON(file.path("web", "public", "data", "data_manifest.json"), simplifyVector = FALSE)
ent <- Filter(function(e) identical(e$file, "teams_index.json"), man$datasets)
check("data_manifest.json lists teams_index.json once", length(ent) == 1L)
check("manifest entry is live with a description", length(ent) == 1L &&
        identical(ent[[1]]$lifecycle, "live") && nzchar(ent[[1]]$description %||% ""))
check("config.R: live all year, never a season file",
      identical(wnba_data_lifecycle("teams_index.json", registry = list(files = list()))[[1]]$lifecycle, "live") &&
        "teams_index.json" %in% basename(WEB_DATA_FILES_OFFSEASON) &&
        "teams_index.json" %in% basename(WEB_DATA_FILES) &&
        !"teams_index.json" %in% WEB_DATA_SEASON_FILES)

cat(sprintf("\n%s: %d failure(s)\n", if (.fails == 0L) "OK" else "FAILED", .fails))
quit(status = if (.fails == 0L) 0L else 1L, save = "no")
