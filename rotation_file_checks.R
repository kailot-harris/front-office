# ==============================================================================
# rotation_file_checks.R
# NBA_analytics#305 (R6), part of the rotation analysis epic #294.
#
#   validate_rotation_files(dir) -> character vector of problems (empty = valid)
#
# The R-side check of the rotation files under web/public/data/rotations/
# (docs/rotations_contract.md). Two callers use it:
#   * build_rotation_dataset.R validates every team's freshly built files in
#     a temporary directory BEFORE they replace the published ones, so a bad
#     build never reaches the published directory;
#   * tools/publish_web.R assertion R validates whatever is published.
#
# The zod schemas (web/tests/contracts/schemas.ts) and rotationInvariants.ts
# stay the authority in the web tests (rotation-files.test.ts also checks the
# published directory). This helper mirrors the parts the gate needs:
#   * top-level keys of every file kind (exact set, as `.strict()` does) and
#     their types; the keys of every card / also-passed / near-qualifying
#     entry; per-stint lineup size and positive minutes;
#   * team and season agree with the file name; cards, map and index carry
#     the current season. Stints are published for the current season only
#     (build_rotation_dataset.R deletes a team's other-season stints after
#     its current-season publish), but a stints file of another season is
#     not a problem here: a team whose stage run failed keeps its old files,
#     and that must not block the publish;
#   * cards: at most ROTATION_MAX_CARDS, at most ROTATION_MAX_CARDS_PER_PAIR
#     per pair, only Impact stats in cards / also_passed / near_qualifying,
#     every card and also-passed entry has passed_fdr true, an interval that
#     excludes zero with the estimate inside it, and minutes at or above its
#     floor; unavailable_reason null exactly when there is a card;
#   * stints: every per-stint and per-game invariant of stintViolations() in
#     rotationInvariants.ts: the stint's game is in games[] with the same date
#     and opponent, unique stint ids, period within the game, clock inside the
#     period with minutes equal to the clock span, five distinct rostered
#     players with player_counts in lineup order, makes <= attempts (players
#     and opponent), team and opponent points equal the counted points,
#     team_margin = team_points - opponent_points, assists <= made shots,
#     oreb <= oreb_chances <= missed field goals, dreb <= dreb_chances <=
#     opponent missed field goals; per game, stint minutes add up to the game
#     length and stint points to the final score;
#   * estimates (<team>_estimates.json, ranked-estimates spec of #294):
#     minutes_options / minutes_default equal ROTATION_ESTIMATE_MINUTES_*;
#     one options[] entry per option in that order; per row the key set,
#     finite numbers, minutes at or above the option, the estimate inside its
#     interval, clear_of_zero == the interval excludes zero, stat_category
#     from config, p_adjusted null exactly for Style rows and in
#     [p_value, 1] otherwise, strong == Impact and p_adjusted <= fdr_q and
#     clear_of_zero (so strong implies clear_of_zero), no duplicate pair x
#     stat; tests / clear_of_zero / strong counts agree with the rows. With
#     the team's cards file in the same directory: every card and
#     also-passed entry appears, with the same minutes, in every option it
#     clears, and a pair's minutes agree between the two files;
#   * map: 48 share values per player, one margin entry per game minute;
#   * index: the 30 teams, pilot_active only for teams in ROTATION_PILOT_TEAMS
#     (the teams with live rotation pages), seasons[0] == current_season. A
#     subset, not an exact match: an index written before a team was added
#     (or kept when the index unit fails) lists fewer active teams, and that
#     must not block the publish while the stage catches up.
# Where the two differ: the cards file carries no adjusted p-value, so "the
# adjusted p is at most fdr_q" is checked as passed_fdr == true (the exporter
# sets it only when the adjusted p is at most fdr_q and the interval excludes
# zero). The zod side checks more per-field detail (digit-string ids, nested
# strict objects); this side adds the
# two content guards below, which zod does not have.
#
# Content guards, on every string value in every file:
#   * synthetic-data guard: no test-fixture markers. The contract fixtures in
#     web/tests/fixtures/rotations/ name players "Test Guard One" and so on
#     and use reserved ids (players 9000001.. and 9100001.., games
#     900000001..). A string that starts with "test " (any case) or is one of
#     those reserved ids is a problem. fixture_guard = FALSE turns this guard
#     off; only the R tests do that, to run the structural checks on those
#     same fixtures. The pipeline stage and the publish gate always run it.
#   * betting terms: none of ROTATION_BETTING_TERMS as a whole word.
# ==============================================================================

if (!exists("ROTATION_MAX_CARDS") && file.exists("config.R")) source("config.R")
if (!exists("ROTATION_MAX_CARDS"))          ROTATION_MAX_CARDS <- 9
if (!exists("ROTATION_MAX_CARDS_PER_PAIR")) ROTATION_MAX_CARDS_PER_PAIR <- 3
# The 30 team codes and the teams with live rotation pages (all of them); the
# canonical list is ROTATION_ALL_TEAMS in config.R.
if (!exists("ROTATION_ALL_TEAMS")) {
  ROTATION_ALL_TEAMS <- c("ATL", "BOS", "BKN", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GSW",
                          "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NOP", "NYK",
                          "OKC", "ORL", "PHI", "PHX", "POR", "SAC", "SAS", "TOR", "UTA", "WAS")
}
if (!exists("ROTATION_PILOT_TEAMS"))        ROTATION_PILOT_TEAMS <- ROTATION_ALL_TEAMS
if (!exists("ROTATION_ESTIMATE_MINUTES_OPTIONS")) {
  ROTATION_ESTIMATE_MINUTES_OPTIONS <- local({ low <- 100; mid <- 250; high <- 450; c(low, mid, high) })
}
if (!exists("ROTATION_ESTIMATE_MINUTES_DEFAULT")) ROTATION_ESTIMATE_MINUTES_DEFAULT <- 250
if (!exists("ROTATION_LEAGUE_TOP_N"))             ROTATION_LEAGUE_TOP_N <- 8L

# The guard's own term list (the only place these words belong in this file).
ROTATION_BETTING_TERMS <- c("odds", "spread", "spreads", "lines", "picks", "wager", "wagers",
                            "bet", "bets", "betting")
ROTATION_BETTING_RE <- sprintf("\\b(%s)\\b", paste(ROTATION_BETTING_TERMS, collapse = "|"))

# Reserved ids of the contract fixtures (docs/rotations_contract.md, "Test-only
# fixtures"); real ESPN athlete and game ids never fall in these ranges.
ROTATION_FIXTURE_ID_RE <- "^(9[01]000[0-9]{2}|9000000[0-9]{2})$"

ROTATION_CHECK_STATS <- c("net_rating", "off_rating", "def_rating", "ast_rate", "ts_pct",
                          "shot_mix", "tov_rate", "oreb_rate", "dreb_rate", "usage",
                          "opp_efg_pct")
ROTATION_CHECK_TEAMS <- ROTATION_ALL_TEAMS

.rfc_keys <- list(
  stints = c("team", "season", "generated_at", "players", "games", "stints"),
  cards  = c("team", "season", "generated_at", "fdr_q", "bootstrap_n", "floors", "cards",
             "also_passed", "near_qualifying", "unavailable_reason"),
  map    = c("team", "season", "generated_at", "players", "games"),
  index  = c("generated_at", "current_season", "seasons", "teams"),
  card   = c("rank", "player_a_id", "player_a_name", "player_b_id", "player_b_name", "stat",
             "adjusted", "raw", "interval_low", "interval_high", "minutes", "possessions",
             "passed_fdr", "explorer"),
  estimates = c("team", "season", "generated_at", "fdr_q", "fdr_method", "bootstrap_n",
                "minutes_options", "minutes_default", "options"),
  option = c("min_minutes", "tests", "dropped", "clear_of_zero", "strong", "estimates"),
  estimate = c("player_a_id", "player_a_name", "player_b_id", "player_b_name", "stat", "stat_category",
               "raw", "adjusted", "interval_low", "interval_high", "se", "p_value", "p_adjusted",
               "minutes", "possessions", "clear_of_zero", "strong"),
  league_estimates = c("generated_at", "season", "top_n", "minutes_options", "minutes_default",
                       "missing_teams", "options"),
  league_option    = c("min_minutes", "stats"),
  league_bucket    = c("total_clear", "rows"),
  league_row       = c("team", "player_a_id", "player_a_name", "player_b_id", "player_b_name",
                       "stat", "stat_category", "raw", "adjusted", "interval_low", "interval_high",
                       "se", "p_value", "p_adjusted", "clear_of_zero", "strong", "minutes", "possessions"),
  near   = c("player_a_id", "player_a_name", "player_b_id", "player_b_name", "stat", "minutes",
             "minutes_needed")
)

.rfc_label <- function(season) sprintf("%d-%02d", as.integer(season) - 1L, as.integer(season) %% 100L)
.rfc_current <- function() .rfc_label(if (exists("CURRENT_SEASON")) CURRENT_SEASON else 2027L)

# Impact stats: those whose ROTATION_STAT_CATEGORY_<STAT> is "impact".
.rfc_impact_stats <- function() {
  cat_of <- vapply(ROTATION_CHECK_STATS, function(s)
    as.character(get0(paste0("ROTATION_STAT_CATEGORY_", toupper(s)), ifnotfound = NA_character_)),
    character(1))
  if (anyNA(cat_of)) stop("rotation_file_checks: a ROTATION_STAT_CATEGORY_<STAT> constant is missing (config.R)")
  ROTATION_CHECK_STATS[cat_of == "impact"]
}

.rfc_str1 <- function(x) is.character(x) && length(x) == 1L && !is.na(x)
.rfc_num1 <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x)
.rfc_utc <- function(x) .rfc_str1(x) && grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?Z$", x)
.rfc_season <- function(x) .rfc_str1(x) && grepl("^[0-9]{4}-[0-9]{2}$", x)
.rfc_game_minutes <- function(periods) 48 + 5 * max(0, periods - 4)

# Key-set problems for one object (exact set, like zod's .strict()).
.rfc_key_problems <- function(obj, want, where) {
  if (!is.list(obj) || (length(obj) && is.null(names(obj)))) return(sprintf("%s is not an object", where))
  have <- names(obj)
  c(if (length(setdiff(want, have))) sprintf("%s lacks %s", where, paste(setdiff(want, have), collapse = ", ")),
    if (length(setdiff(have, want))) sprintf("%s has unexpected key(s) %s", where, paste(setdiff(have, want), collapse = ", ")))
}

# Every string value in a parsed JSON tree (names are keys, not values).
.rfc_strings <- function(x) {
  if (is.character(x)) return(x[!is.na(x)])
  if (is.list(x)) return(unlist(lapply(x, .rfc_strings), use.names = FALSE))
  character(0)
}

# Content guards on one parsed file. Returns problems.
rotation_content_problems <- function(obj, file, fixture_guard = TRUE) {
  s <- unique(.rfc_strings(obj))
  low <- tolower(s)
  out <- character(0)
  flagged <- s[grepl(ROTATION_BETTING_RE, low, perl = TRUE)]
  if (length(flagged)) out <- c(out, sprintf("%s: betting term in %d string value(s), e.g. \"%s\"",
                                         file, length(flagged), substr(flagged[1], 1L, 80L)))
  if (isTRUE(fixture_guard)) {
    fx <- s[startsWith(low, "test ") | grepl(ROTATION_FIXTURE_ID_RE, s)]
    if (length(fx)) out <- c(out, sprintf("%s: test-fixture marker in %d string value(s), e.g. \"%s\"",
                                          file, length(fx), substr(fx[1], 1L, 80L)))
  }
  out
}

# Per-stint and per-game invariants of a stints file, the same rules as
# stintViolations() in web/tests/contracts/rotationInvariants.ts (messages use
# its wording). Returns problems without the file name.
`%or%` <- function(a, b) if (is.null(a)) b else a
.rfc_n0 <- function(x) if (.rfc_num1(x)) x else NA_real_
.rfc_stint_invariant_problems <- function(j) {
  v <- character(0)
  roster <- vapply(j$players, function(pl) as.character(pl$player_id %or% NA_character_), character(1))
  games <- list()
  for (g in j$games) games[[as.character(g$game_id)]] <- g
  mins <- list(); pts <- list(); ids <- character(0)
  for (s in j$stints) {
    id <- format(s$stint_id)
    gid <- as.character(s$game_id %or% "")
    g <- games[[gid]]
    if (is.null(g)) { v <- c(v, sprintf("%s: game %s not in games[]", id, gid)); next }
    if (id %in% ids) v <- c(v, sprintf("%s: duplicate stint_id", id))
    ids <- c(ids, id)
    if (!identical(s$game_date, g$game_date) || !identical(s$opponent, g$opponent))
      v <- c(v, sprintf("%s: date/opponent differ from games[]", id))
    per <- .rfc_n0(s$period); st <- .rfc_n0(s$start_clock); en <- .rfc_n0(s$end_clock); mn <- .rfc_n0(s$minutes)
    if (anyNA(c(per, st, en, mn))) { v <- c(v, sprintf("%s: period, clock and minutes must be numbers", id)); next }
    if (per > g$periods) v <- c(v, sprintf("%s: period %s > game periods %s", id, per, g$periods))
    p_start <- if (per <= 4) (per - 1) * 720 else 2880 + (per - 5) * 300
    p_end <- p_start + if (per <= 4) 720 else 300
    if (!(st >= p_start && en <= p_end && en > st))
      v <- c(v, sprintf("%s: clock %s-%s outside period %s", id, st, en, per))
    if (abs(mn - (en - st) / 60) > 0.001) v <- c(v, sprintf("%s: minutes != clock span", id))
    lu <- vapply(s$lineup, function(x) as.character(x %or% NA_character_), character(1))
    if (length(unique(lu)) != 5L || anyNA(lu)) v <- c(v, sprintf("%s: lineup not 5 distinct players", id))
    for (i in seq_along(lu)) {
      if (!(lu[i] %in% roster)) v <- c(v, sprintf("%s: %s not in players[]", id, lu[i]))
      pc_id <- if (i <= length(s$player_counts)) s$player_counts[[i]]$player_id else NULL
      if (!identical(as.character(pc_id %or% NA_character_), lu[i]))
        v <- c(v, sprintf("%s: player_counts[%d] is not lineup[%d]", id, i - 1L, i - 1L))
    }
    tot <- function(k) sum(vapply(s$player_counts, function(pc) .rfc_n0(pc[[k]]), numeric(1)))
    for (pcn in s$player_counts) {
      n <- function(k) .rfc_n0(pcn[[k]])
      if (isTRUE(n("fgm_rim") > n("fga_rim") || n("fgm_mid") > n("fga_mid") ||
                 n("fgm_three") > n("fga_three") || n("ftm") > n("fta")))
        v <- c(v, sprintf("%s: %s makes exceed attempts", id, format(pcn$player_id)))
    }
    fgm <- tot("fgm_rim") + tot("fgm_mid") + tot("fgm_three")
    misses <- tot("fga_rim") + tot("fga_mid") + tot("fga_three") - fgm
    team_pts <- 2 * (tot("fgm_rim") + tot("fgm_mid")) + 3 * tot("fgm_three") + tot("ftm")
    o <- lapply(s$opponent_shooting, .rfc_n0)
    on <- function(k) if (is.null(o[[k]])) NA_real_ else o[[k]]
    if (isTRUE(on("fgm") > on("fga") || on("fg3m") > on("fg3a") || on("fg3a") > on("fga") ||
               on("fg3m") > on("fgm") || on("ftm") > on("fta")))
      v <- c(v, sprintf("%s: opponent makes exceed attempts", id))
    opp_pts <- 2 * (on("fgm") - on("fg3m")) + 3 * on("fg3m") + on("ftm")
    tp <- .rfc_n0(s$team_points); op <- .rfc_n0(s$opponent_points); tm <- .rfc_n0(s$team_margin)
    if (!isTRUE(team_pts == tp)) v <- c(v, sprintf("%s: team_points %s != counted %s", id, format(tp), format(team_pts)))
    if (!isTRUE(opp_pts == op)) v <- c(v, sprintf("%s: opponent_points %s != counted %s", id, format(op), format(opp_pts)))
    if (!isTRUE(tm == tp - op)) v <- c(v, sprintf("%s: team_margin is not this team's side", id))
    if (!isTRUE(tot("ast") <= fgm)) v <- c(v, sprintf("%s: assists exceed made shots", id))
    oc <- .rfc_n0(s$oreb_chances); dc <- .rfc_n0(s$dreb_chances)
    if (!isTRUE(tot("oreb") <= oc && oc <= misses)) v <- c(v, sprintf("%s: oreb/oreb_chances inconsistent", id))
    if (!isTRUE(tot("dreb") <= dc && dc <= on("fga") - on("fgm"))) v <- c(v, sprintf("%s: dreb/dreb_chances inconsistent", id))
    mins[[gid]] <- (mins[[gid]] %or% 0) + mn
    pts[[gid]] <- (pts[[gid]] %or% numeric(2)) + c(if (is.na(tp)) 0 else tp, if (is.na(op)) 0 else op)
  }
  for (g in j$games) {
    gid <- as.character(g$game_id)
    want <- .rfc_game_minutes(g$periods)
    got <- mins[[gid]] %or% 0
    if (abs(got - want) > 0.01)
      v <- c(v, sprintf("game %s: stint minutes %s != game length %s", gid, format(round(got, 3)), format(want)))
    gp <- pts[[gid]] %or% numeric(2)
    if (!isTRUE(gp[1] == g$team_points && gp[2] == g$opponent_points))
      v <- c(v, sprintf("game %s: stint points %s-%s != final %s-%s", gid, gp[1], gp[2],
                        format(g$team_points), format(g$opponent_points)))
  }
  v
}

.rfc_check_stints <- function(j, file, team, season) {
  p <- .rfc_key_problems(j, .rfc_keys$stints, file)
  if (length(p)) return(p)
  p <- c(
    if (!identical(j$team, team)) sprintf("%s: team %s does not match the file name", file, format(j$team)),
    if (!identical(j$season, season)) sprintf("%s: season %s does not match the file name", file, format(j$season)),
    if (!.rfc_utc(j$generated_at)) sprintf("%s: generated_at is not a UTC ISO-8601 time", file),
    if (!is.list(j$players) || length(j$players) < 5L) sprintf("%s: players must list at least 5 players", file),
    if (!is.list(j$games) || !length(j$games)) sprintf("%s: games is empty", file),
    if (!is.list(j$stints)) sprintf("%s: stints is not an array", file))
  if (length(p)) return(p)
  bad_player <- vapply(j$players, function(pl) !.rfc_str1(pl$player_id) || !.rfc_str1(pl$player_name) ||
                         nchar(pl$player_name) < 2L, logical(1))
  if (any(bad_player)) p <- c(p, sprintf("%s: %d player row(s) without a player_id and name", file, sum(bad_player)))
  sp <- .rfc_stint_invariant_problems(j)
  if (length(sp)) {
    shown <- head(sp, 10L)
    p <- c(p, sprintf("%s: %s", file, shown),
           if (length(sp) > length(shown)) sprintf("%s: ... and %d more stint problem(s)", file, length(sp) - length(shown)))
  }
  p
}

.rfc_check_card_rows <- function(rows, what, file, floors, impact) {
  p <- character(0)
  for (i in seq_along(rows)) {
    r <- rows[[i]]
    where <- sprintf("%s: %s[%d]", file, what, i)
    kp <- .rfc_key_problems(r, .rfc_keys$card, where)
    if (length(kp)) { p <- c(p, kp); next }
    if (!(.rfc_str1(r$stat) && r$stat %in% impact)) { p <- c(p, sprintf("%s: stat %s is not an Impact stat", where, format(r$stat))); next }
    if (!all(vapply(list(r$adjusted, r$raw, r$interval_low, r$interval_high, r$minutes), .rfc_num1, logical(1)))) {
      p <- c(p, sprintf("%s: adjusted, raw, interval and minutes must be finite numbers", where)); next
    }
    if (!isTRUE(r$passed_fdr)) p <- c(p, sprintf("%s: passed_fdr is not true", where))
    if (!(r$interval_low > 0 || r$interval_high < 0)) p <- c(p, sprintf("%s: interval [%s, %s] does not exclude zero", where, r$interval_low, r$interval_high))
    if (r$adjusted < r$interval_low || r$adjusted > r$interval_high) p <- c(p, sprintf("%s: adjusted is outside its interval", where))
    fl <- floors[[r$stat]]
    if (.rfc_num1(fl) && r$minutes < fl) p <- c(p, sprintf("%s: %s minutes under the %s floor of %s", where, r$minutes, r$stat, fl))
  }
  p
}

.rfc_check_cards <- function(j, file, team, impact) {
  p <- .rfc_key_problems(j, .rfc_keys$cards, file)
  if (length(p)) return(p)
  cur <- .rfc_current()
  p <- c(
    if (!identical(j$team, team)) sprintf("%s: team %s does not match the file name", file, format(j$team)),
    if (!identical(j$season, cur)) sprintf("%s: season %s is not the current season %s", file, format(j$season), cur),
    if (!.rfc_utc(j$generated_at)) sprintf("%s: generated_at is not a UTC ISO-8601 time", file),
    if (!(.rfc_num1(j$fdr_q) && j$fdr_q > 0 && j$fdr_q <= 1)) sprintf("%s: fdr_q is not a probability", file),
    if (!(.rfc_num1(j$bootstrap_n) && j$bootstrap_n >= 1 && j$bootstrap_n == round(j$bootstrap_n))) sprintf("%s: bootstrap_n is not a positive integer", file),
    .rfc_key_problems(j$floors, ROTATION_CHECK_STATS, paste0(file, ": floors")),
    if (!is.list(j$cards) || !is.list(j$also_passed) || !is.list(j$near_qualifying)) sprintf("%s: cards, also_passed and near_qualifying must be arrays", file))
  if (length(p)) return(p)
  if (!all(vapply(j$floors, .rfc_num1, logical(1)))) return(sprintf("%s: every floor must be a number", file))

  if (length(j$cards) > ROTATION_MAX_CARDS) {
    p <- c(p, sprintf("%s: %d cards, more than ROTATION_MAX_CARDS (%d)", file, length(j$cards), ROTATION_MAX_CARDS))
  }
  p <- c(p, .rfc_check_card_rows(j$cards, "cards", file, j$floors, impact),
         .rfc_check_card_rows(j$also_passed, "also_passed", file, j$floors, impact))
  pair <- vapply(j$cards, function(r) paste(sort(c(as.character(r$player_a_id), as.character(r$player_b_id))), collapse = "|"),
                 character(1))
  per_pair <- table(pair)
  if (any(per_pair > ROTATION_MAX_CARDS_PER_PAIR)) {
    p <- c(p, sprintf("%s: pair %s has %d cards, more than ROTATION_MAX_CARDS_PER_PAIR (%d)", file,
                      names(per_pair)[which.max(per_pair)], max(per_pair), ROTATION_MAX_CARDS_PER_PAIR))
  }
  for (i in seq_along(j$near_qualifying)) {
    r <- j$near_qualifying[[i]]
    where <- sprintf("%s: near_qualifying[%d]", file, i)
    kp <- .rfc_key_problems(r, .rfc_keys$near, where)
    if (length(kp)) { p <- c(p, kp); next }
    if (!(.rfc_str1(r$stat) && r$stat %in% impact)) p <- c(p, sprintf("%s: stat %s is not an Impact stat", where, format(r$stat)))
    if (!(.rfc_num1(r$minutes_needed) && r$minutes_needed > 0)) p <- c(p, sprintf("%s: minutes_needed must be positive", where))
  }
  has_reason <- .rfc_str1(j$unavailable_reason) && nchar(j$unavailable_reason) >= 5L
  if (length(j$cards) && !is.null(j$unavailable_reason)) p <- c(p, sprintf("%s: unavailable_reason must be null when there are cards", file))
  if (!length(j$cards) && !has_reason) p <- c(p, sprintf("%s: no cards and no unavailable_reason", file))
  p
}

.rfc_cat_of <- function(stat) as.character(get0(paste0("ROTATION_STAT_CATEGORY_", toupper(stat)), ifnotfound = NA_character_))
.rfc_bool1 <- function(x) is.logical(x) && length(x) == 1L && !is.na(x)
.rfc_pair <- function(r) paste(sort(c(as.character(r$player_a_id), as.character(r$player_b_id))), collapse = "|")

.rfc_check_estimates <- function(j, file, team) {
  p <- .rfc_key_problems(j, .rfc_keys$estimates, file)
  if (length(p)) return(p)
  cur <- .rfc_current()
  opts <- suppressWarnings(as.numeric(unlist(j$minutes_options)))
  p <- c(
    if (!identical(j$team, team)) sprintf("%s: team %s does not match the file name", file, format(j$team)),
    if (!identical(j$season, cur)) sprintf("%s: season %s is not the current season %s", file, format(j$season), cur),
    if (!.rfc_utc(j$generated_at)) sprintf("%s: generated_at is not a UTC ISO-8601 time", file),
    if (!(.rfc_num1(j$fdr_q) && j$fdr_q > 0 && j$fdr_q <= 1)) sprintf("%s: fdr_q is not a probability", file),
    if (!.rfc_str1(j$fdr_method)) sprintf("%s: fdr_method is not a string", file),
    if (!(.rfc_num1(j$bootstrap_n) && j$bootstrap_n >= 1 && j$bootstrap_n == round(j$bootstrap_n))) sprintf("%s: bootstrap_n is not a positive integer", file),
    if (!identical(opts, as.numeric(ROTATION_ESTIMATE_MINUTES_OPTIONS)))
      sprintf("%s: minutes_options %s is not ROTATION_ESTIMATE_MINUTES_OPTIONS", file, paste(format(opts), collapse = ",")),
    if (!(.rfc_num1(j$minutes_default) && j$minutes_default == ROTATION_ESTIMATE_MINUTES_DEFAULT))
      sprintf("%s: minutes_default is not ROTATION_ESTIMATE_MINUTES_DEFAULT", file),
    if (!is.list(j$options) || length(j$options) != length(ROTATION_ESTIMATE_MINUTES_OPTIONS))
      sprintf("%s: options must have one entry per minutes option", file))
  if (length(p)) return(p)
  for (oi in seq_along(j$options)) {
    o <- j$options[[oi]]
    ow <- sprintf("%s: options[%d]", file, oi)
    kp <- .rfc_key_problems(o, .rfc_keys$option, ow)
    if (length(kp)) { p <- c(p, kp); next }
    if (!(.rfc_num1(o$min_minutes) && o$min_minutes == ROTATION_ESTIMATE_MINUTES_OPTIONS[oi])) {
      p <- c(p, sprintf("%s: min_minutes is not minutes_options[%d]", ow, oi)); next
    }
    if (!all(vapply(list(o$tests, o$dropped, o$clear_of_zero, o$strong), function(x) .rfc_num1(x) && x >= 0 && x == round(x), logical(1))) ||
        !is.list(o$estimates)) {
      p <- c(p, sprintf("%s: tests, dropped, clear_of_zero and strong must be counts and estimates an array", ow)); next
    }
    n_imp <- 0L; n_clear <- 0L; n_strong <- 0L; seen <- character(0)
    for (k in seq_along(o$estimates)) {
      r <- o$estimates[[k]]
      w <- sprintf("%s.estimates[%d]", ow, k)
      kp <- .rfc_key_problems(r, .rfc_keys$estimate, w)
      if (length(kp)) { p <- c(p, kp); next }
      if (!(.rfc_str1(r$stat) && r$stat %in% ROTATION_CHECK_STATS)) { p <- c(p, sprintf("%s: unknown stat %s", w, format(r$stat))); next }
      if (!all(vapply(list(r$raw, r$adjusted, r$interval_low, r$interval_high, r$se, r$p_value, r$minutes, r$possessions), .rfc_num1, logical(1))) ||
          !.rfc_bool1(r$clear_of_zero) || !.rfc_bool1(r$strong) ||
          !all(vapply(list(r$player_a_id, r$player_a_name, r$player_b_id, r$player_b_name), .rfc_str1, logical(1)))) {
        p <- c(p, sprintf("%s: field types are wrong", w)); next
      }
      key <- paste(.rfc_pair(r), r$stat)
      if (key %in% seen) p <- c(p, sprintf("%s: duplicate pair and stat", w))
      seen <- c(seen, key)
      cat_ <- .rfc_cat_of(r$stat)
      if (!identical(r$stat_category, cat_)) p <- c(p, sprintf("%s: stat_category %s is not %s", w, format(r$stat_category), cat_))
      if (r$minutes < o$min_minutes) p <- c(p, sprintf("%s: %s minutes under the option's %s", w, r$minutes, o$min_minutes))
      if (r$adjusted < r$interval_low || r$adjusted > r$interval_high) p <- c(p, sprintf("%s: adjusted is outside its interval", w))
      if (!(r$se > 0)) p <- c(p, sprintf("%s: se must be positive", w))
      if (!(r$p_value >= 0 && r$p_value <= 1)) p <- c(p, sprintf("%s: p_value is not a probability", w))
      clear <- r$interval_low > 0 || r$interval_high < 0
      if (!identical(r$clear_of_zero, clear)) p <- c(p, sprintf("%s: clear_of_zero disagrees with the interval", w))
      if (identical(cat_, "impact")) {
        n_imp <- n_imp + 1L
        if (!(.rfc_num1(r$p_adjusted) && r$p_adjusted >= r$p_value - 1e-12 && r$p_adjusted <= 1)) {
          p <- c(p, sprintf("%s: p_adjusted must be in [p_value, 1] for an Impact row", w))
        } else if (!identical(r$strong, clear && r$p_adjusted <= j$fdr_q)) {
          p <- c(p, sprintf("%s: strong disagrees with the card rule (p_adjusted <= fdr_q and clear of zero)", w))
        }
      } else {
        if (!is.null(r$p_adjusted)) p <- c(p, sprintf("%s: p_adjusted must be null for a Style row", w))
        if (isTRUE(r$strong)) p <- c(p, sprintf("%s: a Style row cannot be strong", w))
      }
      if (isTRUE(r$strong) && !isTRUE(r$clear_of_zero)) p <- c(p, sprintf("%s: strong without clear_of_zero", w))
      n_clear <- n_clear + isTRUE(r$clear_of_zero); n_strong <- n_strong + isTRUE(r$strong)
    }
    if (o$clear_of_zero != n_clear) p <- c(p, sprintf("%s: clear_of_zero count %s != %d rows", ow, o$clear_of_zero, n_clear))
    if (o$strong != n_strong) p <- c(p, sprintf("%s: strong count %s != %d rows", ow, o$strong, n_strong))
    # tests counts every Impact test; dropped rows (any category) are left out.
    if (o$tests < n_imp || o$tests > n_imp + o$dropped)
      p <- c(p, sprintf("%s: tests %s inconsistent with %d Impact rows and %s dropped", ow, o$tests, n_imp, o$dropped))
  }
  p
}

# Cross-file check of one team's estimates against its cards (both parsed).
rotation_estimates_vs_cards <- function(est, cards, file) {
  p <- character(0)
  if (!is.list(est$options) || !is.list(cards$cards)) return(p)
  mins <- list()
  for (o in est$options) for (r in o$estimates) mins[[.rfc_pair(r)]] <- r$minutes
  for (r in c(cards$cards, cards$also_passed)) {
    pk <- .rfc_pair(r)
    if (!is.null(mins[[pk]]) && !isTRUE(abs(mins[[pk]] - r$minutes) < 0.011))
      p <- c(p, sprintf("%s: pair %s has %s minutes, the cards file %s", file, pk, mins[[pk]], r$minutes))
    for (o in est$options) {
      if (!(.rfc_num1(o$min_minutes) && .rfc_num1(r$minutes)) || r$minutes < o$min_minutes) next
      hit <- Filter(function(e) identical(.rfc_pair(e), pk) && identical(e$stat, r$stat), o$estimates)
      if (!length(hit)) p <- c(p, sprintf("%s: card %s %s is missing from the %s-minute option", file, pk, format(r$stat), o$min_minutes))
    }
  }
  p
}

.rfc_check_map <- function(j, file, team) {
  p <- .rfc_key_problems(j, .rfc_keys$map, file)
  if (length(p)) return(p)
  cur <- .rfc_current()
  p <- c(
    if (!identical(j$team, team)) sprintf("%s: team %s does not match the file name", file, format(j$team)),
    if (!identical(j$season, cur)) sprintf("%s: season %s is not the current season %s", file, format(j$season), cur),
    if (!.rfc_utc(j$generated_at)) sprintf("%s: generated_at is not a UTC ISO-8601 time", file),
    if (!is.list(j$players) || !is.list(j$games) || !length(j$games)) sprintf("%s: players and a non-empty games array are required", file))
  if (length(p)) return(p)
  bad_share <- vapply(j$players, function(pl) length(pl$share) != 48L, logical(1))
  if (any(bad_share)) p <- c(p, sprintf("%s: %d player(s) without 48 share values", file, sum(bad_share)))
  for (g in j$games) {
    want <- .rfc_game_minutes(g$periods)
    if (length(g$margin) != want) {
      p <- c(p, sprintf("%s: game %s has %d margin entries, want %s", file, format(g$game_id), length(g$margin), want))
      break
    }
  }
  p
}

.rfc_check_index <- function(j, file) {
  p <- .rfc_key_problems(j, .rfc_keys$index, file)
  if (length(p)) return(p)
  cur <- .rfc_current()
  teams <- vapply(j$teams, function(t) if (.rfc_str1(t$team)) t$team else NA_character_, character(1))
  active <- vapply(j$teams, function(t) isTRUE(t$pilot_active), logical(1))
  seasons <- unlist(j$seasons)
  c(
    if (!.rfc_utc(j$generated_at)) sprintf("%s: generated_at is not a UTC ISO-8601 time", file),
    if (!identical(j$current_season, cur)) sprintf("%s: current_season %s is not %s", file, format(j$current_season), cur),
    if (!length(seasons) || !all(vapply(seasons, .rfc_season, logical(1))) || !identical(seasons[1], j$current_season))
      sprintf("%s: seasons must be season labels with the current season first", file),
    if (length(teams) != 30L || anyNA(teams) || anyDuplicated(teams) || !setequal(teams, ROTATION_CHECK_TEAMS))
      sprintf("%s: teams must be the 30 distinct team codes (found %d)", file, length(teams)),
    if (!all(teams[active] %in% ROTATION_PILOT_TEAMS))
      sprintf("%s: pilot_active is true for team(s) without live rotation pages: %s", file,
              paste(setdiff(teams[active], ROTATION_PILOT_TEAMS), collapse = ", ")))
}

.rfc_check_league_estimates <- function(j, file) {
  p <- .rfc_key_problems(j, .rfc_keys$league_estimates, file)
  if (length(p)) return(p)
  cur <- .rfc_current()
  opts <- suppressWarnings(as.numeric(unlist(j$minutes_options)))
  mt_raw <- j$missing_teams
  mt_ok <- is.list(mt_raw) && all(vapply(mt_raw, .rfc_str1, logical(1)))
  mt <- if (mt_ok) vapply(mt_raw, as.character, character(1)) else character(0)
  p <- c(
    if (!.rfc_utc(j$generated_at)) sprintf("%s: generated_at is not a UTC ISO-8601 time", file),
    if (!identical(j$season, cur)) sprintf("%s: season %s is not the current season %s", file, format(j$season), cur),
    if (!(.rfc_num1(j$top_n) && j$top_n == ROTATION_LEAGUE_TOP_N && j$top_n == round(j$top_n)))
      sprintf("%s: top_n must be %d", file, ROTATION_LEAGUE_TOP_N),
    if (!is.list(j$minutes_options) || !identical(opts, as.numeric(ROTATION_ESTIMATE_MINUTES_OPTIONS)))
      sprintf("%s: minutes_options %s is not ROTATION_ESTIMATE_MINUTES_OPTIONS", file, paste(format(opts), collapse = ",")),
    if (!(.rfc_num1(j$minutes_default) && j$minutes_default == ROTATION_ESTIMATE_MINUTES_DEFAULT))
      sprintf("%s: minutes_default is not ROTATION_ESTIMATE_MINUTES_DEFAULT", file),
    if (!mt_ok) {
      sprintf("%s: missing_teams must be an array of team codes", file)
    } else {
      c(
        if (any(!(mt %in% ROTATION_CHECK_TEAMS)))
          sprintf("%s: missing_teams contains invalid team code(s): %s", file, paste(setdiff(mt, ROTATION_CHECK_TEAMS), collapse = ", ")),
        if (anyDuplicated(mt))
          sprintf("%s: missing_teams contains duplicate team codes", file),
        if (!identical(mt, sort(mt)))
          sprintf("%s: missing_teams must be sorted", file)
      )
    },
    if (!is.list(j$options) || length(j$options) != length(ROTATION_ESTIMATE_MINUTES_OPTIONS))
      sprintf("%s: options must have one entry per minutes option", file)
  )
  if (length(p)) return(p)

  for (oi in seq_along(j$options)) {
    o <- j$options[[oi]]
    ow <- sprintf("%s: options[%d]", file, oi)
    kp <- .rfc_key_problems(o, .rfc_keys$league_option, ow)
    if (length(kp)) { p <- c(p, kp); next }
    if (!(.rfc_num1(o$min_minutes) && o$min_minutes == ROTATION_ESTIMATE_MINUTES_OPTIONS[oi])) {
      p <- c(p, sprintf("%s: min_minutes is not minutes_options[%d]", ow, oi)); next
    }
    sp <- .rfc_key_problems(o$stats, ROTATION_CHECK_STATS, paste0(ow, ".stats"))
    if (length(sp)) { p <- c(p, sp); next }
    if (!identical(names(o$stats), ROTATION_CHECK_STATS)) {
      p <- c(p, sprintf("%s.stats: keys are not in contract stat order", ow))
    }
    for (st in ROTATION_CHECK_STATS) {
      b <- o$stats[[st]]
      bw <- sprintf("%s.stats.%s", ow, st)
      bp <- .rfc_key_problems(b, .rfc_keys$league_bucket, bw)
      if (length(bp)) { p <- c(p, bp); next }
      if (!(.rfc_num1(b$total_clear) && b$total_clear >= 0 && b$total_clear == round(b$total_clear)) ||
          !is.list(b$rows)) {
        p <- c(p, sprintf("%s: total_clear must be a non-negative integer and rows an array", bw)); next
      }
      n_rows <- length(b$rows)
      if (n_rows > j$top_n) p <- c(p, sprintf("%s: %d rows exceeds top_n (%s)", bw, n_rows, j$top_n))
      if (b$total_clear < n_rows) p <- c(p, sprintf("%s: total_clear (%s) < length(rows) (%d)", bw, b$total_clear, n_rows))
      if (n_rows != min(j$top_n, b$total_clear)) {
        p <- c(p, sprintf("%s: length(rows) (%d) != min(top_n, total_clear) (%d)", bw, n_rows, min(j$top_n, b$total_clear)))
      }

      seen <- character(0)
      can_order <- TRUE
      adj_vals <- numeric(n_rows); tm_vals <- character(n_rows)
      pa_vals <- character(n_rows); pb_vals <- character(n_rows)
      cat_ <- .rfc_cat_of(st)

      for (k in seq_len(n_rows)) {
        r <- b$rows[[k]]
        rw <- sprintf("%s.rows[%d]", bw, k)
        rp <- .rfc_key_problems(r, .rfc_keys$league_row, rw)
        if (length(rp)) { p <- c(p, rp); can_order <- FALSE; next }
        if (!(.rfc_str1(r$team) && r$team %in% ROTATION_CHECK_TEAMS)) {
          p <- c(p, sprintf("%s: invalid team %s", rw, format(r$team))); can_order <- FALSE; next
        }
        if (r$team %in% mt) {
          p <- c(p, sprintf("%s: team %s is listed in missing_teams", rw, r$team))
        }
        if (!all(vapply(list(r$player_a_id, r$player_a_name, r$player_b_id, r$player_b_name), .rfc_str1, logical(1))) ||
            !all(vapply(list(r$raw, r$adjusted, r$interval_low, r$interval_high, r$se, r$p_value, r$minutes, r$possessions), .rfc_num1, logical(1))) ||
            !.rfc_bool1(r$clear_of_zero) || !.rfc_bool1(r$strong)) {
          p <- c(p, sprintf("%s: field types are wrong", rw)); can_order <- FALSE; next
        }
        if (identical(r$player_a_id, r$player_b_id)) p <- c(p, sprintf("%s: pair is one player", rw))
        if (!identical(r$stat, st)) p <- c(p, sprintf("%s: stat %s != %s", rw, format(r$stat), st))
        if (!identical(r$stat_category, cat_)) p <- c(p, sprintf("%s: stat_category %s is not %s", rw, format(r$stat_category), cat_))
        if (r$minutes < o$min_minutes) p <- c(p, sprintf("%s: %s minutes under the option's %s", rw, r$minutes, o$min_minutes))
        if (r$possessions < 0) p <- c(p, sprintf("%s: possessions must be non-negative", rw))
        if (r$adjusted < r$interval_low || r$adjusted > r$interval_high) p <- c(p, sprintf("%s: adjusted is outside its interval", rw))
        if (!(r$se > 0)) p <- c(p, sprintf("%s: se must be positive", rw))
        if (!(r$p_value >= 0 && r$p_value <= 1)) p <- c(p, sprintf("%s: p_value is not a probability", rw))
        if (!isTRUE(r$clear_of_zero)) p <- c(p, sprintf("%s: clear_of_zero must be true", rw))
        if (!(r$interval_low > 0 || r$interval_high < 0)) p <- c(p, sprintf("%s: interval does not exclude zero", rw))
        if (identical(cat_, "impact")) {
          if (!(.rfc_num1(r$p_adjusted) && r$p_adjusted >= r$p_value - 1e-12 && r$p_adjusted <= 1)) {
            p <- c(p, sprintf("%s: p_adjusted must be in [p_value, 1] for an Impact row", rw))
          }
        } else {
          if (!is.null(r$p_adjusted)) p <- c(p, sprintf("%s: p_adjusted must be null for a Style row", rw))
          if (isTRUE(r$strong)) p <- c(p, sprintf("%s: a Style row cannot be strong", rw))
        }
        key <- paste(r$team, .rfc_pair(r), r$stat)
        if (key %in% seen) p <- c(p, sprintf("%s: duplicate team, pair and stat", rw))
        seen <- c(seen, key)
        adj_vals[k] <- r$adjusted; tm_vals[k] <- r$team
        pa_vals[k] <- r$player_a_id; pb_vals[k] <- r$player_b_id
      }
      if (can_order && n_rows > 1L) {
        ord <- order(-abs(adj_vals), -adj_vals, tm_vals, pa_vals, pb_vals, method = "radix")
        if (!identical(ord, seq_len(n_rows))) {
          p <- c(p, sprintf("%s: rows are not ordered by abs(adjusted) descending", bw))
        }
      }
    }
  }
  p
}

# Checks every rotation file in `dir`. Returns a character vector of problems
# (empty when every file is valid). Files that match no rotation file name are
# problems too: nothing else belongs in the published directory. A missing or
# empty directory has nothing to check and returns no problems.
validate_rotation_files <- function(dir, fixture_guard = TRUE) {
  if (!dir.exists(dir)) return(character(0))
  files <- sort(list.files(dir))
  impact <- .rfc_impact_stats()
  problems <- character(0)
  for (f in files) {
    path <- file.path(dir, f)
    if (dir.exists(path)) { problems <- c(problems, sprintf("%s: unexpected subdirectory", f)); next }
    kind <- if (grepl("^[a-z]{3}_stints_[0-9]{4}-[0-9]{2}[.]json$", f)) "stints"
            else if (grepl("^[a-z]{3}_cards[.]json$", f)) "cards"
            else if (grepl("^[a-z]{3}_estimates[.]json$", f)) "estimates"
            else if (grepl("^[a-z]{3}_map[.]json$", f)) "map"
            else if (identical(f, "league_estimates.json")) "league_estimates"
            else if (identical(f, "index.json")) "index"
            else NA_character_
    if (is.na(kind)) { problems <- c(problems, sprintf("%s: not a rotation file name", f)); next }
    j <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) e)
    if (inherits(j, "error")) { problems <- c(problems, sprintf("%s: does not parse as JSON (%s)", f, conditionMessage(j))); next }
    team <- toupper(substr(f, 1L, 3L))
    p <- switch(kind,
      stints = .rfc_check_stints(j, f, team, sub("^[a-z]{3}_stints_([0-9]{4}-[0-9]{2})[.]json$", "\\1", f)),
      cards  = .rfc_check_cards(j, f, team, impact),
      estimates = .rfc_check_estimates(j, f, team),
      map    = .rfc_check_map(j, f, team),
      league_estimates = .rfc_check_league_estimates(j, f),
      index  = .rfc_check_index(j, f))
    if (!(kind %in% c("index", "league_estimates")) && !(team %in% ROTATION_CHECK_TEAMS)) {
      p <- c(p, sprintf("%s: %s is not a team code", f, team))
    }
    problems <- c(problems, p, rotation_content_problems(j, f, fixture_guard = fixture_guard))
    if (kind == "estimates") {
      cf <- file.path(dir, sub("_estimates[.]json$", "_cards.json", f))
      cj <- if (file.exists(cf)) tryCatch(jsonlite::fromJSON(cf, simplifyVector = FALSE), error = function(e) NULL) else NULL
      if (!is.null(cj) && !length(p)) problems <- c(problems, rotation_estimates_vs_cards(j, cj, f))
    }
  }
  problems
}
