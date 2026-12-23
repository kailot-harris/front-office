# Zero-betting guard: player-name exemption (MLB-Analytics#322, owner decisions
# "Narrow the patterns, with the alert as fallback" and "Exempt the name").
#
# Shared by every guard a confirmed player's name reaches in the off-season
# run: wire-text extraction (tools/offseason/extract_regex.R), the State of Play
# summary and memo (tools/offseason/render_memo.R), the monitor's own checks
# (build_offseason_monitor.R) and the publish gate on the files that list
# player names (tools/publish_web.R).
#
# Rules (fail closed):
#   * Only a "short whole-word" pattern can be exempt: a single lower-case word
#     wrapped in \b...\b, picked from each caller's own list at run time. A
#     multi-word phrase, a brand, a domain or a pattern without word
#     boundaries is never exempt.
#   * Every match of that pattern in a text must lie wholly inside an
#     occurrence of one of the names, and that occurrence must itself be a
#     whole word sequence (no letter or digit just before or after it), so a
#     name "Ed W" does not cover "Fred W".
#   * Names come from structured data the caller already holds for that text
#     (a wire item's player_name, an event's playerName, a JSON file's own
#     playerName values). Never parsed out of the prose, never a typed list.
#     No usable name: nothing is exempt.
#   * A guard that still stops writes one [ERROR] line naming an identifier and
#     the pattern's position in its list, never the pattern or the text. The
#     slot A wrapper relays the first [ERROR] line of a failed run to Discord.

zb_name_exempt_patterns <- function(terms) {
  terms[grepl("^\\\\b[a-z]+\\\\b$", terms)]
}

# Usable names: character, trimmed, at least two words, unique. Anything else
# dropped (a one-word "name" could be the banned word itself).
zb_clean_names <- function(names) {
  if (is.null(names) || !length(names)) return(character(0))
  nm <- unlist(names, use.names = FALSE)
  if (!is.character(nm)) return(character(0))
  nm <- trimws(enc2utf8(nm))
  nm <- nm[!is.na(nm) & nzchar(nm)]
  nm <- nm[lengths(strsplit(nm, "[[:space:]]+")) >= 2L]
  unique(nm)
}

# A real player row: its playerId follows the repo's player-id form (B_ or P_
# plus digits, as reconcile_state.R and the web use). Team updates and label
# rows (for example the payroll depth row) do not.
zb_is_player_id <- function(id) {
  is.character(id) && length(id) == 1L && !is.na(id) && grepl("^[BP]_[0-9]+$", id)
}

# Start/end (character positions) of every whole-word occurrence of `name`
# in `text`, case-insensitive, literal (never a regex).
.zb_name_spans <- function(text, name) {
  lt <- tolower(text)
  ln <- tolower(name)
  hits <- gregexpr(ln, lt, fixed = TRUE)[[1]]
  if (hits[1] == -1L) return(NULL)
  s <- as.integer(hits)
  e <- s + nchar(ln) - 1L
  chars <- strsplit(lt, "", fixed = TRUE)[[1]]
  word_char <- function(i) i >= 1L && i <= length(chars) && grepl("[[:alnum:]]", chars[[i]])
  keep <- vapply(seq_along(s), function(k) !word_char(s[k] - 1L) && !word_char(e[k] + 1L), logical(1))
  if (!any(keep)) return(NULL)
  cbind(start = s[keep], end = e[keep])
}

# TRUE when every match of `pattern` in the single string `text` lies wholly
# inside a whole-word occurrence of one of `names`. `strip`: every exemptable
# pattern of the caller's list (default: this one).
zb_matches_inside_names <- function(text, pattern, names, strip = pattern) {
  if (length(text) != 1L || is.na(text)) return(FALSE)
  names <- zb_clean_names(names)
  # A name made only of exemptable words (with every one of them removed, no
  # letter is left) never exempts.
  rest <- names
  for (p in strip) rest <- gsub(p, "", rest, ignore.case = TRUE)
  names <- names[grepl("[[:alpha:]]", rest)]
  if (!length(names)) return(FALSE)
  m <- gregexpr(pattern, text, ignore.case = TRUE)[[1]]
  if (m[1] == -1L) return(FALSE)
  m_start <- as.integer(m)
  m_end <- m_start + attr(m, "match.length") - 1L
  spans <- do.call(rbind, lapply(names, function(n) .zb_name_spans(text, n)))
  if (is.null(spans)) return(FALSE)
  all(vapply(seq_along(m_start), function(k) {
    any(spans[, "start"] <= m_start[k] & m_end[k] <= spans[, "end"])
  }, logical(1)))
}

# Position in `terms` of the first pattern that should stop `text_vector`, or
# NA when none does. Each element of `text_vector` is judged on its own.
zb_first_violation <- function(text_vector, terms, names = NULL) {
  exempt <- zb_name_exempt_patterns(terms)
  text_vector <- as.character(text_vector)
  for (i in seq_along(terms)) {
    pattern <- terms[[i]]
    hit <- grepl(pattern, text_vector, ignore.case = TRUE)
    if (!any(hit)) next
    if (pattern %in% exempt &&
        all(vapply(text_vector[hit], zb_matches_inside_names, logical(1),
                   pattern = pattern, names = names, strip = exempt))) next
    return(i)
  }
  NA_integer_
}

# The stop shared by the name-aware guards: one [ERROR] line, then stop().
zb_stop <- function(what, i, n_terms, script) {
  msg <- sprintf("Zero-betting guard: %s matched pattern %d of %d; run stopped, text not logged.",
                 what, i, n_terms)
  if (exists("log_error", mode = "function")) {
    try(log_error(msg, script = script), silent = TRUE)
  }
  stop(msg, call. = FALSE)
}

# Player names on a list of confirmed-change rows (their own playerName field).
# Only rows that carry a real player id count.
zb_change_names <- function(changes) {
  if (is.null(changes) || !length(changes)) return(character(0))
  zb_clean_names(lapply(changes, function(ch) {
    if (is.list(ch) && zb_is_player_id(ch$playerId)) ch$playerName else NULL
  }))
}

# Name-aware guard: stop (with the [ERROR] line) unless every match is allowed.
zb_validate <- function(text_vector, terms, names, what, script) {
  i <- zb_first_violation(text_vector, terms, names)
  if (is.na(i)) return(invisible(TRUE))
  zb_stop(what, i, length(terms), script)
}
