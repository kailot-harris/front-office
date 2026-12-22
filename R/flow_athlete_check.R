# ==============================================================================
# R/flow_athlete_check.R - id checks for the game-flow archives (WNBA_analytics#421)
#
# Two checks fail a game (the archiver does not write it and reports it):
#   1. every athleteIds entry is a player of one of the game's two teams in that
#      game's own ESPN player box score (wehoop::load_wnba_player_box() rows,
#      CACHE_PLAYER_BOX); a game with no box rows fails too, never passes blind;
#   2. every athlete id carries exactly one name, within the game and against the
#      archives already on disk, unless the id is on the known-renames list.
#      Remedy for a new rename: add "<id>,<date of the last game under the earlier
#      name>" to data/flow_known_renames.csv; the refusal message says so.
#   A play with no order, an empty athleteIds entry, or ids and names of different
#   lengths fails the game (malformed_play) rather than pairing names wrongly.
# One check only reports: a play whose stored name is absent from its description
# (`text`, the feed's own play sentence), unless the id is on the known-renames
# list (data/flow_known_renames.csv: athlete id and the date of the last game under
# the earlier name) for a game on or before that date, or the play is a listed provider exception
# (data/flow_known_play_exceptions.csv).
#
# Why ids and not names: three players changed surname mid-2026. The archives
# carry each player's current name (owner decision 2026-12-21: site text uses the
# current name), so a pre-rename description does not contain the stored name and
# a name-in-description gate would refuse correct games.
# ==============================================================================

FLOW_KNOWN_RENAMES_CSV <- file.path("data", "flow_known_renames.csv")
FLOW_KNOWN_PLAY_EXCEPTIONS_CSV <- file.path("data", "flow_known_play_exceptions.csv")

.fac_or <- function(a, b) if (is.null(a)) b else a
`%or_fac%` <- .fac_or

#' Box-score athlete ids by game id (character vectors named by the box's display
#' name), from player box rows.
flow_box_ids_by_game <- function(box) {
  if (is.null(box) || !nrow(box)) return(list())
  nm <- if ("athlete_display_name" %in% names(box)) as.character(box$athlete_display_name) else rep("", nrow(box))
  split(stats::setNames(as.character(box$athlete_id), nm), as.character(box$game_id))
}

.fac_norm <- function(s) {
  s <- iconv(as.character(s), to = "ASCII//TRANSLIT", sub = "")
  s <- tolower(gsub("[\u2019`]", "'", s))
  gsub("[^a-z0-9' -]+", " ", s)
}

#' TRUE when the description names the player: any non-first word of the name
#' (suffixes Jr/Sr/II/III/IV dropped), any hyphen part of 3+ letters, or the whole
#' hyphenated surname, as a whole word (possessive forms count). A one-word name
#' uses that word. An empty name or description is treated as named (nothing to test).
flow_name_in_text <- function(name, text) {
  if (is.na(name) || !nzchar(name) || is.na(text) || !nzchar(text)) return(TRUE)
  tok <- strsplit(trimws(.fac_norm(name)), "\\s+")[[1]]
  tok <- tok[nzchar(tok) & !gsub("'", "", tok) %in% c("jr", "sr", "ii", "iii", "iv")]
  if (!length(tok)) return(TRUE)
  rest <- if (length(tok) > 1L) tok[-1L] else tok
  keys <- unique(c(rest[nchar(rest) >= 2L], gsub("'", "", rest),
                   unlist(lapply(strsplit(rest, "-"), function(h) h[nchar(h) >= 3L]))))
  keys <- keys[nzchar(keys)]
  t1 <- paste0(" ", gsub("\\s+", " ", .fac_norm(text)), " ")
  t2 <- paste0(" ", gsub("\\s+", " ", gsub("-", " ", t1)), " ")
  t3 <- gsub("'", "", t1)
  any(vapply(keys, function(k) {
    w <- paste0(" ", k, " ")
    grepl(w, t1, fixed = TRUE) || grepl(w, t2, fixed = TRUE) || grepl(w, t3, fixed = TRUE) ||
      grepl(paste0(" ", k, "'s "), t1, fixed = TRUE) || grepl(paste0(" ", k, "' "), t1, fixed = TRUE)
  }, logical(1)))
}

.fac_read_csv <- function(path, cols) {
  if (!file.exists(path)) return(as.data.frame(setNames(replicate(length(cols), character(0), simplify = FALSE), cols)))
  utils::read.csv(path, colClasses = "character", stringsAsFactors = FALSE)
}

#' Known renames: athlete id and the date of her last game under the earlier name
#' (ids and dates only; no names are kept in the repo).
# TRUE when the description names, by full name, a box-score player of this game
# other than the play's own athletes (then a missing stored name is not explained
# by a rename). Full names, because surnames are shared within games.
.fac_names_other_box_player <- function(text, box_ids, play_ids) {
  nms <- names(box_ids)
  if (is.null(nms)) return(FALSE)
  others <- nms[!box_ids %in% play_ids & nzchar(nms)]
  t <- paste0(" ", gsub("\\s+", " ", gsub("-", " ", .fac_norm(text))), " ")
  any(vapply(others, function(n) grepl(paste0(" ", trimws(gsub("\\s+", " ", gsub("-", " ", .fac_norm(n)))), " "), t, fixed = TRUE),
             logical(1)))
}

flow_known_renames <- function(path = FLOW_KNOWN_RENAMES_CSV)
  .fac_read_csv(path, c("athlete_id", "last_date_with_earlier_name"))

flow_known_play_exceptions <- function(path = FLOW_KNOWN_PLAY_EXCEPTIONS_CSV)
  .fac_read_csv(path, c("game_id", "play_order", "athlete_id", "reason"))

#' id -> the names it carries in archives on disk: a character vector of dates
#' (the latest game date with that name) named by the name.
flow_names_on_disk <- function(flow_dir, exclude = character(0)) {
  files <- list.files(flow_dir, pattern = "^[0-9]+\\.json$", full.names = TRUE)
  files <- files[!sub("\\.json$", "", basename(files)) %in% exclude]
  seen <- list()
  for (f in files) {
    a <- jsonlite::fromJSON(f, simplifyVector = FALSE)
    for (p in a$plays) {
      ids <- unlist(p$athleteIds); nms <- unlist(p$wnba$athleteNames)
      for (j in seq_along(ids)) {
        n <- .fac_or(nms[j], ""); v <- seen[[ids[j]]] %or_fac% character(0)
        v[n] <- if (is.na(v[n])) as.character(a$date) else max(v[n], as.character(a$date))
        seen[[ids[j]]] <- v
      }
    }
  }
  seen
}

#' Checks one archive (the list build_game_curve() returns, or a parsed file).
#' `box_ids`: that game's box-score athlete ids (NULL = no box rows).
#' `names_on_disk`: list id -> names from other archives.
#' Returns list(ok, failures = data.frame, absent = data.frame).
flow_check_game <- function(arch, box_ids, names_on_disk = list(),
                            renames = flow_known_renames(), exceptions = flow_known_play_exceptions()) {
  gid <- as.character(arch$gameId); date <- as.character(arch$date)
  fail <- data.frame(game_id = character(0), play_order = integer(0), athlete_id = character(0),
                     check = character(0), detail = character(0), stringsAsFactors = FALSE)
  absent <- data.frame(game_id = character(0), play_order = integer(0), athlete_id = character(0),
                       stored_name = character(0), status = character(0), stringsAsFactors = FALSE)
  add_fail <- function(o, id, check, detail) fail[nrow(fail) + 1L, ] <<- list(gid, as.integer(o), id, check, detail)
  if (!length(box_ids)) add_fail(NA_integer_, NA_character_, "no_box_score", "no player box rows for this game")
  game_names <- list()
  for (i in seq_along(arch$plays)) {
    p <- arch$plays[[i]]
    raw_ids <- p$athleteIds %or_fac% list(); raw_nms <- p$wnba$athleteNames %or_fac% list()
    bad_id <- vapply(raw_ids, function(x) is.null(x) || length(x) != 1L || is.na(x) || !nzchar(as.character(x)), logical(1))
    if (is.null(p$order) || length(p$order) != 1L || is.na(suppressWarnings(as.integer(p$order)))) {
      add_fail(NA_integer_, NA_character_, "malformed_play", sprintf("play %d has no order", i)); next
    }
    if (any(bad_id) || length(raw_nms) != length(raw_ids)) {
      add_fail(p$order, NA_character_, "malformed_play",
               "athleteIds has an empty entry or does not line up with athleteNames"); next
    }
    ids <- vapply(raw_ids, as.character, character(1))
    nms <- vapply(raw_nms, function(x) if (is.null(x) || is.na(x)) "" else as.character(x), character(1))
    for (j in seq_along(ids)) {
      id <- ids[j]; nm <- nms[j]
      if (length(box_ids) && !id %in% box_ids) add_fail(p$order, id, "id_not_in_box", "not a player of either team in this game's box score")
      game_names[[id]] <- unique(c(game_names[[id]], nm))
      if (!flow_name_in_text(nm, .fac_or(p$text, ""))) {
        cut <- renames$last_date_with_earlier_name[renames$athlete_id == id]
        ex <- exceptions[exceptions$game_id == gid & exceptions$play_order == as.character(p$order) &
                           exceptions$athlete_id == id, , drop = FALSE]
        status <- if (nrow(ex)) "known_provider_exception" else
          if (length(cut) && date <= cut[1] && !.fac_names_other_box_player(p$text, box_ids, ids)) "known_rename" else "unexplained"
        absent[nrow(absent) + 1L, ] <- list(gid, as.integer(p$order), id, nm, status)
      }
    }
  }
  # An id with a second name: a rename on the known-renames list is admitted (the
  # newest archives carry the current name, older ones the earlier name). Any other
  # second name refuses the game with the remedy.
  for (id in names(game_names)) {
    disk <- names_on_disk[[id]] %or_fac% character(0)
    all_n <- unique(c(game_names[[id]], names(disk)))
    cut <- renames$last_date_with_earlier_name[renames$athlete_id == id]
    if (!length(cut)) {
      if (length(all_n) > 1L) add_fail(NA_integer_, id, "id_has_two_names", paste0(
        length(all_n), " names for one id; if the player was renamed, add a row '", id,
        ",<date of her last game under the earlier name>' to ", FLOW_KNOWN_RENAMES_CSV,
        " (then rebuild with --rebuild if the archives should carry the current name)"))
    } else {
      if (length(all_n) > 2L) add_fail(NA_integer_, id, "id_has_two_names", paste(
        length(all_n), "names for a renamed id; a listed rename allows exactly two"))
      # After the cut the game must not carry a name only seen on or before the cut
      # while another name is seen after it (the earlier name).
      if (date > cut[1]) {
        earlier <- names(disk)[disk <= cut[1]]
        later <- names(disk)[disk > cut[1]]
        bad <- intersect(game_names[[id]], setdiff(earlier, later))
        if (length(bad) && length(later)) add_fail(NA_integer_, id, "earlier_name_after_cut",
          paste("game after the rename date carries the earlier name; cut", cut[1]))
      }
    }
  }
  fail <- unique(fail)
  list(ok = nrow(fail) == 0L, failures = fail, absent = absent)
}
