# ==============================================================================
# tools/derive_standard_score_minimums.R - print the ranked (0.7) and early-read
# (0.5) sample minimums per stat, derived from the split-half study curves
# (kailot-harris/front-office#384; rule from front-office#344 section 1 and the
# later owner decision in section 8; curves from WNBA_analytics#267,
# docs/research/leader_reliability_study_results.json). Ported from
# NBA_analytics#455.
#
# Read only: prints two tables for the owner to review; writes no file.
#   1. every curve in the study file, with the derived minimums;
#   2. every Players-hub row of the inventory
#      (front-office docs/zscore-inventory/wnba.md, rows marked plain or
#      transformed), with its minimums from the matching curve, or
#      pending_335 when the study has no curve for it, or "projection" for
#      projected values (ranked with no split-half gate, owner decision
#      2026-12-09). No number is picked by hand.
# Both tables carry the owner's stricter choices from
# docs/research/clutch_defense_reliability_owner_decisions.json.
#
# Minimums are the study grid n, in units per half; the season minimum equals
# that per-half n (owner decision 2026-12-09), not 2n.
#
# Usage: Rscript tools/derive_standard_score_minimums.R [--json]
#   --json  print the Players-hub table as JSON instead of text tables
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tools") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

suppressPackageStartupMessages(library(jsonlite))
options(width = 200)
source(file.path(REPO_ROOT, "R", "standard_scores.R"))
source(file.path(REPO_ROOT, "R", "clutch_defense_standard_scores.R"))

study_path <- file.path(REPO_ROOT, "docs", "research", "leader_reliability_study_results.json")
if (!file.exists(study_path)) stop("study file not found: ", study_path)
study <- fromJSON(study_path, simplifyVector = FALSE)
cd_study_path <- file.path(REPO_ROOT, "docs", "research", CD_SS_STUDY_FILE)
if (!file.exists(cd_study_path)) stop("study file not found: ", cd_study_path)
decisions_path <- file.path(REPO_ROOT, "docs", "research", CD_SS_DECISIONS_FILE)
if (!file.exists(decisions_path)) stop("owner decisions file not found: ", decisions_path)
mins <- cd_ss_reliability(study, fromJSON(cd_study_path, simplifyVector = FALSE),
                          fromJSON(decisions_path, simplifyVector = FALSE))$minimums

# Players-hub rows of the WNBA inventory marked plain or transformed, in the
# inventory's order. `curve` names the study curve the stat is ranked on (the
# leader card key), NA when the study has none, "projection" for projections.
inventory <- data.frame(
  id = c("W-017", "W-018", "W-019", "W-020",
         sprintf("W-%03d", 24:44),
         "W-050", "W-051", "W-052", "W-054", "W-055", "W-056", "W-057", "W-059"),
  stat = c("proj_pts", "proj_reb", "proj_ast", "proj_pra",
           "pts", "fg3m", "usg_pct", "fg_pct", "fg3_pct", "ft_pct", "efg_pct",
           "ts_pct", "ast", "ast_pct", "tov", "tov_pct", "reb", "oreb", "orb_pct",
           "drb_pct", "stl", "blk", "orapm", "drapm", "total_rapm",
           "clutchFgPct", "clutchPpp", "clutchPoints", "dRapm", "rimDfgDelta",
           "rimDeterrenceIndex", "versatilityScore", "zone_fg_pct"),
  z_type = c(rep("sqrt", 4),
             "sqrt", "sqrt", "logit", "logit", "logit", "logit", "plain",
             "plain", "sqrt", "logit", "sqrt", "logit", "sqrt", "sqrt", "logit",
             "logit", "sqrt", "sqrt", "plain", "plain", "plain",
             "logit", "plain", "sqrt", "plain", "plain",
             "normal_score", "normal_score", "logit"),
  inventory_unit = c(rep("games", 4),
                     "games", "games", "minutes", "FGA", "3PA", "FTA", "minutes",
                     "minutes", "games", "minutes", "games", "minutes", "games",
                     "games", "minutes", "minutes", "games", "games",
                     rep("possessions per side", 3),
                     "clutch FGA", "clutch scoring plays", "clutch FGA",
                     "possessions per side", "rim shots defended",
                     "rim shots defended", "matchup possessions", "zone FGA"),
  stringsAsFactors = FALSE)
inventory$curve <- ifelse(grepl("^proj_", inventory$stat), "projection",
                   ifelse(inventory$stat %in% mins$key, inventory$stat, NA_character_))
# dRapm on the Defense tab comes from the pooled 2019-2026 fit
# (build_defense_dataset.R, cache/rapm_ratings.rds) and has its own curve in the
# clutch and defensive study; the drapm curve is the current-season leader fit.
inventory$note <- ifelse(inventory$stat == "dRapm",
                         "pooled fit, own curve; the drapm curve is per season",
                  ifelse(inventory$curve %in% "projection",
                         "projection: ranked, no split-half gate", ""))

fmt_min <- function(v) ifelse(is.na(v), "never", format(v, big.mark = ",", trim = TRUE))
hub <- do.call(rbind, lapply(seq_len(nrow(inventory)), function(i) {
  r <- inventory[i, ]
  if (identical(r$curve, "projection")) {
    unit <- r$inventory_unit; ranked <- "projection"; early <- "projection"; max_r <- NA_real_
  } else if (is.na(r$curve)) {
    unit <- r$inventory_unit; ranked <- "pending_335"; early <- "pending_335"; max_r <- NA_real_
  } else {
    m <- mins[mins$key == r$curve, ]
    unit <- m$unit; ranked <- fmt_min(m$ranked_minimum); early <- fmt_min(m$early_read_minimum)
    max_r <- round(m$max_split_half_r, 2)
  }
  data.frame(id = r$id, stat = r$stat, z_type = r$z_type, unit = unit,
             ranked = ranked, early_read = early, max_split_half_r = max_r,
             note = r$note, stringsAsFactors = FALSE)
}))

if ("--json" %in% commandArgs(trailingOnly = TRUE)) {
  cat(toJSON(hub, dataframe = "rows", na = "null", digits = NA, pretty = TRUE), "\n")
} else {
  cat("1. Study curves (", basename(study_path), ")\n\n", sep = "")
  show <- mins[, c("key", "source", "unit", "ranked_minimum", "early_read_minimum",
                   "max_split_half_r", "grid_max", "matches_published")]
  show$max_split_half_r <- round(show$max_split_half_r, 3)
  print(show, row.names = FALSE)
  cat(sprintf("\n%d curve(s); %d match the study's own crossing points.\n",
              nrow(mins), sum(mins$matches_published)))
  cat("NA: the curve never reaches that bar within the grid.\n\n")
  cat("2. Players-hub rows of docs/zscore-inventory/wnba.md (plain or transformed)\n\n")
  print(hub, row.names = FALSE)
  cat(sprintf(paste0("\n%d row(s): %d from a study curve, %d pending_335, %d projection.\n",
                     "Minimums are grid n in units per half; the season minimum equals that n.\n"),
              nrow(hub), sum(!hub$ranked %in% c("pending_335", "projection")),
              sum(hub$ranked == "pending_335"), sum(hub$ranked == "projection")))
}
