# Added checks after review of PR NBA_analytics#573 (issue #569). Reads saved study objects only;
# re-scores nothing (the holdout was scored once and is not re-run).
#  1. How the box score's game_date_time parses, and whether the stricter version's tip-off times were right.
#     Recomputes the "listed Out before tip" count with explicitly parsed UTC times, beside the original.
#  2. Share of team-games with an absent regular, per season (the write-up's per-season range).
# Usage (repo root): Rscript tools/absence_forecast_review_checks.R
# Writes docs/research/absence_forecast_review_checks.json
suppressPackageStartupMessages(library(jsonlite))
OWN    <- Sys.getenv("ABS_CACHE", "cache/absence")
SHARED <- Sys.getenv("ABS_SHARED_CACHE", file.path("..", "..", "cache"))
INJ    <- Sys.getenv("ABS_INJURY", file.path("data", "history", "injury_history.csv"))  # the study's INJ_PATH (changed 2026-12-19; the 2026-12-18 run read the primary checkout's copy)
OUT    <- file.path("docs", "research", "absence_forecast_review_checks.json")

h <- readRDS(file.path(OWN, "holdout_objects.rds"))
absc <- h$absc
bx <- readRDS(file.path(SHARED, "nba_player_box_2027.rds"))
raw <- bx$game_date_time
cat("class:", class(raw), "| tzone attr:", paste(attr(raw, "tzone"), collapse = ","), "\n")
print(head(unique(raw), 5))

# Parse explicitly. Character ISO strings ending in Z are UTC; POSIXct values are already instants.
to_utc <- function(x) {
  if (inherits(x, "POSIXct")) return(as.POSIXct(format(x, tz = "UTC"), tz = "UTC"))
  x <- sub("Z$", "", as.character(x))
  as.POSIXct(x, tz = "UTC", tryFormats = c("%Y-%m-%dT%H:%M:%OS", "%Y-%m-%dT%H:%M", "%Y-%m-%d %H:%M:%OS", "%Y-%m-%d %H:%M"))
}
u <- to_utc(raw)
tip_new <- tapply(as.numeric(u), as.character(bx$game_id), min)
absc$tip_new <- as.POSIXct(tip_new[absc$game_id], origin = "1970-01-01", tz = "UTC")

inj <- read.csv(INJ, stringsAsFactors = FALSE)
inj$saved <- as.POSIXct(inj$saved_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
cv <- absc[absc$covered, ]
cv$listed_out_new <- mapply(function(p, d, t) any(as.character(inj$player_id) == p & inj$report_date == format(d) &
                                                   inj$status == "Out" & inj$saved < t), cv$player, cv$game_date, cv$tip_new)
cv$listed_out_any_time <- mapply(function(p, d) any(as.character(inj$player_id) == p & inj$report_date == format(d) &
                                                    inj$status == "Out"), cv$player, cv$game_date)
shift_h <- as.numeric(difftime(cv$tip_new, cv$tip, units = "hours"))
tips <- unique(data.frame(game_id = cv$game_id, game_date = format(cv$game_date),
                          tip_original_ny = format(cv$tip, "%Y-%m-%d %H:%M %Z", tz = "America/New_York"),
                          tip_parsed_ny = format(cv$tip_new, "%Y-%m-%d %H:%M %Z", tz = "America/New_York"),
                          stringsAsFactors = FALSE))
print(tips)
strict <- list(
  game_date_time_class = class(raw), game_date_time_examples = head(unique(as.character(raw)), 5),
  covered_game_dates = sort(unique(format(cv$game_date))), covered_games = length(unique(cv$game_id)),
  absent_regulars = nrow(cv),
  listed_out_before_tip_original = sum(cv$listed_out), listed_out_before_tip_reparsed = sum(cv$listed_out_new),
  listed_out_at_any_save_that_date = sum(cv$listed_out_any_time),
  weight_absent = round(sum(cv$weight), 4), weight_listed_out_original = round(sum(cv$weight[cv$listed_out]), 4),
  weight_listed_out_reparsed = round(sum(cv$weight[cv$listed_out_new]), 4),
  tip_shift_hours_reparsed_minus_original = round(range(shift_h, na.rm = TRUE), 2),
  rows_changed = sum(cv$listed_out != cv$listed_out_new), tips = tips)

# per-season share of team-games with an absent regular (regular season), from the saved game tables
fo <- readRDS(file.path(OWN, "fit_objects.rds"))
G <- rbind(fo$g[, c("season", "season_type", "miss_home", "miss_away")], h$g[, c("season", "season_type", "miss_home", "miss_away")],
           h$gc[, c("season", "season_type", "miss_home", "miss_away")])
G <- G[G$season_type == 2L, ]
per <- do.call(rbind, lapply(split(G, G$season), function(x)
  data.frame(season = x$season[1], team_games = 2L * nrow(x), with_absent = sum(x$miss_home > 0) + sum(x$miss_away > 0))))
if (!is.null(per)) { per$share <- round(per$with_absent / per$team_games, 3); print(per) }
write_json(list(issue = 569L, label = "added check after review; nothing re-scored", strict = strict,
                per_season_absence = per), OUT, auto_unbox = TRUE, digits = 4, pretty = TRUE, na = "null")
cat("wrote", OUT, "\n")
