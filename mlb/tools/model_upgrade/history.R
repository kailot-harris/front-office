# ==============================================================================
# tools/model_upgrade/history.R -- SB-8c (MLB-Analytics#226) history backfill
#
# Turns Retrosheet's parsed per-season CSVs (fetched by fetch_retrosheet.R into
# the git-ignored cache/model_upgrade/retrosheet/) into the same per-season
# tables the SB-8 API cache holds (schedule / pitching / batting), so the
# research code runs unchanged on 2012-2021. Player ids are mapped to MLBAM ids
# through the Chadwick Bureau register, so a pitcher's history chains across the
# 2021/2022 change of source. 2022-2026 keep the SB-8 API cache (the same 7,288
# games every earlier SB-8 result was measured on).
#
#   The information used here was obtained free of charge from and is
#   copyrighted by Retrosheet. Interested parties may contact Retrosheet at
#   "www.retrosheet.org".
#
# Register: Chadwick Bureau, https://github.com/chadwickbureau/register, Open
# Data Commons Attribution License.
#
# Research only. Base R.
# ==============================================================================

HS_RETRO_DIR <- file.path("cache", "model_upgrade", "retrosheet")
HS_REG_DIR   <- file.path("cache", "model_upgrade", "chadwick")
HS_OUT_DIR   <- file.path("cache", "model_upgrade", "hist")
HS_API_FIRST <- 2022L   # first season taken from the SB-8 API cache

# Retrosheet franchise code -> MLB Stats API team id.
HS_TEAM_ID <- c(ANA = 108L, ARI = 109L, ATL = 144L, BAL = 110L, BOS = 111L, CHA = 145L,
                CHN = 112L, CIN = 113L, CLE = 114L, COL = 115L, DET = 116L, HOU = 117L,
                KCA = 118L, LAN = 119L, MIA = 146L, FLO = 146L, MIL = 158L, MIN = 142L,
                NYA = 147L, NYN = 121L, OAK = 133L, ATH = 133L, PHI = 143L, PIT = 134L,
                SDN = 135L, SEA = 136L, SFN = 137L, SLN = 138L, TBA = 139L, TEX = 140L,
                TOR = 141L, WAS = 120L)
HS_GAME_TYPE <- c(regular = "R", wildcard = "F", divisionseries = "D", lcs = "L", worldseries = "W")

#' Chadwick register: one row per person with an MLBAM id.
hs_register <- function(dir = HS_REG_DIR) {
  cache <- file.path(HS_OUT_DIR, "register.rds")
  if (file.exists(cache)) return(readRDS(cache))
  fs <- list.files(dir, pattern = "^people-[0-9a-f]\\.csv$", full.names = TRUE)
  if (length(fs) != 16L) stop("Chadwick register incomplete in ", dir, "; run fetch_retrosheet.R")
  cols <- c("key_mlbam", "key_retro", "birth_year", "birth_month", "birth_day", "mlb_played_last")
  reg <- do.call(rbind, lapply(fs, function(f) {
    x <- utils::read.csv(f, colClasses = "character", na.strings = "")[cols]
    x[!is.na(x$key_mlbam) & !is.na(x$mlb_played_last) & as.integer(x$mlb_played_last) >= 2005L, ]
  }))
  out <- data.frame(mlbam = as.integer(reg$key_mlbam), retro = reg$key_retro,
                    birth = as.Date(sprintf("%s-%s-%s", reg$birth_year,
                                            ifelse(is.na(reg$birth_month), "7", reg$birth_month),
                                            ifelse(is.na(reg$birth_day), "1", reg$birth_day)),
                                    format = "%Y-%m-%d"),
                    stringsAsFactors = FALSE)
  dir.create(HS_OUT_DIR, recursive = TRUE, showWarnings = FALSE)
  saveRDS(out, cache)
  out
}

.hs_time24 <- function(t) {
  t <- toupper(trimws(t))
  ok <- grepl("^[0-9]{1,2}:[0-9]{2}(AM|PM)$", t)
  out <- rep("19:00", length(t))
  hm <- strsplit(sub("(AM|PM)$", "", t[ok]), ":")
  h <- as.integer(vapply(hm, `[`, "", 1)) %% 12L + ifelse(grepl("PM$", t[ok]), 12L, 0L)
  out[ok] <- sprintf("%02d:%s", h, vapply(hm, `[`, "", 2))
  out
}

#' Convert one Retrosheet season to the SB-8 table shapes.
hs_convert_retro <- function(season, reg = hs_register(), dir = HS_RETRO_DIR) {
  rd <- function(x) utils::read.csv(file.path(dir, season, sprintf("%d%s.csv", season, x)),
                                    colClasses = "character", na.strings = "")
  gi <- rd("gameinfo")
  gi <- gi[gi$gametype %in% names(HS_GAME_TYPE), , drop = FALSE]
  if (any(!c(gi$hometeam, gi$visteam) %in% names(HS_TEAM_ID))) stop("unmapped team code in ", season)
  date <- as.Date(gi$date, "%Y%m%d")
  start <- paste0(format(date), "T", .hs_time24(gi$starttime), ":00")
  ord <- order(date, start, as.integer(gi$number), gi$gid)
  gi <- gi[ord, ]; date <- date[ord]; start <- start[ord]
  pk <- season * 100000L + seq_len(nrow(gi))
  pk_of <- setNames(pk, gi$gid)
  sched <- data.frame(
    game_pk = pk, season = as.integer(season), game_type = unname(HS_GAME_TYPE[gi$gametype]),
    official_date = format(date), game_start = start, status = "Final",
    double_header = ifelse(gi$number == "0", "N", "Y"), game_number = pmax(1L, as.integer(gi$number)),
    home_team_id = unname(HS_TEAM_ID[gi$hometeam]), away_team_id = unname(HS_TEAM_ID[gi$visteam]),
    home_team = gi$hometeam, away_team = gi$visteam, home_team_name = gi$hometeam,
    away_team_name = gi$visteam, home_score = as.integer(gi$hruns), away_score = as.integer(gi$vruns),
    venue_id = NA_integer_, stringsAsFactors = FALSE)
  idmap <- setNames(reg$mlbam, reg$retro)
  map_id <- function(r) {
    m <- unname(idmap[r])
    if (any(is.na(m))) warning(sprintf("%d: %d appearances by %d unmapped players", season,
                                       sum(is.na(m)), length(unique(r[is.na(m)]))))
    m
  }
  num <- function(x) suppressWarnings(as.numeric(x))
  pt <- rd("pitching"); pt <- pt[pt$gid %in% gi$gid & pt$stattype == "value", ]
  pitching <- data.frame(
    game_pk = unname(pk_of[pt$gid]), side = ifelse(pt$vishome == "h", "home", "away"),
    team_id = unname(HS_TEAM_ID[pt$team]), pitcher_id = map_id(pt$id), appearance = as.integer(pt$p_seq),
    outs = num(pt$p_ipouts), k = num(pt$p_k), bb = num(pt$p_w), hbp = num(pt$p_hbp), h = num(pt$p_h),
    r = num(pt$p_r), er = num(pt$p_er), hr = num(pt$p_hr), bf = num(pt$p_bfp), pitches = NA_real_)
  pitching <- pitching[order(pitching$game_pk, pitching$side, pitching$appearance), ]
  bt <- rd("batting"); bt <- bt[bt$gid %in% gi$gid & bt$stattype == "value", ]
  batting <- data.frame(
    game_pk = unname(pk_of[bt$gid]), side = ifelse(bt$vishome == "h", "home", "away"),
    team_id = unname(HS_TEAM_ID[bt$team]), batter_id = map_id(bt$id),
    slot = ifelse(bt$b_seq == "1", as.integer(bt$b_lp), NA_integer_),
    pa = num(bt$b_pa), ab = num(bt$b_ab), h = num(bt$b_h), d2 = num(bt$b_d), d3 = num(bt$b_t),
    hr = num(bt$b_hr), bb = num(bt$b_w), hbp = num(bt$b_hbp), sf = num(bt$b_sf), so = num(bt$b_k))
  # Retrosheet repeats a batter who changes lineup slot; sum to one row per game.
  key <- paste(batting$game_pk, batting$side, batting$batter_id)
  first <- !duplicated(key)
  agg <- rowsum(as.matrix(batting[c("pa", "ab", "h", "d2", "d3", "hr", "bb", "hbp", "sf", "so")]),
                key, reorder = FALSE)
  bt1 <- batting[first, ]
  bt1[colnames(agg)] <- agg[key[first], ]
  st <- tapply(batting$slot, key, function(v) if (all(is.na(v))) NA_integer_ else min(v, na.rm = TRUE))
  bt1$slot <- as.integer(st[key[first]])
  rownames(bt1) <- NULL; rownames(pitching) <- NULL
  list(season = as.integer(season), schedule = sched, pitching = pitching, batting = bt1,
       source = "retrosheet")
}

#' One season's tables: Retrosheet (converted, cached) before HS_API_FIRST,
#' the SB-8 API cache from HS_API_FIRST on.
hs_load_season <- function(season, reg = NULL) {
  if (season >= HS_API_FIRST) {
    d <- mu_load_season(season); d$source <- "mlb_stats_api"; return(d)
  }
  f <- file.path(HS_OUT_DIR, sprintf("retro_%d.rds", season))
  if (file.exists(f)) return(readRDS(f))
  d <- hs_convert_retro(season, reg %||% hs_register())
  dir.create(HS_OUT_DIR, recursive = TRUE, showWarnings = FALSE)
  saveRDS(d, f)
  d
}
