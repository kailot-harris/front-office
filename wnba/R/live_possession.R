# ==============================================================================
# R/live_possession.R - who has the ball after each ESPN play (WNBA, front-office#401)
#
# Ported unchanged from NBA Analytics R/live_possession.R (the mirror of NBA's
# web/lib/live/possession.ts). ESPN's WNBA play types use the same names, so the
# rules carry over as is. tests/test_live_wp.R checks them on WNBA plays.
#
# State after a play, from the home side's view:
#   "home" / "away"            that side has the ball
#   "loose_home" / "loose_away" that side just missed a shot (rebound pending)
#   "none"                     unknown (tip-off, between periods)
#
# Rules, in order:
#   End Period / End Game                  -> none
#   Free Throw - Technical (no "k of n")   -> unchanged
#   Free Throw k of n, k < n               -> shooter's side
#   last free throw, flagrant or clear path -> shooter's side (they keep the ball)
#   last free throw, made                  -> other side
#   last free throw, missed                -> loose, shooter's side
#   field goal attempt (shooting play), made -> other side; missed or blocked -> loose
#   Offensive / Defensive Rebound          -> the play's side
#   any "Turnover" type (not "No Turnover"), Traveling, Offensive Foul,
#   Offensive Charge                       -> other side
#   Jumpball / Jump Ball with a team       -> the play's side (ESPN credits the gainer)
#   anything else                          -> unchanged
# ESPN puts a block on the shooter's play ("X blocks Y's ...") with the shooter's
# team, and a steal inside the turnover text ("(X steals)"), so neither needs a rule.
# ==============================================================================

POSSESSION_STATES <- c("home", "away", "loose_home", "loose_away", "none")

.poss_other <- function(side) if (identical(side, "home")) "away" else "home"

.poss_is_turnover <- function(type) {
  (grepl("Turnover", type, fixed = TRUE) & type != "No Turnover") |
    type %in% c("Traveling", "Offensive Foul", "Offensive Charge")
}

# One play's effect. `side` is "home", "away" or NA; `prev` is the state before.
possession_after <- function(prev, type, side, shooting, scoring) {
  if (type %in% c("End Period", "End Game")) return("none")
  if (startsWith(type, "Free Throw")) {
    m <- regmatches(type, regexec("([0-9]+) of ([0-9]+)$", type))[[1]]
    if (length(m) != 3 || is.na(side)) return(prev)
    k <- as.integer(m[2]); n <- as.integer(m[3])
    if (k < n) return(side)
    if (grepl("Flagrant|Clear Path", type)) return(side)
    return(if (isTRUE(scoring)) .poss_other(side) else paste0("loose_", side))
  }
  if (is.na(side)) return(prev)
  if (isTRUE(shooting)) return(if (isTRUE(scoring)) .poss_other(side) else paste0("loose_", side))
  if (type %in% c("Offensive Rebound", "Defensive Rebound")) return(side)
  if (.poss_is_turnover(type)) return(.poss_other(side))
  if (type %in% c("Jumpball", "Jump Ball")) return(side)
  prev
}

# Vectorised over one game's plays in order. Returns the state after each play.
possession_states <- function(type, side, shooting, scoring) {
  n <- length(type)
  out <- character(n)
  st <- "none"
  for (i in seq_len(n)) {
    st <- possession_after(st, type[i], side[i], shooting[i], scoring[i])
    out[i] <- st
  }
  out
}

# Possession term in home points: +V/2 with the ball, -V/2 without, and after a
# miss the shooter's side is worth (2p - 1) * V/2, p = offensive rebound rate.
possession_points <- function(state, ppp, oreb_rate) {
  half <- ppp / 2
  loose <- (2 * oreb_rate - 1) * half
  out <- numeric(length(state))
  out[state == "home"] <- half
  out[state == "away"] <- -half
  out[state == "loose_home"] <- loose
  out[state == "loose_away"] <- -loose
  out
}
