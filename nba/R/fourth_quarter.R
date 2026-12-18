# ==============================================================================
# R/fourth_quarter.R - helpers for the fourth-quarter study (NBA_analytics#556)
#
# Research only; not sourced by any pipeline stage. Tested in
# tests/test_fourth_quarter.R.
#
#   fq_states()      vectorised possession state after each play. Same rules as
#                    possession_after() in R/live_possession.R (reused, and checked
#                    equal to it in the tests), written without the per-play loop.
#   fq_possessions() possession starts per side from those states.
#   fq_clock_secs()  "M:SS" / "SS.s" clock text -> seconds left in the period.
#   fq_garbage()     garbage-time flag for fourth-quarter plays (rule in study).
#   fq_bucket()      start-of-Q4 margin -> bucket label.
# ==============================================================================

FQ_FLIP_TURNOVER <- c("Traveling", "Offensive Foul", "Offensive Charge")

.fq_is_turnover <- function(type) {
  (grepl("Turnover", type, fixed = TRUE) & type != "No Turnover") | type %in% FQ_FLIP_TURNOVER
}

.fq_other <- function(side) ifelse(side == "home", "away", "home")

# State after each play; `game` groups plays (state resets to "none" at the start
# of every game). Plays must be in play order. Returns a character vector of
# "home", "away", "loose_home", "loose_away", "none".
fq_states <- function(game, type, side, shooting, scoring) {
  n <- length(type)
  type <- as.character(type); type[is.na(type)] <- ""
  shooting <- !is.na(shooting) & as.logical(shooting)
  scoring  <- !is.na(scoring) & as.logical(scoring)
  st <- rep(NA_character_, n)
  has <- !is.na(side)
  ft <- startsWith(type, "Free Throw")
  m <- regmatches(type, regexec("([0-9]+) of ([0-9]+)$", type))
  k  <- suppressWarnings(as.integer(vapply(m, function(x) if (length(x) == 3) x[2] else NA_character_, "")))
  nn <- suppressWarnings(as.integer(vapply(m, function(x) if (length(x) == 3) x[3] else NA_character_, "")))
  ftk <- ft & !is.na(k) & has
  keep_side <- ftk & (k < nn | grepl("Flagrant|Clear Path", type))
  st[keep_side] <- side[keep_side]
  last_ft <- ftk & !keep_side
  st[last_ft & scoring]  <- .fq_other(side[last_ft & scoring])
  st[last_ft & !scoring] <- paste0("loose_", side[last_ft & !scoring])
  nf <- !ft & has
  sh <- nf & shooting
  st[sh & scoring]  <- .fq_other(side[sh & scoring])
  st[sh & !scoring] <- paste0("loose_", side[sh & !scoring])
  rest <- nf & !shooting
  reb <- rest & type %in% c("Offensive Rebound", "Defensive Rebound")
  st[reb] <- side[reb]
  tov <- rest & !reb & .fq_is_turnover(type)
  st[tov] <- .fq_other(side[tov])
  jb <- rest & !reb & !tov & type %in% c("Jumpball", "Jump Ball")
  st[jb] <- side[jb]
  st[type %in% c("End Period", "End Game")] <- "none"
  # carry forward within game; each game starts from "none"
  first <- !duplicated(game)
  pos <- ifelse(!is.na(st), seq_len(n), 0L)
  pos[first & is.na(st)] <- which(first & is.na(st))
  st0 <- st; st0[first & is.na(st)] <- "none"
  idx <- cummax(pos)
  out <- st0[idx]
  out
}

# Possession starts. A possession for a side starts at a play where the owner
# (state without "loose_") becomes that side. When the state was "none" (start of
# a period) and the first play hands the ball to the other side (a made shot or a
# turnover), the acting side also had a possession, which is counted at that play.
# Returns data.frame(row, side, implicit).
fq_possessions <- function(game, period, state, type, side) {
  n <- length(state)
  owner <- sub("^loose_", "", state); owner[owner == "none"] <- NA
  prev <- c(NA, owner[-n])
  prev_state <- c("none", state[-n])
  newgp <- c(TRUE, game[-1] != game[-n] | period[-1] != period[-n])
  prev[newgp] <- NA; prev_state[newgp] <- "none"
  start <- !is.na(owner) & (is.na(prev) | prev != owner)
  out <- data.frame(row = which(start), side = owner[start], implicit = FALSE, stringsAsFactors = FALSE)
  imp <- start & prev_state == "none" & !is.na(side) & owner != side
  if (any(imp)) out <- rbind(out, data.frame(row = which(imp), side = side[imp], implicit = TRUE, stringsAsFactors = FALSE))
  out[order(out$row, !out$implicit), , drop = FALSE]
}

fq_clock_secs <- function(x) {
  x <- as.character(x)
  out <- rep(NA_real_, length(x))
  mm <- grepl("^[0-9]+:[0-9]+(\\.[0-9]+)?$", x)
  p <- strsplit(x[mm], ":", fixed = TRUE)
  out[mm] <- vapply(p, function(v) as.numeric(v[1]) * 60 + as.numeric(v[2]), 0)
  ss <- !mm & grepl("^[0-9]+(\\.[0-9]+)?$", x)
  out[ss] <- as.numeric(x[ss])
  out
}

# Garbage-time trigger for one play, from the margin BEFORE the play and the
# seconds left. rule = c(a, b, c): margin >= a with more than 9:00 left, >= b
# from 9:00 to more than 6:00, >= c at 6:00 or less.
fq_trigger <- function(margin_abs, secs, rule) {
  !is.na(secs) & !is.na(margin_abs) &
    ((secs > 540 & margin_abs >= rule[1]) |
     (secs <= 540 & secs > 360 & margin_abs >= rule[2]) |
     (secs <= 360 & margin_abs >= rule[3]))
}

# Once triggered, the rest of that game's fourth quarter is garbage time.
# `game` groups the Q4 plays, in play order.
fq_garbage <- function(game, margin_abs, secs, rule) {
  trig <- fq_trigger(margin_abs, secs, rule)
  as.logical(ave(as.integer(trig), game, FUN = cummax))
}

FQ_BUCKET_EDGES <- c(5, 10, 15)
fq_bucket <- function(margin, edges = FQ_BUCKET_EDGES) {
  a <- abs(margin)
  lab <- c(sprintf("0-%d", edges[1]),
           if (length(edges) > 1) sprintf("%d-%d", edges[-length(edges)] + 1, edges[-1]),
           sprintf("%d+", edges[length(edges)] + 1))
  lab[findInterval(a, edges + 0.5) + 1]
}
