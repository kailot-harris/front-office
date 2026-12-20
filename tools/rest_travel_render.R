# ==============================================================================
# tools/rest_travel_render.R - ties every figure in the rest-and-travel write-up to its key
# in a results JSON (NBA_analytics#570, added after review of PR 574).
#
# A template holds each figure as {{SRC:path|fmt}}:
#   SRC  R rules, S fit-season results, H holdout results, A added checks
#   path dot-separated keys; a number picks an element (1-based); a table row is picked
#        with [col=value&col=value] or by number with [row=N], e.g. S:descriptive[feature=b2b_state&value=visitor only].adj_margin
#   fmt  d2 = 2 decimals; s2 = 2 decimals with a sign; a4 = absolute value, 4 decimals;
#        p1 = x100, 1 decimal; i = integer with commas; ti = total of a table column, integer
#        w = a text value as stored (a list of names, say)
#   A ref "X:path/Y:path" is the ratio of two figures (e.g. a share, with fmt p0).
# rt_render() fills the template; the check script compares the result with the committed
# write-up byte for byte and refuses a decimal figure typed into the template by hand.
# ==============================================================================
RT_SRC <- c(R = "rest_travel_rules.json", S = "rest_travel_study_results.json",
            H = "rest_travel_holdout_results.json", A = "rest_travel_added_checks.json")

rt_lookup <- function(J, ref) {
  src <- substr(ref, 1, 1); path <- substring(ref, 3)
  x <- J[[src]]; if (is.null(x)) stop("unknown source in ", ref)
  parts <- regmatches(path, gregexpr("[^.\\[]+(\\[[^]]*\\])?", path))[[1]]
  for (p in parts) {
    sel <- regmatches(p, regexpr("\\[[^]]*\\]", p)); key <- sub("\\[.*", "", p)
    if (key %in% names(x)) x <- x[[key]]
    else if (grepl("^[0-9]+$", key) && as.integer(key) <= length(x)) x <- x[[as.integer(key)]]
    else stop("no key '", key, "' in ", ref)
    if (length(sel)) {
      conds <- strsplit(gsub("^\\[|\\]$", "", sel), "&", fixed = TRUE)[[1]]
      ok <- rep(TRUE, nrow(x))
      for (cnd in conds) { kv <- strsplit(cnd, "=", fixed = TRUE)[[1]]
        ok <- ok & (if (kv[1] == "row") seq_len(nrow(x)) == as.integer(kv[2]) else as.character(x[[kv[1]]]) == kv[2]) }
      if (sum(ok) != 1) stop(sum(ok), " rows match ", sel, " in ", ref)
      x <- x[ok, , drop = FALSE]
    }
  }
  if (is.data.frame(x)) x <- unlist(x)
  if (is.logical(x)) x <- as.numeric(x)
  x
}
rt_value <- function(J, ref, f) {
  if (grepl("/", ref, fixed = TRUE)) { r <- strsplit(ref, "/", fixed = TRUE)[[1]]; return(rt_value(J, r[1], f) / rt_value(J, r[2], f)) }
  x <- rt_lookup(J, ref)
  if (substr(f, 1, 1) == "t") x <- sum(x, na.rm = TRUE)
  if (f == "w") { if (length(x) != 1 || !is.character(x)) stop("not one text value: ", ref); return(x) }
  if (length(x) != 1 || !is.finite(x)) stop("not one finite number: ", ref)
  x
}
rt_fmt <- function(v, f) {
  if (f == "w") return(v)
  if (f %in% c("i", "ti")) return(formatC(round(v), format = "d", big.mark = ","))
  d <- as.integer(substring(f, 2))
  switch(substr(f, 1, 1),
         d = formatC(round(v, d), format = "f", digits = d),
         a = formatC(round(abs(v), d), format = "f", digits = d),
         s = paste0(ifelse(round(v, d) > 0, "+", ""), formatC(round(v, d), format = "f", digits = d)),
         p = formatC(round(100 * v, d), format = "f", digits = d),
         stop("unknown format ", f))
}
rt_render <- function(template, dir = file.path("docs", "research")) {
  J <- lapply(RT_SRC, function(f) jsonlite::fromJSON(file.path(dir, f), simplifyVector = TRUE))
  txt <- paste(readLines(template, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  m <- gregexpr("\\{\\{[^}]+\\}\\}", txt)
  toks <- regmatches(txt, m)[[1]]
  vals <- vapply(toks, function(t) {
    b <- gsub("^\\{\\{|\\}\\}$", "", t); ref <- sub("\\|.*", "", b); f <- sub(".*\\|", "", b)
    tryCatch(rt_fmt(rt_value(J, ref, f), f), error = function(e) stop(t, ": ", conditionMessage(e), call. = FALSE))
  }, "")
  regmatches(txt, m) <- list(unname(vals))
  list(text = paste0(txt, "\n"), figures = length(toks))
}
# ---- checks on a template and its rendering ---------------------------------------------------
# Decimals may appear only as {{...}} keys, or inside a code span quoting production's code; a quoted
# constant must be one of these and must occur literally in the file it is quoted from.
RT_CODE_CONST <- list(`2.40` = "tools/project_week_predictions.R", `11.8` = "tools/project_week_predictions.R")
# Number words are not allowed outside these fixed phrases of the method (they name the design, not a result).
RT_WORD_PHRASES <- c("leave one fit season out", "leaving one fit season out", "leave one season out",
                     "third game in four nights", "third-in-four", "one season is too few",
                     "all four production versions", "three synthetic fit seasons", "computed twice and seen once",
                     "\"scored once\"", "scored once", "door:** two-way", "door:** one-way",
                     "one of the words two to twelve, half, once or twice")
RT_NUMBER_WORDS <- c("two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
                     "half", "dozen", "once", "twice")
rt_template_problems <- function(template, root = ".") {
  txt <- paste(readLines(template, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  plain <- gsub("\\{\\{[^}]+\\}\\}", " ", txt)
  spans <- regmatches(plain, gregexpr("`[^`]*`", plain))[[1]]
  out <- character(0)
  for (sp in spans) for (d in regmatches(sp, gregexpr("[0-9]+\\.[0-9]+", sp))[[1]]) {
    f <- RT_CODE_CONST[[d]]
    if (is.null(f)) { out <- c(out, paste("decimal in code span not a quoted constant:", d)); next }
    src <- paste(readLines(file.path(root, f), warn = FALSE), collapse = "\n")
    if (!grepl(d, src, fixed = TRUE)) out <- c(out, paste("quoted constant", d, "not found in", f))
  }
  prose <- gsub("`[^`]*`", " ", plain)
  prose <- gsub("stat-study v[0-9]+\\.[0-9]+", " ", prose)           # the skill's version label
  for (d in regmatches(prose, gregexpr("[0-9][0-9,]*\\.[0-9]+", prose))[[1]]) out <- c(out, paste("decimal typed by hand:", d))
  low <- tolower(gsub("\\s+", " ", prose))
  for (ph in RT_WORD_PHRASES) low <- gsub(ph, " ", low, fixed = TRUE)
  for (w in RT_NUMBER_WORDS) if (grepl(paste0("\\b", w, "\\b"), low)) out <- c(out, paste("number word typed by hand:", w))
  out
}
# Compare a committed write-up with the rendering of its template from the committed JSONs only.
rt_check_writeup <- function(template, writeup, dir = file.path("docs", "research"), root = ".") {
  r <- rt_render(template, dir)
  have <- paste0(paste(readLines(writeup, warn = FALSE, encoding = "UTF-8"), collapse = "\n"), "\n")
  probs <- rt_template_problems(template, root)
  if (!identical(r$text, have)) probs <- c(probs, paste(writeup, "differs from the rendering of", template))
  list(figures = r$figures, problems = probs, text = r$text)
}
