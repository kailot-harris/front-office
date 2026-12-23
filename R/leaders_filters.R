# ==============================================================================
# R/leaders_filters.R - conference and rookie lists on the league leaders cards
#
# Owner, 2026-12-22: "yes rookie and conference filters". Each card publishes a
# top-10 list for every conference x player group x position (24 lists). The
# lists name players by a 0-based index (`p`) into one shared player table, so a
# player's identity is written once. Ranks restart within each list; percentile
# and z stay against the league and the player's position (never recomputed
# within the filtered group). A player whose rookie status is not known is under
# All players and never under Rookies.
# Design: docs/superpowers/specs/2026-12-22-leaders-windows-design.md.
#
# Pure functions; writes nothing. Sourced by build_player_leaders.R after its
# own definitions are in scope at call time (PL_POSITIONS, PL_TOP_N,
# pl_position_group, pl_norm_abbr, .pl_round) and after R/hot_players.R
# (hp_rookie, HP_NBA_TEAMS), and R/leaders_windows.R at call time (lw_opponents).
# Base R and jsonlite only.
# ==============================================================================

PL_CONFERENCES <- c("all", "East", "West")
PL_CONFERENCE_LABELS <- c(all = "All", East = "East", West = "West")
PL_PLAYER_GROUPS <- c("all", "rookies")
PL_PLAYER_GROUP_LABELS <- c(all = "All players", rookies = "Rookies")
PL_VIEW_ROW_FIELDS <- c("p", "rank", "value", "sample", "required", "percentile_position",
                        "z_position", "percentile_league", "z_league")
PL_PLAYER_FIELDS <- c("player_id", "player", "team", "position", "position_group", "conference", "rookie")
PL_DEFAULT_WINDOW <- "season"

pl_view_key <- function(conf, group, pos) paste(conf, group, pos, sep = ".")

# All 24 keys, conference first, then player group, then position.
pl_view_keys <- function() {
  unlist(lapply(PL_CONFERENCES, function(cf) unlist(lapply(PL_PLAYER_GROUPS, function(gr)
    vapply(PL_POSITIONS, function(p) pl_view_key(cf, gr, p), "", USE.NAMES = FALSE)))))
}

# Team -> conference from projections_season_teams.json (`team`, `conference`),
# keyed by pl_norm_abbr() codes (the codes on the leader rows).
pl_team_conferences <- function(path) {
  tm <- jsonlite::fromJSON(path)
  if (!all(c("team", "conference") %in% names(tm)))
    stop(sprintf("pl_team_conferences: %s lacks team/conference", basename(path)), call. = FALSE)
  conf <- as.character(tm$conference)
  bad <- !(conf %in% PL_CONFERENCES[-1])
  if (any(bad)) stop(sprintf("pl_team_conferences: %s has teams outside East/West: %s", basename(path),
                             paste(tm$team[bad], collapse = ", ")), call. = FALSE)
  stats::setNames(conf, pl_norm_abbr(tm$team))
}

.pl_conference_of <- function(team, conferences) {
  if (is.null(conferences)) return(rep(NA_character_, length(team)))
  unname(as.character(conferences[as.character(team)]))
}

# One row per player in `totals`, ordered by player_id; `p` is the 0-based row
# index. Team and position follow the player's newest game (totals already
# carries them that way), so a traded player is in his new team's conference.
# `conferences`: named team -> "East"/"West", or NULL (conference unknown).
# `prior`: data frame (player_id, last_season) for hp_rookie(), or NULL (rookie NA).
# `identity`: pl_nba_identity() (team and position from each player's newest
# game between two NBA teams; team NA for a player with none), or NULL to use
# the team and position on `totals`.
pl_player_table <- function(totals, conferences, prior, season, identity = NULL) {
  t <- totals[order(as.character(totals$player_id), method = "radix"), , drop = FALSE]
  if (!is.null(identity)) {
    k <- match(as.character(t$player_id), as.character(identity$player_id))
    if (anyNA(k)) stop("pl_player_table: identity lacks player(s) in totals", call. = FALSE)
    t$team <- identity$team[k]; t$position <- identity$position[k]
  }
  team <- as.character(t$team)
  if (!is.null(conferences)) {
    miss <- setdiff(unique(team[!is.na(team)]), names(conferences))
    if (length(miss)) stop(sprintf(paste0("pl_player_table: no conference for team(s) %s in the team ",
                                          "conference map (projections_season_teams.json)"),
                                   paste(sort(miss), collapse = ", ")), call. = FALSE)
  }
  ids <- as.character(t$player_id)
  rookie <- if (is.null(prior) || !length(ids)) rep(NA, length(ids)) else hp_rookie(ids, prior, as.integer(season))
  data.frame(player_id = ids, player = as.character(t$player), team = team,
             position = as.character(t$position), position_group = pl_position_group(t$position),
             conference = .pl_conference_of(team, conferences), rookie = as.logical(rookie),
             stringsAsFactors = FALSE)
}

# Each `totals` player's team and position from his newest game between two
# NBA teams in `rows` (player-game rows: game_id, game_date, player_id, team,
# position; the team rule of lw_clean_rows()), so an All-Star game never sets
# a player's team. A player with no such game in `rows` takes his row in
# `fallback` (the refresh's previous player table) when listed there; else his
# team is NA (only non-NBA games) and his position stays as on `totals`.
pl_nba_identity <- function(totals, rows, fallback = NULL) {
  ids <- as.character(totals$player_id)
  rows <- as.data.frame(rows, stringsAsFactors = FALSE)
  nba <- pl_norm_abbr(HP_NBA_TEAMS)
  if (nrow(rows)) {
    opp <- if ("opp" %in% names(rows)) rows$opp else lw_opponents(rows)
    rows <- rows[rows$team %in% nba & opp %in% nba, , drop = FALSE]
  }
  rows <- rows[order(as.character(rows$player_id), as.character(rows$game_date), as.character(rows$game_id)), , drop = FALSE]
  last <- rows[!duplicated(as.character(rows$player_id), fromLast = TRUE), , drop = FALSE]
  k <- match(ids, as.character(last$player_id))
  team <- as.character(last$team)[k]; pos <- as.character(last$position)[k]
  if (!is.null(fallback) && nrow(fallback)) {
    f <- match(ids, as.character(fallback$player_id))
    use <- is.na(k) & !is.na(f)
    team[use] <- as.character(fallback$team)[f[use]]; pos[use] <- as.character(fallback$position)[f[use]]
  }
  keep <- is.na(k) & is.na(team) & is.na(pos)
  pos[keep] <- as.character(totals$position)[keep]
  data.frame(player_id = ids, team = team, position = pos, stringsAsFactors = FALSE)
}

# Adds the rows of `extra` whose player_id is not in `base`; re-sorted by player_id.
pl_merge_players <- function(base, extra) {
  if (is.null(extra) || !nrow(extra)) return(base)
  extra <- extra[!duplicated(extra$player_id) & !(extra$player_id %in% base$player_id), PL_PLAYER_FIELDS, drop = FALSE]
  out <- rbind(base[, PL_PLAYER_FIELDS, drop = FALSE], extra)
  out <- out[order(out$player_id, method = "radix"), , drop = FALSE]
  rownames(out) <- NULL
  out
}

# The 24 lists of one card. `q`: the card's qualified, ranked frame (pl_card()).
# `gate`: pl_reliability_gate() result. Each list is re-ranked within itself as
# pl_card() does for positions; the gate applies as in pl_card() (count is the
# qualifier count before the gate). Rows are arrays in PL_VIEW_ROW_FIELDS order.
pl_card_views <- function(q, players, lower_is_better, gate) {
  idx <- match(as.character(q$player_id), players$player_id)
  if (anyNA(idx)) stop(sprintf("pl_card_views: not in the player table: %s",
                               paste(utils::head(q$player_id[is.na(idx)], 5L), collapse = ", ")), call. = FALSE)
  conf <- players$conference[idx]; rook <- players$rookie[idx]
  num <- function(col, i) if (col %in% names(q)) q[[col]][i] else NA_real_
  views <- list()
  for (cf in PL_CONFERENCES) for (gr in PL_PLAYER_GROUPS) for (pos in PL_POSITIONS) {
    keep <- rep(TRUE, nrow(q))
    if (cf != "all") keep <- keep & !is.na(conf) & conf == cf
    if (gr == "rookies") keep <- keep & rook %in% TRUE
    if (pos != "all") keep <- keep & !is.na(q$position_group) & q$position_group == pos
    i <- which(keep)
    rank <- q$rank[i]
    if (length(i) && !(cf == "all" && gr == "all" && pos == "all"))
      rank <- as.integer(rank(if (lower_is_better) round(q$value[i], 4) else -round(q$value[i], 4), ties.method = "min"))
    count <- length(i)
    if (isTRUE(gate$gated) && !identical(gate$status, "ranked")) {
      rank <- rep(NA_integer_, length(i))
      if (!identical(gate$status, "early_read")) { i <- integer(0); rank <- integer(0) }
    }
    n <- min(length(i), PL_TOP_N)
    rows <- lapply(seq_len(n), function(k) { r <- i[k]; list(
      idx[r] - 1L, rank[k], .pl_round(q$value[r]), .pl_round(q$sample[r], 1L), .pl_round(q$required[r], 1L),
      num("percentile_position", r), num("z_position", r), num("percentile_league", r), num("z_league", r)) })
    views[[pl_view_key(cf, gr, pos)]] <- list(count = count, rows = rows)
  }
  views
}

# Player table -> the payload's compact block.
pl_players_block <- function(players) {
  list(fields = PL_PLAYER_FIELDS,
       rows = lapply(seq_len(nrow(players)), function(i) unname(lapply(PL_PLAYER_FIELDS, function(f) players[[f]][i]))))
}

# The payload's block -> player table, or NULL when the payload has none (schema 1).
pl_read_player_table <- function(payload) {
  blk <- payload$players
  if (is.null(blk) || is.null(blk$fields)) return(NULL)
  f <- unlist(blk$fields)
  col <- function(k, cast) cast(vapply(blk$rows, function(r) { x <- r[[match(k, f)]]; if (is.null(x)) NA_character_ else as.character(x) }, ""))
  if (!length(blk$rows)) {
    out <- as.data.frame(stats::setNames(replicate(length(PL_PLAYER_FIELDS), character(0), simplify = FALSE), PL_PLAYER_FIELDS),
                         stringsAsFactors = FALSE)
    out$rookie <- logical(0)
    return(out)
  }
  out <- as.data.frame(stats::setNames(lapply(PL_PLAYER_FIELDS, function(k) col(k, as.character)), PL_PLAYER_FIELDS),
                       stringsAsFactors = FALSE)
  out$rookie <- as.logical(out$rookie)
  out
}

# Rewrites view rows' `p` from one player table's order to another's (the
# refresh's copied-through RAPM cards). Every old player must be in `new`.
pl_remap_views <- function(views, old_ids, new_ids) {
  lapply(views, function(v) {
    v$rows <- lapply(v$rows, function(r) {
      k <- match(old_ids[as.integer(r[[1]]) + 1L], new_ids)
      if (is.na(k)) stop("pl_remap_views: a listed player is missing from the new player table", call. = FALSE)
      r[[1]] <- k - 1L
      r
    })
    v
  })
}

# Top-level `filters` block.
pl_filters_block <- function() {
  list(position = lapply(PL_POSITIONS, function(p) list(key = p, label = PL_POSITION_LABELS[[p]])),
       conference = lapply(PL_CONFERENCES, function(k) list(key = k, label = PL_CONFERENCE_LABELS[[k]])),
       players = lapply(PL_PLAYER_GROUPS, function(k) list(key = k, label = PL_PLAYER_GROUP_LABELS[[k]])))
}
