# tests/test_refresh_optional_matchup_fields.R - the results refresh must not
# write neutral_site / counts_in_standings / game_note as null on ordinary
# games (2026-12-11: it did on all 1,227 and broke the web schema test).
# Offline. Usage: Rscript tests/test_refresh_optional_matchup_fields.R
local({
  a <- commandArgs(trailingOnly = FALSE); f <- sub("^--file=", "", a[grepl("^--file=", a)])
  root <- if (length(f)) dirname(dirname(normalizePath(f))) else getwd()
  source(file.path(root, "tools", "refresh_live_results.R"), local = globalenv())
})
fails <- 0L
check <- function(ok, msg) {
  cat(if (isTRUE(ok)) "PASS" else { fails <<- fails + 1L; "FAIL" }, msg, "\n")
}

# The pipeline's shape: the optional keys only on the game that needs them,
# ahead of the has_* flags; other nullable fields carry null.
src <- '{"season": 2027, "matchups": [
  {"game_id": "1", "home_score": null, "has_box_score": false, "has_game_detail": false},
  {"game_id": "2", "home_score": 101, "neutral_site": true, "counts_in_standings": false,
   "game_note": "NBA Cup Championship", "has_box_score": true, "has_game_detail": true},
  {"game_id": "3", "home_score": 99, "neutral_site": true, "has_box_score": true, "has_game_detail": true}
]}'
x <- jsonlite::fromJSON(src, simplifyVector = TRUE)
check(is.data.frame(x$matchups) && anyNA(x$matchups$neutral_site),
      "fixture: fromJSON fills the optional columns with NA")
out <- jsonlite::fromJSON(.rlr_json_text(x), simplifyVector = FALSE)$matchups

check(!any(c("neutral_site", "counts_in_standings", "game_note") %in% names(out[[1]])),
      "ordinary game: the three optional keys are left out, not null")
check("home_score" %in% names(out[[1]]) && is.null(out[[1]]$home_score),
      "ordinary game: other nullable fields still write null")
check(identical(out[[2]]$neutral_site, TRUE) && identical(out[[2]]$counts_in_standings, FALSE) &&
        identical(out[[2]]$game_note, "NBA Cup Championship"),
      "NBA Cup final keeps all three values")
check(identical(out[[3]]$neutral_site, TRUE) && !any(c("counts_in_standings", "game_note") %in% names(out[[3]])),
      "neutral-site game keeps only neutral_site")
check(identical(names(out[[2]]), c("game_id", "home_score", "neutral_site", "counts_in_standings",
                                   "game_note", "has_box_score", "has_game_detail")),
      "optional keys stay ahead of has_box_score, as the pipeline writes them")

# Without the optional columns the data frame is written exactly as before.
y <- jsonlite::fromJSON('{"matchups": [{"game_id": "1", "home_score": null}]}', simplifyVector = TRUE)
check(identical(.rlr_json_text(y),
                as.character(jsonlite::toJSON(y, pretty = TRUE, auto_unbox = TRUE, na = "null", digits = 4))),
      "no optional columns: output unchanged")

if (fails > 0L) { cat(fails, "failure(s)\n"); quit(status = 1) }
cat("All checks passed\n")
