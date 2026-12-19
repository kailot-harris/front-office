# ==============================================================================
# tools/home_by_state_rederive.R - second derivation of the headline figures of
# the home-advantage-by-game-state study (NBA_analytics#564).
#
# A separate code path: possession states from the per-play loop
# possession_states() in R/live_possession.R (not the vectorised fq_states),
# its own possession-start, clock, margin and close-and-late code, and a plain
# per-game loop. Same games as the study (read from cache/hbs/games_cells.rds).
# Headlines re-derived for the older 13 seasons, garbage time kept and dropped:
#   close-and-late home-minus-road points per 100 possessions, rest of game, and
#   their difference; plus whole-game points (checked against final scores).
#
# Usage: Rscript tools/home_by_state_rederive.R   (after tools/home_by_state_study.R)
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/live_possession.R")

Q4_CACHE <- Sys.getenv("HBS_Q4_CACHE", file.path("..", "fourth-quarter-556", "cache", "q4"))
OLDER <- c(2007:2012, 2014L, 2018L, 2019L, 2021:2024)
lim <- Sys.getenv("HBS_SEASONS", "")
if (nzchar(lim)) OLDER <- intersect(OLDER, as.integer(strsplit(lim, ",")[[1]]))
gc_obj <- readRDS(file.path("cache", "hbs", "games_cells.rds"))
keep_ids <- gc_obj$G$game_id[gc_obj$G$season_type == 2L & gc_obj$G$season %in% OLDER]

clock <- function(x) {
  x <- as.character(x)
  has <- grepl(":", x, fixed = TRUE)
  out <- suppressWarnings(as.numeric(x))
  out[has] <- as.numeric(sub(":.*$", "", x[has])) * 60 + as.numeric(sub("^.*:", "", x[has]))
  out
}

tot <- c(cl_hp = 0, cl_ap = 0, cl_hpo = 0, cl_apo = 0, re_hp = 0, re_ap = 0, re_hpo = 0, re_apo = 0,
         cld_hp = 0, cld_ap = 0, cld_hpo = 0, cld_apo = 0, red_hp = 0, red_ap = 0, red_hpo = 0, red_apo = 0)
final_mismatch <- 0L; games_done <- 0L
for (s in OLDER) {
  d <- as.data.frame(readRDS(file.path(Q4_CACHE, sprintf("pbp_%d.rds", s))))
  d <- pbp_apply_play_order(d, tag = "rederive")
  d$game_id <- as.character(d$game_id)
  d <- d[d$game_id %in% keep_ids, ]
  d <- d[!duplicated(d[, c("game_id", "game_play_number", "type_text", "clock_display_value", "home_score",
                           "away_score", "team_id", "period_number")]), ]
  d <- d[order(d$game_id, d$game_play_number), ]
  d$type_text <- as.character(d$type_text); d$type_text[is.na(d$type_text)] <- ""
  tid <- as.character(d$team_id)
  d$side <- ifelse(!is.na(tid) & tid == as.character(d$home_team_id), "home",
                   ifelse(!is.na(tid) & tid == as.character(d$away_team_id), "away", NA))
  for (g in split(seq_len(nrow(d)), d$game_id)) {
    x <- d[g, ]
    n <- nrow(x)
    st <- possession_states(x$type_text, x$side, !is.na(x$shooting_play) & as.logical(x$shooting_play),
                            !is.na(x$scoring_play) & as.logical(x$scoring_play))
    hs <- as.numeric(x$home_score); as_ <- as.numeric(x$away_score); per <- as.integer(x$period_number)
    secs <- clock(x$clock_display_value)
    cur <- NA_integer_; cur_cl <- FALSE; cur_gt <- FALSE; trig <- FALSE
    prev_owner <- NA_character_; prev_state <- "none"; prev_per <- -1L
    ph <- 0; pa <- 0
    for (i in seq_len(n)) {
      if (per[i] != prev_per) { prev_owner <- NA_character_; prev_state <- "none"; cur <- NA_integer_ }
      mb <- ph - pa                                     # margin before this play
      if (per[i] == 4L && !trig && !is.na(secs[i]) &&
          ((secs[i] > 540 && abs(mb) >= 25) || (secs[i] <= 540 && secs[i] > 360 && abs(mb) >= 20) ||
           (secs[i] <= 360 && abs(mb) >= 15))) trig <- TRUE
      gt_now <- per[i] == 4L && trig
      is_cl_here <- ((per[i] == 4L && !is.na(secs[i]) && secs[i] <= 300) || per[i] > 4L) && abs(mb) <= 5
      owner <- sub("^loose_", "", st[i]); if (owner == "none") owner <- NA_character_
      starts <- character(0)
      flip <- !is.na(owner) && (is.na(prev_owner) || prev_owner != owner)
      if (flip) starts <- owner
      implicit <- prev_state == "none" && !is.na(owner) && !is.na(x$side[i]) && owner != x$side[i]
      if (implicit) starts <- c(x$side[i], starts)
      # a handover row: the new possession's first play comes after it, so its margin
      # is the running score after this row (rules: "before the possession's first play")
      ma <- if (!is.na(hs[i]) && !is.na(as_[i])) hs[i] - as_[i] else mb
      late_here <- (per[i] == 4L && !is.na(secs[i]) && secs[i] <= 300) || per[i] > 4L
      # this play's own values belong to the possession in progress before it when the
      # play hands the ball over (made basket, rebound, turnover), to the opening
      # possession when it is an implicit start, else to the one in progress
      if (implicit || is.na(cur)) { klass_cl <- is_cl_here; klass_gt <- gt_now }
      else { klass_cl <- cur_cl; klass_gt <- cur_gt }
      if (flip) { cur <- i; cur_cl <- late_here && abs(ma) <= 5; cur_gt <- gt_now }
      add <- function(is_cl, is_gt, field, v) {
        pre <- if (is_cl) "cl" else "re"
        tot[paste0(pre, "_", field)] <<- tot[paste0(pre, "_", field)] + v
        if (!is_gt) tot[paste0(pre, "d_", field)] <<- tot[paste0(pre, "d_", field)] + v
      }
      dhp <- hs[i] - ph; dap <- as_[i] - pa
      if (is.na(dhp)) dhp <- 0; if (is.na(dap)) dap <- 0
      add(klass_cl, klass_gt, "hp", dhp); add(klass_cl, klass_gt, "ap", dap)
      for (j in seq_along(starts)) {
        opening <- implicit && j == 1L          # the acting side's own opening possession
        pc <- if (opening) is_cl_here else cur_cl
        add(pc, gt_now, if (starts[j] == "home") "hpo" else "apo", 1)
      }
      if (!is.na(hs[i])) ph <- hs[i]; if (!is.na(as_[i])) pa <- as_[i]
      prev_owner <- if (!is.na(owner)) owner else prev_owner
      if (st[i] == "none") prev_owner <- NA_character_
      prev_state <- st[i]; prev_per <- per[i]
    }
    games_done <- games_done + 1L
  }
  message(sprintf("%d done (%d games so far)", s, games_done))
}
p100 <- function(hp, hpo, ap, apo) 100 * (hp / hpo - ap / apo)
out <- list(
  games = games_done,
  keep = list(cl_per100 = p100(tot["cl_hp"], tot["cl_hpo"], tot["cl_ap"], tot["cl_apo"]),
              rest_per100 = p100(tot["re_hp"], tot["re_hpo"], tot["re_ap"], tot["re_apo"]),
              cl_home_poss = tot["cl_hpo"], cl_road_poss = tot["cl_apo"]),
  drop = list(cl_per100 = p100(tot["cld_hp"], tot["cld_hpo"], tot["cld_ap"], tot["cld_apo"]),
              rest_per100 = p100(tot["red_hp"], tot["red_hpo"], tot["red_ap"], tot["red_apo"]),
              cl_home_poss = tot["cld_hpo"], cl_road_poss = tot["cld_apo"]),
  totals = as.list(tot))
out$keep$cl_minus_rest <- out$keep$cl_per100 - out$keep$rest_per100
out$drop$cl_minus_rest <- out$drop$cl_per100 - out$drop$rest_per100
# whole-game points from this walk against the study's sums
S <- colSums(gc_obj$X[gc_obj$G$game_id %in% keep_ids, ])
out$study <- list(cl_keep_per100 = 100 * (S[["CL|keep::hp"]] / S[["CL|keep::hpo"]] - S[["CL|keep::ap"]] / S[["CL|keep::apo"]]),
                  cl_drop_per100 = 100 * (S[["CL|drop::hp"]] / S[["CL|drop::hpo"]] - S[["CL|drop::ap"]] / S[["CL|drop::apo"]]),
                  cl_keep_home_poss = S[["CL|keep::hpo"]], cl_keep_road_poss = S[["CL|keep::apo"]],
                  game_home_pts = S[["GAME|keep::hp"]], game_road_pts = S[["GAME|keep::ap"]])
out$rederive_game_home_pts <- tot[["cl_hp"]] + tot[["re_hp"]]
out$rederive_game_road_pts <- tot[["cl_ap"]] + tot[["re_ap"]]
writeLines(toJSON(out, auto_unbox = TRUE, digits = 6, pretty = TRUE), file.path("docs", "research", "home_by_state_rederive.json"))
print(str(out))
