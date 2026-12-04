# ==============================================================================
# tools/bbref_contracts_dedupe.R
#
# Basketball-Reference's contracts table can list one player on several rows:
#   - an exact repeat of the same team row, or
#   - one row per team still paying the player (waived + re-signed). Each row
#     repeats the player's COMBINED yearly salary; only guaranteed_total is
#     team-specific.
# This returns one row per player, on the team in the current ESPN roster
# cache with only that team's share of salary. Each former team's dead money
# is returned separately (attribute "dead_cap") because it still counts
# against that team. Anything that does not reconcile stops loudly instead of
# guessing.
# ==============================================================================

BBREF_NICKNAME_TO_TEAM <- c(
  "Hawks" = "ATL", "Celtics" = "BOS", "Nets" = "BRK", "Hornets" = "CHO",
  "Bulls" = "CHI", "Cavaliers" = "CLE", "Mavericks" = "DAL", "Nuggets" = "DEN",
  "Pistons" = "DET", "Warriors" = "GSW", "Rockets" = "HOU", "Pacers" = "IND",
  "Clippers" = "LAC", "Lakers" = "LAL", "Grizzlies" = "MEM", "Heat" = "MIA",
  "Bucks" = "MIL", "Timberwolves" = "MIN", "Pelicans" = "NOP", "Knicks" = "NYK",
  "Thunder" = "OKC", "Magic" = "ORL", "76ers" = "PHI", "Suns" = "PHO",
  "Trail Blazers" = "POR", "Kings" = "SAC", "Spurs" = "SAS", "Raptors" = "TOR",
  "Jazz" = "UTA", "Wizards" = "WAS"
)

BBREF_SALARY_COLS <- paste0("salary_y", 1:6)
BBREF_TOLERANCE <- 10 # dollars; BBRef rounds stretched amounts

bbref_name_key <- function(x) {
  x <- stringi::stri_trans_general(x, "Latin-ASCII")
  gsub("[^a-z]", "", tolower(x))
}

bbref_dup_stop <- function(player, reason) {
  stop(sprintf("[BBREF_DUPLICATE_UNRESOLVED] %s: %s", player, reason), call. = FALSE)
}

bbref_resolve_player <- function(rows, rosters) {
  rows <- unique(rows[, setdiff(names(rows), "rank"), drop = FALSE])
  if (nrow(rows) == 1L) return(list(active = rows, dead = NULL))

  player <- rows$player[1]
  on_roster <- rosters$team_name[bbref_name_key(rosters$player_name) == bbref_name_key(player)]
  current <- which(rows$team %in% unname(BBREF_NICKNAME_TO_TEAM[unique(on_roster)]))
  if (length(current) != 1L) {
    bbref_dup_stop(player, sprintf("listed for %s and the roster cache does not pick exactly one.",
                                   paste(rows$team, collapse = ", ")))
  }

  keep <- rows[current, , drop = FALSE]
  share <- keep$guaranteed_total
  dead <- keep$salary_y1 - share
  former_total <- sum(rows$guaranteed_total[-current])
  years <- round(former_total / dead)
  if (!isTRUE(share > 0 && dead > BBREF_TOLERANCE && years >= 1 &&
              years <= length(BBREF_SALARY_COLS) &&
              abs(former_total - years * dead) <= BBREF_TOLERANCE * years)) {
    bbref_dup_stop(player, "team guaranteed totals do not reconcile with the combined salary.")
  }

  for (col in intersect(BBREF_SALARY_COLS[seq_len(years)], names(keep))) {
    left <- keep[[col]] - dead
    keep[[col]] <- if (isTRUE(left > BBREF_TOLERANCE)) left else NA_real_
  }
  # Dead money: each former team's guaranteed total, spread evenly over the
  # same number of years.
  dead_rows <- rows[-current, c("player", "team"), drop = FALSE]
  annual <- rows$guaranteed_total[-current] / years
  for (i in seq_along(BBREF_SALARY_COLS)) {
    dead_rows[[BBREF_SALARY_COLS[i]]] <- if (i <= years) annual else NA_real_
  }
  list(active = keep, dead = dead_rows)
}

#' One row per player. Players are identified by name plus the full yearly
#' salary vector, so two different people sharing a name stay separate.
dedupe_bbref_contracts <- function(contracts, rosters) {
  cols <- intersect(c("player", BBREF_SALARY_COLS), names(contracts))
  key <- do.call(paste, c(contracts[, cols, drop = FALSE], sep = "|"))
  if (!anyDuplicated(key)) return(contracts)

  dup <- key %in% key[duplicated(key)]
  resolved <- lapply(split(contracts[dup, , drop = FALSE], key[dup]),
                     bbref_resolve_player, rosters = rosters)
  dead <- do.call(rbind, lapply(resolved, `[[`, "dead"))
  if (!is.null(dead)) rownames(dead) <- NULL
  resolved <- do.call(rbind, lapply(resolved, `[[`, "active"))
  message(sprintf("[BBREF_DEDUPE] Collapsed %d rows into %d players: %s",
                  sum(dup), nrow(resolved),
                  paste(sprintf("%s (%s)", resolved$player, resolved$team), collapse = ", ")))
  solo <- contracts[!dup, , drop = FALSE]
  out <- rbind(solo[, names(resolved), drop = FALSE], resolved)
  out <- out[order(-out$salary_y1, out$player), , drop = FALSE]
  rownames(out) <- NULL
  attr(out, "dead_cap") <- dead
  out
}

load_bbref_rosters <- function(cache_dir) {
  path <- file.path(cache_dir, "active_rosters_cache.rds")
  if (!file.exists(path)) return(data.frame(player_name = character(), team_name = character()))
  as.data.frame(readRDS(path))
}
