# ==============================================================================
# tests/test_teams_index_export.R (front-office#313, MT-2)
#
#   1. build_teams_index() turns the crosswalk plus NBA_TEAM_FULL_NAMES into the
#      decided shape (team, name, short_name, espn_abbr; top-level generated_at
#      taken from the crosswalk), sorted, 30 teams.
#   2. It fails on a missing full name, an unknown team or a duplicate team.
#   3. Wiring: WEB_DATA_FILES member, manifest spec/description, pipeline stage;
#      the committed teams_index.json matches a fresh build.
#
# Usage: Rscript tests/test_teams_index_export.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
checks   <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
fails <- function(expr) inherits(tryCatch({ force(expr); NULL }, error = function(e) e), "error")

Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
ti_env <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "tools", "export_teams_index.R"), envir = ti_env)
cfg <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "config.R"), envir = cfg)

cw_path <- file.path(REPO_ROOT, "web", "public", "data", "team_crosswalk.json")
cw <- jsonlite::fromJSON(cw_path, simplifyVector = FALSE)

# ---- 1. shape -----------------------------------------------------------------
idx <- ti_env$build_teams_index(cw, cfg$NBA_TEAM_FULL_NAMES)
codes <- vapply(idx$teams, `[[`, character(1), "team")
ok("30 teams, team_count 30", length(idx$teams) == 30L && idx$team_count == 30L)
ok("teams are config.R ROTATION_ALL_TEAMS, once each, sorted",
   identical(codes, sort(cfg$ROTATION_ALL_TEAMS)))
ok("every row has exactly team, name, short_name, espn_abbr",
   all(vapply(idx$teams, function(t) identical(names(t), c("team", "name", "short_name", "espn_abbr")), logical(1))))
ok("generated_at is the crosswalk's stamp", identical(idx$generated_at, cw$generated_at))
bos <- idx$teams[[which(codes == "BOS")]]
ok("BOS row is Boston Celtics / Celtics / BOS",
   identical(bos$name, "Boston Celtics") && identical(bos$short_name, "Celtics") && identical(bos$espn_abbr, "BOS"))
gsw <- idx$teams[[which(codes == "GSW")]]
ok("espn_abbr comes from the crosswalk (GSW -> GS)", identical(gsw$espn_abbr, "GS"))
ok("NBA_TEAM_FULL_NAMES covers exactly the crosswalk teams",
   setequal(names(cfg$NBA_TEAM_FULL_NAMES), cfg$NBA_TEAM_CROSSWALK$team))

# ---- 2. failures --------------------------------------------------------------
fn <- cfg$NBA_TEAM_FULL_NAMES
ok("fails when a full name is missing", fails(ti_env$build_teams_index(cw, fn[names(fn) != "BOS"])))
ok("fails on a full name for an unknown team", fails(ti_env$build_teams_index(cw, c(fn, XXX = "Nowhere"))))
cw_dup <- cw; cw_dup$teams <- c(cw$teams, cw$teams[1])
ok("fails on a duplicate crosswalk team", fails(ti_env$build_teams_index(cw_dup, fn)))
cw_nostamp <- cw; cw_nostamp$generated_at <- NULL
ok("fails without a crosswalk generated_at", fails(ti_env$build_teams_index(cw_nostamp, fn)))

# ---- 3. wiring + committed file -------------------------------------------------
ok("WEB_JSON_TEAMS_INDEX is a WEB_DATA_FILES member",
   identical(basename(cfg$WEB_JSON_TEAMS_INDEX), "teams_index.json") && cfg$WEB_JSON_TEAMS_INDEX %in% cfg$WEB_DATA_FILES)
dm_env <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "tools", "write_data_manifest.R"), envir = dm_env)
ok("manifest spec names export_teams_index.R and has a description",
   identical(dm_env$DM_SPEC[["teams_index.json"]]$builder, "export_teams_index.R") &&
     is.character(dm_env$DM_DESCRIPTIONS[["teams_index.json"]]))
pipe <- readLines(file.path(REPO_ROOT, "run_full_pipeline.R"), warn = FALSE)
ok("run_full_pipeline.R runs tools/export_teams_index.R after export_live_params.R",
   any(grepl('run_stage\\("tools/export_teams_index.R"', pipe)) &&
     which(grepl('run_stage\\("tools/export_teams_index.R"', pipe))[1] >
       which(grepl('run_stage\\("tools/export_live_params.R"', pipe))[1])
committed <- jsonlite::fromJSON(file.path(REPO_ROOT, "web", "public", "data", "teams_index.json"), simplifyVector = FALSE)
ok("committed teams_index.json matches a fresh build", identical(committed, idx))

cat(sprintf("\n%d/%d checks passed\n", checks - failures, checks))
if (failures > 0L) quit(status = 1L)
