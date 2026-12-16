# ==============================================================================
# tests/test_pbp_play_order.R
#
# NBA_analytics#525: the reshaped hoopR play-by-play scores plays in
# `order_index` order while `game_play_number` still follows the old order.
# Covers pbp_apply_play_order() and its use in load_pbp_season_cached(), with
# tiny hand-built rows that describe the column shape only, not sports data.
#
# Usage: Rscript tests/test_pbp_play_order.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "pbp_cache_utils.R"))

n_pass <- 0L
n_fail <- 0L
check <- function(cond, label) {
  if (isTRUE(cond)) { n_pass <<- n_pass + 1L; cat("  PASS:", label, "\n") }
  else { n_fail <<- n_fail + 1L; cat("  FAIL:", label, "\n") }
}
msgs <- function(expr) {
  out <- character(0)
  withCallingHandlers(expr, message = function(m) {
    out <<- c(out, conditionMessage(m)); invokeRestart("muffleMessage")
  })
  out
}
quiet <- function(expr) suppressMessages(expr)
monotone <- function(d) all(diff(d$home_score) >= 0) && all(diff(d$away_score) >= 0)

# Game 1: the third row by game_play_number is a substitution whose score
# snapshot belongs before the made free throw.
game <- function(id, order_index) {
  d <- data.frame(game_id = id, game_play_number = 1:4,
                  home_score = c(0, 2, 1, 2), away_score = c(0, 0, 0, 0),
                  type_text = c("Jumpball", "Free Throw", "Substitution", "Rebound"),
                  game_date = as.Date("2026-12-01"), stringsAsFactors = FALSE)
  if (!is.null(order_index)) d$order_index <- order_index
  d
}

cat("== old shape (no order_index) ==\n")
old <- game(1L, NULL)
check(identical(quiet(pbp_apply_play_order(old)), old), "old-shape data comes back identical")

cat("== new shape ==\n")
new <- game(1L, c(1, 3, 2, 4))
attr(new, "espn_fallback_ids") <- "9"
r <- quiet(pbp_apply_play_order(new))
check(identical(r$type_text, c("Jumpball", "Substitution", "Free Throw", "Rebound")), "rows follow order_index")
check(identical(r$game_play_number, 1:4), "game_play_number is renumbered in the new order")
check(monotone(r), "running score never decreases")
check(identical(attr(r, "espn_fallback_ids"), "9"), "frame attributes survive the reorder")
check(identical(quiet(pbp_apply_play_order(r)), r), "a second application changes nothing")

# Rows already in order_index order but numbered the old way (the real release).
filed <- game(1L, c(1, 3, 2, 4))[c(1, 3, 2, 4), ]
rownames(filed) <- NULL
rf <- quiet(pbp_apply_play_order(filed))
check(identical(rf$type_text, filed$type_text) && identical(rf$game_play_number, 1:4),
      "rows already in order_index order are only renumbered")

cat("== partial order_index ==\n")
mixed <- rbind(game(1L, c(1, 3, 2, 4)), game(2L, c(1, NA, 2, 4)), game(3L, c(1, 2, 2, 4)))
rm <- quiet(pbp_apply_play_order(mixed))
check(identical(rm[rm$game_id == 2L, ], mixed[mixed$game_id == 2L, ]), "a game with a missing order_index is left alone")
check(identical(rm[rm$game_id == 3L, ], mixed[mixed$game_id == 3L, ]), "a game with a repeated order_index is left alone")
check(identical(rm$type_text[rm$game_id == 1L][2], "Substitution"), "a complete game in the same frame is still reordered")

cat("== integrity check ==\n")
m <- msgs(pbp_apply_play_order(mixed))
w <- grep("running score decreases", m, value = TRUE)
check(length(w) == 1L && grepl("2 game(s)", w, fixed = TRUE) && grepl("2 (1 row)", w, fixed = TRUE) &&
        grepl("3 (1 row)", w, fixed = TRUE), "backwards scores are reported with game id and row count")
check(!any(grepl("running score", msgs(pbp_apply_play_order(new)))), "no warning when the order is right")

cat("== cache loader ==\n")
dir <- tempfile("pbporder"); dir.create(dir)
path <- file.path(dir, "nba_pbp_2027.rds")
saveRDS(filed, path)
Sys.setFileTime(path, Sys.time() - 3600)
before <- file.mtime(path)
got <- quiet(load_pbp_season_cached(2027L, dir, 2027L, function(seasons) stop("no network"),
                                    today = as.Date("2026-12-02")))
check(identical(got$game_play_number, 1:4) && identical(readRDS(path), got), "an unordered cache is ordered and saved")
check(abs(as.numeric(file.mtime(path)) - as.numeric(before)) < 2, "the file time is kept, so the refresh cadence is unchanged")
bytes <- unname(tools::md5sum(path))
invisible(quiet(load_pbp_season_cached(2027L, dir, 2027L, function(seasons) stop("no network"),
                                       today = as.Date("2026-12-02"))))
check(identical(unname(tools::md5sum(path)), bytes), "an ordered cache is not rewritten")
got2 <- quiet(load_pbp_season_cached(2028L, dir, 2028L, function(seasons) filed, today = as.Date("2026-12-02")))
check(monotone(got2) && identical(readRDS(file.path(dir, "nba_pbp_2028.rds")), got2),
      "a fetched release is saved in play order")

cat(sprintf("\n%d passed, %d failed\n", n_pass, n_fail))
if (n_fail > 0L) quit(status = 1L)
