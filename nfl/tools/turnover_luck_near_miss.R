# ==============================================================================
# tools/turnover_luck_near_miss.R - plays whose text names a turnover event but whose fields do not
# (NFL_analytics#527). Added after the study ran; it changes no figure of it. Draws 30 plays from 1999
# to 2025 and 30 from 2026 (seed 527) for the hand-check of missed events. The text goes only to
# TLS_EXPORT_DIR, never into a tracked file.
#   TLS_DATA_DIR=<data folder> TLS_EXPORT_DIR=<scratch folder> Rscript tools/turnover_luck_near_miss.R
# ==============================================================================
data_dir <- Sys.getenv("TLS_DATA_DIR"); out_dir <- Sys.getenv("TLS_EXPORT_DIR")
if (!nzchar(data_dir) || !nzchar(out_dir)) stop("set TLS_DATA_DIR and TLS_EXPORT_DIR")
near <- function(p) {
  p <- as.data.frame(p); p <- p[p$season_type == "REG" & !is.na(p$desc), ]
  k <- grepl("INTERCEPTED|FUMBLES|MUFFS", p$desc) & !(p$interception %in% 1) & !(p$fumble %in% 1)
  p[k, c("game_id", "play_id", "season", "play_type", "posteam", "desc")]
}
old <- do.call(rbind, lapply(1999:2025, function(y) near(readRDS(file.path(data_dir, "pbp", sprintf("play_by_play_%d.rds", y))))))
new <- near(readRDS(file.path(data_dir, "nfl_pbp_2026.rds"))); new <- new[new$season == 2026, ]
set.seed(527)
draw <- function(d) { d <- d[order(d$game_id, d$play_id), ]; d[sort(sample.int(nrow(d), min(30, nrow(d)))), ] }
write.csv(rbind(draw(old), draw(new)), file.path(out_dir, "near_miss_sample.csv"), row.names = FALSE)
group <- function(d) table(ifelse(grepl("REVERSED|reversed", d$desc), "reversed", ifelse(d$play_type %in% "no_play" | grepl("No Play", d$desc), "no play", "other")))
cat("1999-2025:", nrow(old), "\n"); print(group(old)); cat("2026:", nrow(new), "\n"); print(group(new))

# Muffed kicks: the source calls one a fumble only sometimes. Counts by outcome, saved for the write-up.
muffs <- function(p) {
  p <- as.data.frame(p); p <- p[p$season_type == "REG" & grepl("MUFFS", p$desc), ]
  p <- p[!grepl("REVERSED|No Play", p$desc, ignore.case = TRUE), ]
  data.frame(season = p$season[1], muffs = nrow(p), called_fumble = sum(p$fumble %in% 1), called_and_lost = sum(p$fumble %in% 1 & p$fumble_lost %in% 1),
             not_called = sum(!p$fumble %in% 1), not_called_capital_recovered = sum(!p$fumble %in% 1 & grepl("RECOVERED by", p$desc, fixed = TRUE)))
}
new_all <- as.data.frame(readRDS(file.path(data_dir, "nfl_pbp_2026.rds")))
m <- do.call(rbind, c(lapply(1999:2025, function(y) muffs(readRDS(file.path(data_dir, "pbp", sprintf("play_by_play_%d.rds", y))))), list(muffs(new_all[new_all$season == 2026, ]))))
write.csv(m, "docs/research/turnover_luck_muffs.csv", row.names = FALSE)
rest_of <- function(d) d[!grepl("REVERSED|No Play|MUFFS", d$desc, ignore.case = TRUE) & !d$play_type %in% "no_play", ]
g <- function(d, name) data.frame(seasons = name, plays = nrow(d), reversed = group(d)[["reversed"]], no_play = group(d)[["no play"]], other = group(d)[["other"]], muffs = sum(grepl("MUFFS", d$desc) & !grepl("REVERSED|No Play", d$desc, ignore.case = TRUE)), rest = nrow(rest_of(d)))
write.csv(rbind(g(old, "1999-2025"), g(new, "2026")), "docs/research/turnover_luck_near_miss_counts.csv", row.names = FALSE)
print(colSums(m[m$season < 2026, -1])); print(m[m$season == 2026, ])
rest <- rest_of(old)
write.csv(rest, file.path(out_dir, "near_miss_rest.csv"), row.names = FALSE); cat("neither reversed, no play nor muff:", nrow(rest), "\n"); print(table(rest$season))
