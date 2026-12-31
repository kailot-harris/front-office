# Part 1 of docs/research/nov17_forecast_split_rules.md. Read-only on its inputs; prints no scores.
suppressPackageStartupMessages(library(dplyr))
P <- Sys.getenv("FO_ROOT"); stopifnot(nzchar(P)); C <- file.path(P, "NBA Analytics/cache")
rules <- jsonlite::fromJSON("docs/research/nov17_forecast_split_rules.json")
now <- tools::md5sum(file.path(P, rules$data_files$file))
if (any(is.na(now)) || any(now != rules$data_files$md5)) stop("a listed input is missing or changed")
key <- function(d) paste(as.Date(d$game_date), d$home_team, d$away_team)
L <- readRDS(file.path(C, "prediction_accuracy_log.rds"))
x <- L %>% filter(season == 2027, log_source == "LOGGED_PREGAME", target_home_win %in% c("Win", "Loss"))
s <- as.data.frame(readRDS(file.path(C, "matchups_schedule_2027.rds")))
tip <- as.POSIXct(sub("Z$", "", s$start_date), format = "%Y-%m-%dT%H:%M", tz = "UTC")
s$game_date <- as.Date(s$game_date); s$home_team <- s$home_short_display_name; s$away_team <- s$away_short_display_name
i <- match(key(x), key(s))
cat("rows", nrow(x), " joined to schedule by date+teams:", sum(!is.na(i)), " duplicate keys:", sum(duplicated(key(x))), "\n")
if (anyNA(i)) print(head(x[is.na(i), c("game_date", "home_team", "away_team")], 10))
x$espn_id <- as.character(s$game_id[i]); x$tip <- tip[i]
x$lead_h <- as.numeric(difftime(x$tip, x$prediction_timestamp, units = "hours"))
x$late <- x$prediction_timestamp >= as.POSIXct("2026-11-17 09:00", tz = "America/New_York")
x$batch <- format(x$prediction_timestamp, "%m-%d", tz = "America/New_York")
cat("not before start:", sum(x$lead_h <= 0, na.rm = TRUE), " smallest lead (h):", min(x$lead_h, na.rm = TRUE), "\n")
print(as.data.frame(x %>% group_by(late, batch) %>% summarise(n = n(), min_lead_h = round(min(lead_h, na.rm = TRUE), 1), .groups = "drop")))
b <- sort(list.files(C, "^prediction_accuracy_log\\.backup-.*rds$", full.names = TRUE))
bt <- as.POSIXct(sub(".*backup-(\\d{8}-\\d{6}).*", "\\1", b), format = "%Y%m%d-%H%M%S", tz = "America/New_York")
x$first_backup <- as.POSIXct(NA); x$changed <- FALSE
for (j in seq_along(b)) {
  d <- readRDS(b[j]); d <- d[!is.na(d$prediction_timestamp) & as.Date(d$game_date) >= as.Date("2026-10-15"), ]
  m <- match(key(x), key(d)); hit <- !is.na(m)
  x$first_backup[hit & is.na(x$first_backup)] <- bt[j]
  x$changed <- x$changed | (hit & abs(d$predicted_home_win_prob[m] - x$predicted_home_win_prob) > 5e-4 & !is.na(m))
}
cat("held in a backup:", sum(!is.na(x$first_backup)), " first backup before start:", sum(x$first_backup < x$tip, na.rm = TRUE),
    " probability ever differs:", sum(x$changed), "\n")
write.csv(x %>% transmute(espn_id, game_date, home_team, away_team, p = predicted_home_win_prob, y = as.integer(target_home_win == "Win"),
  stamp = format(prediction_timestamp, tz = "UTC"), tip = format(tip, tz = "UTC"), lead_h, late, batch, comp_schedule, margin = predicted_margin, sigma_game,
  backup_first = format(first_backup, tz = "UTC"), changed), "docs/research/nov17/games.csv", row.names = FALSE)
