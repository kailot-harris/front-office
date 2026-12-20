# ==============================================================================
# tools/home_components_handcheck.R - draw the hand-check samples for the
# home components study (NBA_analytics#568, review round 3). Research only.
#
# The event rules in R/home_components.R were fixed before this sample was drawn
# and are not changed by it.
#
# 1. Event sample: a seeded HC_HAND_N play rows per season group among rows the
#    rules count as an event (three, two, free throw, turnover, offensive
#    rebound, personal foul), regulation, games the study kept.
# 2. Near-miss sample: a seeded HC_HAND_N missed field-goal attempts from
#    HC_NEAR_LO to below HC_NEAR_HI feet with no points_attempted, where only the
#    text and the 22-foot distance rule decide two or three.
# 3. Automated distance-rule check: made field goals (score_value says two or
#    three) classified as if missed, by text or distance only, per group.
#
# Writes the play text ONLY to the workspace held-data folder (HC_HELD); the repo
# gets game id + play id references and the automated counts.
#
# Usage: Rscript tools/home_components_handcheck.R
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
source("R/home_components.R")

SEED <- 568L
HAND_N <- as.integer(Sys.getenv("HC_HAND_N", "30"))
NEAR_LO <- as.numeric(Sys.getenv("HC_NEAR_LO", "20"))
NEAR_HI <- as.numeric(Sys.getenv("HC_NEAR_HI", "24"))
PRIMARY <- Sys.getenv("HC_PRIMARY", file.path("..", "..", "NBA Analytics"))
PBP_DIR <- Sys.getenv("HC_PBP_DIR", file.path(PRIMARY, ".nba-worktrees", "fourth-quarter-556", "cache", "q4"))
SHARED <- Sys.getenv("HC_SHARED_CACHE", file.path(PRIMARY, "cache"))
HELD <- Sys.getenv("HC_HELD", file.path("..", "..", "audit", "held-data", "nba-568-handcheck"))
OUT <- file.path("docs", "research")
OWN <- file.path("cache", "hc")
R0 <- fromJSON(file.path(OUT, "home_components_study_results.json"), simplifyVector = TRUE)
INPUT_MD5 <- fromJSON(file.path(OUT, "home_components_inputs.json"), simplifyVector = TRUE)$pbp_md5
dir.create(HELD, recursive = TRUE, showWarnings = FALSE)

seasons_done <- as.integer(R0$settings$seasons_completed)
CURRENT <- as.integer(R0$settings$in_progress)
GROUPS <- list(
  "2006-07 to 2013-14" = seasons_done[seasons_done <= 2014L],
  "2017-18 to 2023-24" = seasons_done[seasons_done >= 2018L & seasons_done <= 2024L],
  "2024-25 and 2025-26" = as.integer(R0$settings$late_seasons),
  "2026-27 (in progress)" = CURRENT)
pbp_path <- function(s) if (s %in% c(2026L, 2027L)) file.path(SHARED, sprintf("nba_pbp_%d.rds", s)) else
  file.path(PBP_DIR, sprintf("pbp_%d.rds", s))

rows_for <- function(s) {
  p <- pbp_path(s)
  md5 <- unname(tools::md5sum(p))
  if (s != CURRENT && !identical(INPUT_MD5[[as.character(s)]], md5)) stop(s, ": input md5 differs from the recorded one")
  cache_f <- file.path(OWN, sprintf("season_%d.rds", s))
  if (s != CURRENT && !file.exists(cache_f)) stop("run tools/home_components_study.R first: ", cache_f)
  keep <- if (s != CURRENT) readRDS(cache_f)$G$game_id else NULL
  d <- as.data.frame(readRDS(p))
  for (cl in setdiff(c("shot_distance", "points_attempted"), names(d))) d[[cl]] <- NA_real_
  d$game_id <- as.character(d$game_id)
  if (!is.null(keep)) d <- d[d$game_id %in% keep, ]
  if (is.null(keep) && "season_type" %in% names(d)) d <- d[as.integer(d$season_type) == 2L, ]
  d$type_text <- as.character(d$type_text); d$type_text[is.na(d$type_text)] <- ""
  d <- d[!is.na(d$period_number) & as.integer(d$period_number) <= 4L, ]
  d <- d[!duplicated(d[, c("game_id", "id")]), ]
  f <- hc_classify(d$type_text, d$text, d$shooting_play, d$scoring_play, d$score_value, d$shot_distance,
                   d$athlete_id_1, d$points_attempted)
  data.frame(season = s, game_id = d$game_id, play_id = as.character(d$id), type_text = d$type_text,
             text = as.character(d$text), score_value = suppressWarnings(as.numeric(d$score_value)),
             made = d$scoring_play %in% TRUE, shooting = d$shooting_play %in% TRUE,
             shot_distance = suppressWarnings(as.numeric(d$shot_distance)),
             points_attempted = suppressWarnings(as.numeric(d$points_attempted)),
             f[, c(HC_COUNTS, "three_text")], stringsAsFactors = FALSE)
}

flag_label <- function(x) {
  lab <- ifelse(x$fg3a, ifelse(x$fg3m, "three made", "three missed"),
         ifelse(x$fg2a, ifelse(x$fg2m, "two made", "two missed"),
         ifelse(x$fta, ifelse(x$ftm, "free throw made", "free throw missed"), "")))
  extra <- paste0(ifelse(x$tov, "turnover;", ""), ifelse(x$orb, "offensive rebound;", ""), ifelse(x$pf, "personal foul;", ""))
  trimws(paste(lab, sub(";$", "", extra)))
}

set.seed(SEED)
event <- list(); near <- list(); auto <- list()
for (g in names(GROUPS)) {
  message("group ", g)
  X <- do.call(rbind, lapply(GROUPS[[g]], rows_for))
  ev <- X[X$fg3a | X$fg2a | X$fta | X$tov | X$orb | X$pf, ]
  e <- ev[sort(sample.int(nrow(ev), HAND_N)), ]
  e$group <- g; e$rule_says <- flag_label(e); e$events_in_group <- nrow(ev)
  event[[g]] <- e
  nm <- X[X$shooting & !X$made & !X$fta & is.na(X$points_attempted) & !X$three_text &
            !is.na(X$shot_distance) & X$shot_distance >= NEAR_LO & X$shot_distance < NEAR_HI, ]
  if (nrow(nm)) {
    n <- nm[sort(sample.int(nrow(nm), min(HAND_N, nrow(nm)))), ]
    n$group <- g; n$rule_says <- flag_label(n); n$pool_in_group <- nrow(nm)
    near[[g]] <- n
  }
  # automated: made field goals, truth from score_value, rule applied as if missed (text or >= 22 ft)
  m <- X[X$shooting & X$made & !X$fta & !is.na(X$score_value) & X$score_value %in% c(2, 3), ]
  pred3 <- m$three_text | (!is.na(m$shot_distance) & m$shot_distance >= 22)
  band <- !is.na(m$shot_distance) & m$shot_distance >= NEAR_LO & m$shot_distance < NEAR_HI
  auto[[g]] <- list(group = g, made_fg = nrow(m), with_distance = sum(!is.na(m$shot_distance)),
                    rule_three_but_two = sum(pred3 & m$score_value == 2), rule_three = sum(pred3),
                    rule_two_but_three = sum(!pred3 & m$score_value == 3), true_three = sum(m$score_value == 3),
                    band_rule_three_but_two = sum(band & pred3 & m$score_value == 2), band_rule_three = sum(band & pred3),
                    band_rule_two_but_three = sum(band & !pred3 & m$score_value == 3), band_true_three = sum(band & m$score_value == 3),
                    three_without_text = sum(m$score_value == 3 & !m$three_text),
                    # the distance rule alone (no "three point" text), tested on made shots
                    dist_only_called_three = sum(!m$three_text & !is.na(m$shot_distance) & m$shot_distance >= 22),
                    dist_only_called_three_was_two = sum(!m$three_text & !is.na(m$shot_distance) & m$shot_distance >= 22 & m$score_value == 2),
                    dist_only_called_two_was_three = sum(!m$three_text & !is.na(m$shot_distance) & m$shot_distance < 22 & m$score_value == 3),
                    dist_only_called_two = sum(!m$three_text & !is.na(m$shot_distance) & m$shot_distance < 22),
                    # missed attempts the rule counts as threes although the text says "two point"
                    missed_rule_three = sum(X$fg3a & !X$fg3m),
                    missed_rule_three_text_two_point = sum(X$fg3a & !X$fg3m & grepl("two point", X$text, ignore.case = TRUE)),
                    missed_rule_three_distance_only = sum(X$fg3a & !X$fg3m & !X$three_text & is.na(X$points_attempted)))
}
E <- do.call(rbind, event); N <- do.call(rbind, near)
keep_cols <- c("group", "season", "game_id", "play_id", "rule_says")
write.csv(E[, c(keep_cols, "type_text", "text", "shot_distance")], file.path(HELD, "event_pack.csv"), row.names = FALSE)
write.csv(N[, c(keep_cols, "type_text", "text", "shot_distance")], file.path(HELD, "near_miss_pack.csv"), row.names = FALSE)
SAMPLE <- rbind(cbind(E[, keep_cols], sample = "event"), cbind(N[, keep_cols], sample = "near_miss"))
write.csv(SAMPLE, file.path(OUT, "home_components_handcheck_sample.csv"), row.names = FALSE)
pools <- list(event = lapply(event, function(e) e$events_in_group[1]), near_miss = lapply(near, function(n) n$pool_in_group[1]))
write(toJSON(list(settings = list(seed = SEED, n = HAND_N, near_lo_ft = NEAR_LO, near_hi_ft = NEAR_HI, groups = GROUPS),
                  pools = pools, automated_distance_rule = unname(auto)),
             auto_unbox = TRUE, digits = 6, pretty = TRUE), file.path(OUT, "home_components_handcheck_draw.json"))
message("event rows ", nrow(E), "; near-miss rows ", nrow(N), "; packs in ", HELD)
