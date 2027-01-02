# ==============================================================================
# R/trade_catalog.R (NBA_analytics#690): rules for web/public/data/trade_catalog.json,
# the deal-level catalog of in-season moves. Read-only: it reports problems and
# never changes, fills in or drops a record. A wrong team code or id is rejected,
# not mapped to a right one. Runner: tools/validate_trade_catalog.R.
# ==============================================================================

TC_SCHEMA_VERSION <- 1L
TC_KINDS    <- c("trade", "signing", "waiver_claim")
TC_STATUSES <- c("pending", "confirmed")
TC_SOURCES  <- c("detected", "backfill")
TC_DEAL_KEYS <- c("id", "kind", "status", "source", "move_date", "detected_date",
                  "confirmed_by", "confirmed_at", "issue_url", "teams")
TC_TEAM_KEYS <- c("team", "players_received", "players_sent", "picks_received",
                  "picks_sent", "other_received", "other_sent")
TC_PLAYER_KEYS <- c("player_id", "player_name")
TC_PICK_KEYS   <- c("year", "round", "original_team", "terms")
TC_ISSUE_URL <- "^https://github[.]com/kailot-harris/NBA_analytics/issues/[1-9][0-9]*$"
# Append-only, git-tracked files, so a record that validates today still does
# after the player leaves the league.
TC_PLAYER_ID_SOURCES <- c("data/history/roster_history.csv", "data/nba_prior_player_ids.csv")

tc_known_player_ids <- function(root = ".") {
  unique(unlist(lapply(TC_PLAYER_ID_SOURCES, function(rel) {
    path <- file.path(root, rel)
    if (!file.exists(path)) stop("trade catalog: player id source missing: ", rel, call. = FALSE)
    ids <- utils::read.csv(path, colClasses = "character")$player_id
    ids <- ids[!is.na(ids) & nzchar(ids)]
    if (!length(ids)) stop("trade catalog: no player_id values in ", rel, call. = FALSE)
    ids
  })))
}

# ---- shape --------------------------------------------------------------------
.tc_object <- function(x, keys) {
  is.list(x) && !is.null(names(x)) && !anyDuplicated(names(x)) && setequal(names(x), keys)
}
.tc_array <- function(x) is.list(x) && is.null(names(x))
.tc_string <- function(x) is.character(x) && length(x) == 1L && !is.na(x) && nzchar(x)
.tc_string_or_null <- function(x) is.null(x) || .tc_string(x)
.tc_one_of <- function(x, set) .tc_string(x) && x %in% set
.tc_date <- function(x) {
  .tc_string(x) && grepl("^\\d{4}-\\d{2}-\\d{2}$", x) && !is.na(as.Date(x, format = "%Y-%m-%d"))
}
.tc_utc <- function(x) {
  .tc_string(x) && grepl("^\\d{4}-\\d{2}-\\d{2}T([01]\\d|2[0-3]):[0-5]\\d:[0-5]\\dZ$", x) &&
    .tc_date(substr(x, 1L, 10L))
}
.tc_whole <- function(x) is.numeric(x) && length(x) == 1L && !is.na(x) && x == round(x)

.tc_player_ok <- function(p) {
  .tc_object(p, TC_PLAYER_KEYS) && .tc_string(p$player_id) && grepl("^[0-9]+$", p$player_id) &&
    .tc_string(p$player_name)
}
.tc_pick_ok <- function(p) {
  .tc_object(p, TC_PICK_KEYS) && .tc_whole(p$year) && p$year >= 2000 && p$year <= 2100 &&
    .tc_whole(p$round) && p$round %in% c(1, 2) && .tc_string(p$original_team) &&
    .tc_string_or_null(p$terms)
}
.tc_team_ok <- function(t) {
  items <- function(x, check) .tc_array(x) && all(vapply(x, check, logical(1)))
  .tc_object(t, TC_TEAM_KEYS) && .tc_string(t$team) &&
    items(t$players_received, .tc_player_ok) && items(t$players_sent, .tc_player_ok) &&
    items(t$picks_received, .tc_pick_ok) && items(t$picks_sent, .tc_pick_ok) &&
    items(t$other_received, .tc_string) && items(t$other_sent, .tc_string)
}

.tc_rule_shape <- function(d) {
  if (!.tc_object(d, TC_DEAL_KEYS)) {
    return(sprintf("a deal needs exactly these keys: %s", paste(TC_DEAL_KEYS, collapse = ", ")))
  }
  checks <- c(
    id            = .tc_string(d$id) && grepl("^[a-z0-9][a-z0-9-]*$", d$id),
    kind          = .tc_one_of(d$kind, TC_KINDS),
    status        = .tc_one_of(d$status, TC_STATUSES),
    source        = .tc_one_of(d$source, TC_SOURCES),
    move_date     = .tc_date(d$move_date),
    detected_date = .tc_date(d$detected_date),
    confirmed_by  = .tc_string_or_null(d$confirmed_by),
    confirmed_at  = is.null(d$confirmed_at) || .tc_utc(d$confirmed_at),
    issue_url     = is.null(d$issue_url) || (.tc_string(d$issue_url) && grepl(TC_ISSUE_URL, d$issue_url)),
    teams         = .tc_array(d$teams) && length(d$teams) > 0L && all(vapply(d$teams, .tc_team_ok, logical(1)))
  )
  bad <- names(checks)[!checks]
  if (length(bad)) return(sprintf("bad value for %s", paste(bad, collapse = ", ")))
  received <- sum(vapply(d$teams, function(t) length(t$players_received), integer(1)))
  if (d$kind != "trade" && received == 0L) sprintf("a %s needs a player received", d$kind)
}

# ---- rules on a well-formed deal ------------------------------------------------
.tc_codes <- function(d) vapply(d$teams, function(t) t$team, character(1))

# Items received by one team and not sent by another, or the reverse. Trades only:
# a signing or a claim has no sending side.
.tc_unbalanced <- function(d, got, gave, key, label) {
  if (d$kind != "trade") return(character(0))
  received <- lapply(d$teams, function(t) vapply(t[[got]], key, character(1)))
  sent <- lapply(d$teams, function(t) vapply(t[[gave]], key, character(1)))
  others <- function(x, i) unlist(x[-i])
  out <- character(0)
  for (i in seq_along(d$teams)) {
    for (k in setdiff(received[[i]], others(sent, i)))
      out <- c(out, sprintf("%s %s received by %s and not sent by another team", label, k, d$teams[[i]]$team))
    for (k in setdiff(sent[[i]], others(received, i)))
      out <- c(out, sprintf("%s %s sent by %s and not received by another team", label, k, d$teams[[i]]$team))
  }
  twice <- unique(unlist(received)[duplicated(unlist(received))])
  if (length(twice)) out <- c(out, sprintf("%s %s received more than once", label, twice))
  out
}

TC_DEAL_RULES <- list(
  unknown_team = function(d, ctx) {
    picks <- unlist(lapply(d$teams, function(t)
      vapply(c(t$picks_received, t$picks_sent), function(p) p$original_team, character(1))))
    bad <- setdiff(c(.tc_codes(d), picks), ctx$team_codes)
    sprintf("%s is not one of the %d team codes", bad, length(ctx$team_codes))
  },
  unknown_player = function(d, ctx) {
    ids <- unlist(lapply(d$teams, function(t)
      vapply(c(t$players_received, t$players_sent), function(p) p$player_id, character(1))))
    sprintf("player_id %s is not a player the site knows", setdiff(ids, ctx$player_ids))
  },
  duplicate_team = function(d, ctx) {
    sprintf("%s is listed twice", unique(.tc_codes(d)[duplicated(.tc_codes(d))]))
  },
  team_count = function(d, ctx) {
    if (d$kind == "trade" && length(d$teams) < 2L) "a trade needs two or more teams"
  },
  unbalanced_player = function(d, ctx) {
    .tc_unbalanced(d, "players_received", "players_sent", function(p) p$player_id, "player")
  },
  unbalanced_pick = function(d, ctx) {
    .tc_unbalanced(d, "picks_received", "picks_sent",
                   function(p) sprintf("%d round %d (%s)", as.integer(p$year), as.integer(p$round), p$original_team),
                   "pick")
  },
  confirmed_without_confirmer = function(d, ctx) {
    if (d$status != "confirmed") return(character(0))
    need <- c("confirmed_by", "confirmed_at", "issue_url")
    missing <- need[vapply(need, function(k) is.null(d[[k]]), logical(1))]
    sprintf("confirmed deal has no %s", missing)
  },
  pending_with_confirmer = function(d, ctx) {
    if (d$status == "pending" && !(is.null(d$confirmed_by) && is.null(d$confirmed_at)))
      "pending deal names a confirmer or a confirmation time"
  }
)

.tc_problems <- function(code, id, detail) {
  if (length(detail)) sprintf("%s: deal %s: %s", code, id, detail) else character(0)
}

# Returns character(0) for a valid catalog, else one "code: deal id: detail" per problem.
validate_trade_catalog <- function(catalog, team_codes, player_ids) {
  if (!.tc_object(catalog, c("schema_version", "deals")) ||
      !.tc_whole(catalog$schema_version) || catalog$schema_version != TC_SCHEMA_VERSION || !.tc_array(catalog$deals)) {
    return(sprintf("shape: catalog needs schema_version %d and a deals array", TC_SCHEMA_VERSION))
  }
  ctx <- list(team_codes = team_codes, player_ids = player_ids)
  ids <- vapply(catalog$deals, function(d) if (is.list(d) && .tc_string(d[["id"]])) d[["id"]] else "?",
                character(1))
  out <- .tc_problems("duplicate_id", unique(ids[duplicated(ids) & ids != "?"]), "id used more than once")
  for (i in seq_along(catalog$deals)) {
    d <- catalog$deals[[i]]
    bad_shape <- .tc_rule_shape(d)
    if (length(bad_shape)) {
      out <- c(out, .tc_problems("shape", ids[i], bad_shape))
      next
    }
    for (code in names(TC_DEAL_RULES)) {
      out <- c(out, .tc_problems(code, ids[i], TC_DEAL_RULES[[code]](d, ctx)))
    }
  }
  out
}
