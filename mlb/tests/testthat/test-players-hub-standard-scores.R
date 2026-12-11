# ==============================================================================
# test-players-hub-standard-scores.R - ZS-1 percentiles and z-scores on the
# Players hub (kailot-harris/front-office#385)
#
# Offline (no cache, no network):
#   1. leader cards: fields on every row, ranked only at the ranked minimum,
#      saves ranked among relievers only, one block, no internal key left over
#   2. the published player_leaders.json rebuilds to itself apart from the new
#      keys (what tools/attach_leader_standard_scores.R checks before writing)
#   3. projections: per-meaning keys for the row's own type only, peer groups
#      from the leader cards, rGS among starters only, groups under 10 null,
#      block basis projection; file writer keeps every existing byte
#   4. clutch: pending_335, null fields, strand rate only from inherited runners
#   5. spatial: pending_335, null fields in the summary and each arsenal pitch
#   6. the published files carry the fields and blocks
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate project root (no config.R).", call. = FALSE)
}

suppressPackageStartupMessages({
  library(testthat)
  library(jsonlite)
})

Sys.setenv(MLB_SKIP_STAGE_AUTORUN = "1")
ple <- new.env(parent = globalenv())
suppressMessages(sys.source("build_player_leaders.R", envir = ple))
Sys.unsetenv("MLB_SKIP_STAGE_AUTORUN")

ph <- new.env(parent = globalenv())
sys.source(file.path("R", "standard_scores.R"), envir = ph)
sys.source(file.path("R", "players_hub_standard_scores.R"), envir = ph)

tmp_file <- function(txt, ext = ".json") {
  f <- tempfile(fileext = ext)
  con <- file(f, "wb"); writeBin(charToRaw(enc2utf8(txt)), con); close(con)
  f
}
read_raw_text <- function(f) rawToChar(readBin(f, "raw", file.info(f)$size))

# ---- 1. Leader cards ---------------------------------------------------------

synthetic_cand <- function(n = 60, seed = 1) {
  set.seed(seed)
  data.frame(
    player_id = sprintf("%06d", seq_len(n)), player = paste("Player", seq_len(n)),
    team = "AAA", position = rep(c("SS", "CF", "C"), length.out = n),
    position_group = rep(c("IF", "OF", "C_DH"), length.out = n),
    value = round(runif(n, 0.1, 0.3), 4), sample = round(seq(40, 600, length.out = n)),
    team_games_played = 162L, stringsAsFactors = FALSE
  )
}

test_that("leader card scores are ranked only at the ranked minimum", {
  ss <- ple$pl_ss_minimums()
  skip_if(is.null(ss), "no reliability study file")
  cand <- synthetic_cand()
  cand$attempts <- cand$sample
  res <- ple$pl_standard_scores(ple$PL_STATS$k_pct, cand, ss)
  min_k <- ss$minimums$ranked_minimum[ss$minimums$key == "k_pct"]
  expect_equal(res$meta$status, "ranked")
  expect_equal(res$meta$sample_minimum, min_k)
  expect_true(res$meta$lower_is_better)
  expect_identical(res$meta$sample_unit, "pa")
  below <- cand$sample < min_k
  expect_true(all(is.na(as.matrix(res$scores[below, ]))))
  expect_true(all(!is.na(res$scores$percentile_league[!below])))
  expect_equal(res$meta$peer_groups$league, sum(!below))
  # percentiles: one decimal, inside (0, 100); z: two decimals
  p <- res$scores$percentile_league[!below]
  expect_true(all(p > 0 & p < 100))
  expect_equal(p, round(p, 1))
  expect_equal(res$scores$z_league[!below], round(res$scores$z_league[!below], 2))
})

test_that("a hidden stat publishes null for everyone; an early read too", {
  ss <- ple$pl_ss_minimums()
  skip_if(is.null(ss), "no reliability study file")
  cand <- synthetic_cand()
  avg <- ple$pl_standard_scores(ple$PL_STATS$avg, cand, ss)
  expect_identical(avg$meta$status, "hidden")
  expect_true(all(is.na(as.matrix(avg$scores))))
  hr <- ple$pl_standard_scores(ple$PL_STATS$hr, cand, ss)
  expect_identical(hr$meta$status, "early_read")
  expect_true(all(is.na(as.matrix(hr$scores))))
})

test_that("saves rank relievers only; groups under 10 publish null", {
  ss <- ple$pl_ss_minimums()
  skip_if(is.null(ss), "no reliability study file")
  n <- 40
  cand <- data.frame(player_id = as.character(seq_len(n)), position_group = c(rep("SP", 5), rep("RP", n - 5)),
                     value = c(rep(0, 5), seq_len(n - 5)), sample = 30, team_games_played = 162L,
                     stringsAsFactors = FALSE)
  res <- ple$pl_standard_scores(ple$PL_STATS$saves, cand, ss)
  expect_identical(names(res$meta$peer_groups$position), "RP")
  expect_true(all(is.na(res$scores$percentile_position[1:5])))
  expect_true(all(!is.na(res$scores$percentile_position[6:n])))
  # an IF group of 3 is under 10: position fields null, league fields kept
  cand2 <- synthetic_cand(33)
  cand2$position_group <- c(rep("IF", 3), rep("OF", 30))
  cand2$sample <- 1000
  res2 <- ple$pl_standard_scores(ple$PL_STATS$sb, cand2, ss)
  expect_true(all(is.na(res2$scores$percentile_position[1:3])))
  expect_true(all(!is.na(res2$scores$percentile_league[1:3])))
})

test_that("with no study file every card stat is pending_335 and null", {
  res <- ple$pl_standard_scores(ple$PL_STATS$k_pct, synthetic_cand(), NULL)
  expect_identical(res$meta$status, "pending_335")
  expect_true(all(is.na(as.matrix(res$scores))))
})

# ---- 2. Published leader file ------------------------------------------------

leaders_path <- file.path("web", "public", "data", "player_leaders.json")

strip_leader_keys <- function(d) {
  d$standard_scores <- NULL
  d$cards <- lapply(d$cards, function(cd) {
    cd$leaders <- lapply(cd$leaders, function(rows) lapply(rows, function(r) {
      r[c("key", ple$PL_SS_ROW_FIELDS)] <- NULL
      r
    }))
    cd
  })
  d
}

test_that("player_leaders.json rebuilds to itself apart from the new keys", {
  skip_if_not(file.exists(leaders_path))
  old <- fromJSON(leaders_path, simplifyVector = FALSE)
  tot <- ple$pl_read_totals(old)
  now <- as.POSIXct(old$generated_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  out <- ple$pl_build_payload(tot$batters, tot$pitchers, tot$team_games, tot$game_ids, tot$guts,
                              old$sources, now = now, season = as.integer(old$season))
  new_doc <- fromJSON(ple$pl_json_text(out), simplifyVector = FALSE)
  expect_identical(new_doc, old)
  expect_identical(strip_leader_keys(new_doc), strip_leader_keys(old))
  expect_false(any(vapply(out$cards, function(cd) "ss_meta" %in% names(cd), logical(1))))
})

test_that("published leader rows carry the key and the four fields", {
  skip_if_not(file.exists(leaders_path))
  d <- fromJSON(leaders_path, simplifyVector = FALSE)
  blk <- d$standard_scores
  expect_equal(blk$convention_version, 1L)
  expect_identical(blk$season, d$season)
  expect_setequal(names(blk$stats), vapply(d$cards, `[[`, "", "key"))
  for (cd in d$cards) {
    st <- blk$stats[[cd$key]]
    for (rows in cd$leaders) for (r in rows) {
      expect_identical(r$key, cd$key)
      expect_true(all(ple$PL_SS_ROW_FIELDS %in% names(r)))
      if (!identical(st$status, "ranked")) {
        expect_true(all(vapply(r[ple$PL_SS_ROW_FIELDS], is.null, logical(1))), info = cd$key)
      }
    }
  }
  expect_identical(names(blk$stats$saves$peer_groups$position), "RP")
})

# ---- 3. Projections ----------------------------------------------------------

proj_rows <- function() {
  bat <- data.frame(mlbam_id = as.character(1:36), player_type = "Batter", proj_workload = 500,
                    stat1_pooled = seq(0.28, 0.38, length.out = 36), stat2_pooled = seq(0.1, 0.25, length.out = 36),
                    stat3_val = seq(0.29, 0.4, length.out = 36), count1_val = 1:36, count2_val = 1:36,
                    count3_val = 36:1, k_pct_pooled = seq(15, 30, length.out = 36),
                    bb_pct_pooled = seq(5, 14, length.out = 36), stringsAsFactors = FALSE)
  pit <- data.frame(mlbam_id = as.character(101:130), player_type = "Pitcher",
                    proj_workload = rep(c(170, 60), each = 15),
                    stat1_pooled = seq(3, 5, length.out = 30), stat2_pooled = seq(3, 5.5, length.out = 30),
                    stat3_val = c(seq(40, 60, length.out = 15), rep(0, 15)), count1_val = 30:1 * 5,
                    count2_val = 1:30, count3_val = seq(7, 12, length.out = 30),
                    k_pct_pooled = seq(18, 32, length.out = 30), bb_pct_pooled = seq(6, 10, length.out = 30),
                    stringsAsFactors = FALSE)
  rbind(bat, pit)
}
proj_groups <- function() {
  data.frame(mlbam_id = c(as.character(1:36), as.character(101:130)),
             player_type = c(rep("Batter", 36), rep("Pitcher", 30)),
             position_group = c(rep(c("IF", "OF", "C_DH"), 12), rep("SP", 15), rep("RP", 15)),
             stringsAsFactors = FALSE)
}

test_that("leader-card peer groups: IF / OF / C_DH and SP / RP", {
  expect_identical(ph$phss_batter_group(c("SS", "1B", "CF", "RF", "C", "DH", "P", NA)),
                   c("IF", "IF", "OF", "OF", "C_DH", "C_DH", NA, NA))
  expect_identical(ph$phss_pitcher_group(c(10, 5, 0), c(20, 11, 0)), c("SP", "RP", NA))
})

test_that("projection scores: own type only, rGS among starters, block basis projection", {
  rows <- proj_rows()
  res <- ph$projection_standard_scores(rows, proj_groups(), "2026")
  bat <- rows$player_type == "Batter"
  expect_true(all(is.na(res$fields$proj_woba_percentile_league[!bat])))
  expect_true(all(!is.na(res$fields$proj_woba_percentile_league[bat])))
  expect_true(all(is.na(res$fields$proj_xfip_z_league[bat])))
  expect_equal(res$fields$proj_woba[bat], rows$stat1_pooled[bat])
  # the percentile follows the raw value, never flipped (convention 3.2); the
  # block's lower_is_better tells the display that low xFIP is good
  pit <- which(!bat)
  low <- pit[which.min(rows$stat1_pooled[pit])]
  expect_equal(res$fields$proj_xfip_percentile_league[low], min(res$fields$proj_xfip_percentile_league[pit]))
  expect_true(res$block$standard_scores$stats$proj_xfip$lower_is_better)
  # rGS ranks starters only
  sp <- pit[1:15]; rp <- pit[16:30]
  expect_true(all(!is.na(res$fields$proj_rgs_percentile_league[sp])))
  expect_true(all(is.na(res$fields$proj_rgs_percentile_league[rp])))
  expect_identical(names(res$block$standard_scores$stats$proj_rgs$peer_groups$position), "SP")
  for (st in res$block$standard_scores$stats) {
    expect_identical(st$status, "ranked")
    expect_identical(st$basis, "projection")
    expect_true(is.na(st$sample_minimum))
  }
  expect_identical(res$position_group, proj_groups()$position_group)
})

test_that("projection groups under 10 publish null position fields", {
  rows <- proj_rows()
  g <- proj_groups()
  g$position_group[g$player_type == "Batter"] <- c(rep("IF", 30), rep("OF", 3), rep("C_DH", 3))
  res <- ph$projection_standard_scores(rows, g, "2026")
  of <- which(rows$player_type == "Batter")[31:33]
  expect_true(all(is.na(res$fields$proj_woba_percentile_position[of])))
  expect_true(all(!is.na(res$fields$proj_woba_percentile_league[of])))
  # a player missing from the leader cards gets no position group or position fields
  g2 <- g[-1, ]
  res2 <- ph$projection_standard_scores(rows, g2, "2026")
  expect_true(is.na(res2$position_group[1]))
  expect_true(is.na(res2$fields$proj_woba_z_position[1]))
  expect_false(is.na(res2$fields$proj_woba_z_league[1]))
})

proj_json <- function(rows, eol = "\r\n") {
  txt <- as.character(toJSON(rows, pretty = TRUE, auto_unbox = TRUE, digits = NA))
  paste0(gsub("\n", eol, txt, fixed = TRUE), eol)
}
leaders_fixture <- function(g) {
  b <- g[g$player_type == "Batter", ]; p <- g[g$player_type == "Pitcher", ]
  pos <- c(IF = "SS", OF = "CF", C_DH = "C")[b$position_group]
  # season_totals are column lists, as build_player_leaders.R writes them
  list(season = "2026", season_totals = list(
    batters = list(player_id = b$mlbam_id, position = unname(pos)),
    pitchers = list(player_id = p$mlbam_id, gs = ifelse(p$position_group == "SP", 30, 0),
                    app = rep(30, nrow(p)))))
}

test_that("projection file writer adds keys in place and keeps every existing byte", {
  rows <- proj_rows()
  f <- tmp_file(proj_json(rows))
  lf <- tmp_file(as.character(toJSON(leaders_fixture(proj_groups()), auto_unbox = TRUE)))
  before <- read_raw_text(f)
  side <- sub("\\.json$", ".standard_scores.json", f)
  ph$attach_projection_standard_scores_file(f, lf)
  after <- read_raw_text(f)
  # removing the inserted lines gives back the original text
  sp_b <- strsplit(before, "\r\n", fixed = TRUE)[[1]]
  sp_a <- strsplit(after, "\r\n", fixed = TRUE)[[1]]
  new_keys <- unique(c(ph$phss_proj_new_keys("Batter"), ph$phss_proj_new_keys("Pitcher")))
  line_key <- sub("^    \"([^\"]+)\": .*$", "\\1", sp_a)
  kept <- sp_a[!(grepl("^    \"", sp_a) & line_key %in% new_keys)]
  expect_identical(sub(",$", "", kept), sub(",$", "", sp_b))
  expect_true(endsWith(after, "}\r\n]\r\n"))
  d <- fromJSON(after, simplifyVector = FALSE)
  expect_identical(d[[1]]$position_group, "IF")
  expect_false("proj_xfip" %in% names(d[[1]]))
  expect_true("proj_xfip_z_position" %in% names(d[[40]]))
  blk <- fromJSON(side, simplifyVector = FALSE)
  expect_equal(length(blk$standard_scores$stats), length(ph$PHSS_PROJ_STATS))
  # idempotent: a second run leaves the file alone
  ph$attach_projection_standard_scores_file(f, lf)
  expect_identical(read_raw_text(f), after)
})

test_that("projection file writer also handles the builder's object form", {
  rows <- proj_rows()
  txt <- as.character(toJSON(list(generated_at = "x", season = 2026L, players = rows),
                             pretty = TRUE, auto_unbox = TRUE, digits = NA))
  f <- tmp_file(txt)
  lf <- tmp_file(as.character(toJSON(leaders_fixture(proj_groups()), auto_unbox = TRUE)))
  ph$attach_projection_standard_scores_file(f, lf)
  d <- fromJSON(f, simplifyVector = FALSE)
  expect_identical(d$generated_at, "x")
  expect_true(all(vapply(d$players, function(r) "position_group" %in% names(r), logical(1))))
})

# ---- 4. Clutch -----------------------------------------------------------------

clutch_fixture <- function() {
  paste0('{\n  "generated_at": "x",\n  "clutchLeaderBatters": ["A", "B"],\n  "profiles": [\n',
         '    {\n      "playerType": "Batter",\n      "baseMetricVal": 0.4,\n      "clutchMetricVal": 0.45,\n',
         '      "deltaClutch": 0.05,\n      "clutchScore": 1.2,\n      "rispSplit": {\n        "pa": 100,\n',
         '        "avg": 0.3,\n        "obp": 0.4,\n        "slg": 0.5,\n        "wOBA": 0.4,\n        "ops": 0.9\n      }\n    },\n',
         '    {\n      "playerType": "Pitcher",\n      "baseMetricVal": 0.3,\n      "clutchMetricVal": 0.28,\n',
         '      "deltaClutch": -0.02,\n      "firemanStats": {\n        "inheritedRunners": 0,\n        "strandRatePct": 75,\n',
         '        "firemanIndex": 10\n      }\n    },\n',
         '    {\n      "playerType": "Pitcher",\n      "baseMetricVal": 0.3,\n      "clutchMetricVal": 0.28,\n',
         '      "deltaClutch": -0.02,\n      "firemanStats": {\n        "inheritedRunners": 8,\n        "strandRatePct": 75,\n',
         '        "firemanIndex": 10\n      }\n    }\n  ]\n}\n')
}

test_that("clutch: pending_335, null fields, one stat per meaning, strand rate from inherited runners", {
  f <- tmp_file(clutch_fixture())
  old <- fromJSON(f, simplifyVector = FALSE)
  ph$attach_clutch_standard_scores_file(f, "2026")
  d <- fromJSON(f, simplifyVector = FALSE)
  st <- d$standard_scores$stats
  expect_true(all(vapply(st, function(s) identical(s$status, "pending_335"), logical(1))))
  expect_true(st$baseWobaAgainst$lower_is_better)
  expect_false(st$baseWoba$lower_is_better)
  expect_identical(names(st$firemanStatsStrandRatePct$peer_groups$position), "RP")
  for (bad in c("clutchScore", "firemanIndex", "shutdowns", "meltdowns", "wpaTotal")) {
    expect_false(bad %in% names(st))
  }
  b <- d$profiles[[1]]; p0 <- d$profiles[[2]]; p8 <- d$profiles[[3]]
  expect_true("baseWobaPercentileLeague" %in% names(b))
  expect_true(is.null(b$baseWobaPercentileLeague))
  expect_false("baseWobaAgainstZLeague" %in% names(b))
  expect_true("rispSplitObpZPosition" %in% names(b))
  expect_false("firemanStatsStrandRatePctZLeague" %in% names(p0))
  expect_true("firemanStatsStrandRatePctZLeague" %in% names(p8))
  strip <- function(x) {
    if (!is.list(x)) return(x)
    if (!is.null(names(x))) x <- x[!grepl("(Percentile|Z)(League|Position)$", names(x)) & names(x) != "standard_scores"]
    lapply(x, strip)
  }
  expect_identical(strip(d), old)
  # the inline array stays inline
  expect_true(grepl('"clutchLeaderBatters": ["A", "B"],', read_raw_text(f), fixed = TRUE))
})

# ---- 5. Spatial ----------------------------------------------------------------

test_that("spatial: null fields in the summary and each arsenal pitch, block last", {
  bat <- tmp_file('{"player_id":"B_1","player_type":"Batter","batted_balls":[{"x":-0.5,"ev":100}],"batter_summary":{"total_balls":1,"avg_ev":100,"hard_hit_pct":100,"pull_pct":0}}')
  pit <- tmp_file('{"player_id":"P_1","player_type":"Pitcher","pitches":[],"pitcher_summary":{"total_pitches":2,"avg_velo":95,"whiff_pct":50,"arsenal":[{"pitch_type":"FF","pitch_name":"4-Seam Fastball","avg_velo":95,"whiff_pct":50},{"pitch_type":"SL","pitch_name":"Slider","avg_velo":85,"whiff_pct":40}]}}')
  for (f in c(bat, pit)) expect_true(ph$attach_spatial_standard_scores_file(f, "2026"))
  b <- fromJSON(bat, simplifyVector = FALSE)
  expect_true(is.null(b$batter_summary$avg_ev_percentile_league))
  expect_true("hard_hit_pct_z_position" %in% names(b$batter_summary))
  expect_false("pull_pct_z_league" %in% names(b$batter_summary))
  expect_identical(tail(names(b), 1), "standard_scores")
  expect_equal(b$batter_summary$avg_ev, 100)
  p <- fromJSON(pit, simplifyVector = FALSE)
  expect_true(all(vapply(p$pitcher_summary$arsenal, function(a) "avg_hb_percentile_position" %in% names(a), logical(1))))
  expect_identical(p$pitcher_summary$arsenal[[2]]$pitch_name, "Slider")
  st <- p$standard_scores$stats
  expect_true(all(c("avg_velo", "whiff_pct", "avg_hb", "avg_ivb") %in% names(st)))
  expect_true(all(vapply(st, function(s) identical(s$status, "pending_335"), logical(1))))
  # second run is a no-op
  before <- read_raw_text(pit)
  expect_false(ph$attach_spatial_standard_scores_file(pit, "2026"))
  expect_identical(read_raw_text(pit), before)
  # the existing text is a prefix-preserving edit: -0.5 stays as written
  expect_true(grepl('"x":-0.5', read_raw_text(bat), fixed = TRUE))
})

# ---- 6. Published files --------------------------------------------------------

test_that("published projections carry leader-card groups and a sidecar block", {
  pf <- file.path("web", "public", "data", "projections_season_players.json")
  sf <- file.path("web", "public", "data", "projections_season_players.standard_scores.json")
  skip_if_not(file.exists(pf) && file.exists(sf) && file.exists(leaders_path))
  rows <- fromJSON(pf, simplifyVector = FALSE)
  g <- ph$phss_group_map(fromJSON(leaders_path, simplifyVector = FALSE))
  for (r in rows[seq(1, length(rows), by = 25)]) {
    expect_identical(r$position_group %||% NA_character_,
                     ph$phss_lookup_group(r$mlbam_id, r$player_type, g), info = r$mlbam_id)
    for (k in c("primary_zscore", "secondary_zscore", "counting_zscore", "composite_zscore", "is_outlier")) {
      expect_true(k %in% names(r), info = k)
    }
  }
  blk <- fromJSON(sf, simplifyVector = FALSE)$standard_scores
  expect_identical(blk$season, "2026")
  expect_setequal(names(blk$stats), names(ph$PHSS_PROJ_STATS))
})
