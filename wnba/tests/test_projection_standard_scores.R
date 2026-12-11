# ==============================================================================
# tests/test_projection_standard_scores.R - ZS-1 fields on the projection table
# (front-office#384; ported from NBA_analytics#457)
#
# Offline, fixtures only (no cache, no network, no simulation). Checks
# R/projection_standard_scores.R and tools/attach_projection_standard_scores.R:
#   1. proj_pra = proj_pts + proj_reb + proj_ast, 1 dp
#   2. 16 new fields; percentile and z match the ZS-1 helpers (sqrt z) over
#      every row (league) and the row's position group
#   3. a position group under 10 -> null for that group only
#   4. existing columns keep their values and order; proj_pra sits after
#      proj_ast and the score fields before is_outlier
#   5. the block: 4 stats, basis projection, status ranked, no minimum or
#      split-half agreement, sample unit projected games, z_type sqrt
#   6. the step is idempotent; a bad season label stops
#   7. the tool rewrites a published file with additions only and writes the
#      sidecar as {"standard_scores": {...}} with nulls
#
# Usage: Rscript tests/test_projection_standard_scores.R
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)

failures <- 0L; passes <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) { passes <<- passes + 1L; cat(sprintf("  PASS  %s\n", label)) }
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

source(file.path(REPO_ROOT, "R", "standard_scores.R"))
source(file.path(REPO_ROOT, "R", "projection_standard_scores.R"))

# Fixture: 15 guards, 12 forwards, 3 centres (C is under the group minimum).
set.seed(384)
n <- 30L
fx <- data.frame(
  player_id = as.character(1000 + seq_len(n)),
  player_name = paste("Player", seq_len(n)),
  team = rep(c("NY", "LV", "MIN"), length.out = n),
  position = c(rep("G", 15), rep("F", 12), rep("C", 3)),
  proj_games = round(runif(n, 25, 44), 1),
  proj_pts = round(runif(n, 4, 30), 1),
  proj_reb = round(runif(n, 1, 12), 1),
  proj_ast = round(runif(n, 0.5, 9), 1),
  proj_pts_total = round(runif(n, 200, 2000), 1),
  pts_zscore = round(rnorm(n), 2),
  pra_zscore = round(rnorm(n), 2),
  is_outlier = rep(c(TRUE, FALSE, FALSE), length.out = n),
  stringsAsFactors = FALSE)

res <- attach_projection_standard_scores(fx, "2026")
pl <- res$players
new_keys <- projection_ss_new_keys()

cat("1. proj_pra\n")
ok("proj_pra is the 1 dp sum", isTRUE(all.equal(pl$proj_pra,
   round(fx$proj_pts + fx$proj_reb + fx$proj_ast, 1))))
ok("proj_pra has at most 1 dp", all(abs(pl$proj_pra * 10 - round(pl$proj_pra * 10)) < 1e-9))

cat("2. new fields match the helpers\n")
ok("17 new keys", length(new_keys) == 17L && all(new_keys %in% names(pl)))
ok("no other key added", setequal(setdiff(names(pl), names(fx)), new_keys))
sqrt_z <- function(x) round((sqrt(x) - mean(sqrt(x))) / sd(sqrt(x)), 2)
for (key in PROJ_SS_STATS) {
  x <- pl[[key]]
  ok(sprintf("%s league percentile = mid-rank over all rows", key),
     isTRUE(all.equal(pl[[paste0(key, "_percentile_league")]], percentile_midrank(x))))
  ok(sprintf("%s league z = sqrt z over all rows", key),
     isTRUE(all.equal(pl[[paste0(key, "_z_league")]], sqrt_z(x))))
  for (p in c("G", "F")) {
    m <- pl$position == p
    ok(sprintf("%s %s position percentile and z", key, p),
       isTRUE(all.equal(pl[[paste0(key, "_percentile_position")]][m], percentile_midrank(x[m]))) &&
       isTRUE(all.equal(pl[[paste0(key, "_z_position")]][m], sqrt_z(x[m]))))
  }
}
ok("league percentile strictly inside (0, 100)",
   all(pl$proj_pts_percentile_league > 0 & pl$proj_pts_percentile_league < 100))
ok("higher projection -> higher percentile (not flipped)",
   pl$proj_pts_percentile_league[which.max(pl$proj_pts)] == max(pl$proj_pts_percentile_league))

cat("3. small position group -> null\n")
cm <- pl$position == "C"
ok("C position fields are NA", all(is.na(pl$proj_pts_percentile_position[cm])) &&
   all(is.na(pl$proj_pra_z_position[cm])))
ok("C league fields are present", all(!is.na(pl$proj_pts_percentile_league[cm])))
odd <- fx; odd$position[1] <- "PG"
r_odd <- attach_projection_standard_scores(odd, "2026")$players
ok("unknown position: league only, position null",
   !is.na(r_odd$proj_pts_z_league[1]) && is.na(r_odd$proj_pts_z_position[1]))

cat("4. existing columns unchanged\n")
ok("every existing value identical", identical(pl[names(fx)], fx[names(fx)]))
ok("existing column order kept", identical(names(pl)[names(pl) %in% names(fx)], names(fx)))
ok("proj_pra right after proj_ast", match("proj_pra", names(pl)) == match("proj_ast", names(pl)) + 1L)
ok("is_outlier stays last", tail(names(pl), 1) == "is_outlier")
ok("score fields right before is_outlier",
   identical(names(pl)[(ncol(pl) - 16L):(ncol(pl) - 1L)], new_keys[-1]))
ok("legacy z-scores untouched", identical(pl$pts_zscore, fx$pts_zscore) &&
   identical(pl$pra_zscore, fx$pra_zscore) && identical(pl$is_outlier, fx$is_outlier))

cat("5. standard_scores block\n")
blk <- res$block$standard_scores
ok("block header", blk$convention_version == 1L && blk$season == "2026" &&
   blk$outlier_abs_z == 2)
ok("four stats in order", identical(names(blk$stats), PROJ_SS_STATS))
for (key in PROJ_SS_STATS) {
  s <- blk$stats[[key]]
  ok(sprintf("%s meta", key),
     s$basis == "projection" && s$status == "ranked" && s$z_type == "sqrt" &&
     identical(s$lower_is_better, FALSE) && s$sample_unit == "projected games" &&
     is.na(s$sample_minimum) && is.na(s$split_half_agreement))
  ok(sprintf("%s peer groups", key),
     s$peer_groups$league == n && s$peer_groups$position$G == 15L &&
     s$peer_groups$position$F == 12L && s$peer_groups$position$C == 0L)
}

cat("6. idempotent; bad season\n")
again <- attach_projection_standard_scores(pl, "2026")
ok("second run gives the same table", identical(again$players, pl))
ok("season 2026-27 is refused (WNBA labels are one year)",
   inherits(tryCatch(attach_projection_standard_scores(fx, "2026-27"), error = identity), "error"))
ok("projection_season_label(2026)", projection_season_label(2026) == "2026")
ok("missing position column is refused",
   inherits(tryCatch(attach_projection_standard_scores(fx[, names(fx) != "position"], "2026"),
                     error = identity), "error"))

cat("7. tool on a published file\n")
td <- file.path(tempdir(), "proj_ss_tool")
dir.create(td, showWarnings = FALSE, recursive = TRUE)
pj <- file.path(td, "projections_season_players.json")
write_json(fx, pj, pretty = TRUE, auto_unbox = TRUE, na = "null")
write_json(list(season = 2026L), file.path(td, "projections_models_metadata.json"),
           pretty = TRUE, auto_unbox = TRUE)
before <- readLines(pj)
rc <- system2(file.path(R.home("bin"), "Rscript"),
              c(shQuote(file.path(REPO_ROOT, "tools", "attach_projection_standard_scores.R")),
                shQuote(td)), stdout = FALSE, stderr = FALSE)
ok("tool exits 0", rc == 0L)
after <- readLines(pj)
# Additions only: the old lines appear in order inside the new file.
pos <- 0L; in_order <- TRUE
for (l in before) {
  hit <- which(after[(pos + 1L):length(after)] == l)
  if (!length(hit)) { in_order <- FALSE; break }
  pos <- pos + hit[1]
}
ok("rewritten file only gains lines", in_order && length(after) == length(before) + n * 17L)
back <- fromJSON(pj)
ok("rewritten file equals the attach step", isTRUE(all.equal(back, pl, check.attributes = FALSE)))
side_txt <- paste(readLines(file.path(td, "projections_season_players.standard_scores.json")), collapse = "\n")
side <- fromJSON(side_txt, simplifyVector = FALSE)
ok("sidecar holds only standard_scores", identical(names(side), "standard_scores"))
ok("sidecar season and stats", side$standard_scores$season == "2026" &&
   identical(names(side$standard_scores$stats), PROJ_SS_STATS))
ok("sidecar writes nulls", grepl('"sample_minimum": null', side_txt, fixed = TRUE) &&
   grepl('"split_half_agreement": null', side_txt, fixed = TRUE))
ok("published nulls for the small group", grepl('"proj_pts_z_position": null', paste(after, collapse = "\n"), fixed = TRUE))

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
