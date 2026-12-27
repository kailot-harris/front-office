# ==============================================================================
# tests/test_shot_quality_point_value.R
#
# A miss has score_value 0, so shot_quality_engine.R works out its point value from
# the shot's location. A corner three is about 22 ft from the hoop, so distance alone
# calls a missed one a two. Checked on small hand-built shots (no cache, no fetch):
#   1. prepare_fga(): values and corner flags for makes and misses
#   2. build_xfg_baseline(): missed corner threes count against the corner-three rate
#   3. the Momentum Board's shot_game_profile(), which reuses both functions
#
# Usage: Rscript tests/test_shot_quality_point_value.R
# ==============================================================================

suppressPackageStartupMessages(library(dplyr))

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

# Evaluate only the named top-level definitions; sourcing the engine would fetch.
definitions <- function(file, names, env = new.env(parent = globalenv())) {
  for (e in parse(file.path(REPO_ROOT, file))) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) && is.name(e[[2]]) &&
        as.character(e[[2]]) %in% names) eval(e, env)
  }
  env
}
sq <- definitions("shot_quality_engine.R",
                  c("ESPN_ABBR_FIXUPS", "NON_TEAM_ABBRS", "MIN_BIN_ATTEMPTS",
                    "calc_expected_shot_prob", "build_xfg_baseline", "prepare_fga"))

# ESPN raw feet: hoop at (25, 1.25); x_ft / y_ft below are measured from the hoop.
shot <- function(x_ft, y_ft, score, n = 1L) {
  data.frame(game_id = 1L, season = 2027L, team_abbrev = "NY", athlete_id_1 = 1L,
             type_text = "Jump Shot", scoring_play = score > 0, score_value = score,
             coordinate_x_raw = 25 + x_ft, coordinate_y_raw = 1.25 + y_ft)[rep(1L, n), ]
}

cat("\n1. point value and corner flag\n")
f <- sq$prepare_fga(rbind(
  shot(-22.2, 2, 0),   # missed left corner three
  shot(22.2, 2, 0),    # missed right corner three
  shot(22.2, 2, 3),    # made corner three
  shot(0, 25, 0),      # missed three above the break
  shot(20, 2, 0),      # missed baseline two
  shot(15, 16, 0),     # missed long two on the wing, 21.9 ft
  shot(22.2, 2, 2),    # made shot scored as a two with a foot on the line
  shot(0, 23.6, 2)))   # the same above the break, past the 23.5 ft cutoff
ok("missed corner threes are worth 3, on both sides", identical(f$val[1:2], c(3, 3)))
ok("missed corner threes carry the corner flag", all(f$is_corner_3[1:2]))
ok("a made corner three is unchanged", f$val[3] == 3 && f$is_corner_3[3])
ok("a missed three above the break is unchanged", f$val[4] == 3 && !f$is_corner_3[4])
ok("missed baseline and wing twos stay 2", identical(f$val[5:6], c(2, 2)) && !any(f$is_corner_3[5:6]))
ok("a made shot keeps its recorded score", identical(f$val[7:8], c(2, 2)) && !any(f$is_corner_3[7:8]))

cat("\n2. corner-three make rate\n")
shots <- rbind(shot(22.2, 2, 3, 90L), shot(22.2, 2, 0, 160L))
b <- sq$build_xfg_baseline(sq$prepare_fga(shots))
corner <- b[b$is_corner_3, ]
ok("misses count: 90 of 250 = 36%", nrow(corner) == 1L && corner$bin_fga == 250L &&
     isTRUE(all.equal(corner$x_prob_bin, 0.36)))
ok("no missed corner three is filed with the twos", !any(!b$is_corner_3))

cat("\n3. Momentum Board shot profile\n")
mo <- definitions("build_momentum_dataset.R", c("load_definitions", "shot_game_profile", "RIM_MAX_FT"))
assign(".MOMENTUM_DIR", REPO_ROOT, envir = mo)
assign("canon_team", function(x) as.character(x), envir = mo)
p <- mo$shot_game_profile(shots)
ok("missed corner threes count as threes, not mid-range", p$three_a == 250 && p$three_m == 90 && p$mid_a == 0)

cat(sprintf("\n%s\n", if (failures) sprintf("%d FAILED", failures) else "ALL PASSED"))
if (failures) quit(status = 1L)
