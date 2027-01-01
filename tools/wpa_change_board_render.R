# ==============================================================================
# tools/wpa_change_board_render.R - issue 676: renders docs/research/wpa_change_board.md from its .tmpl.
# Every figure is {{key.path|sprintf-format}} bound to a committed file; a number typed outside a placeholder must be
# in wpa_change_board_literals.csv (line, token, class). Keys: r = _results.json, a / b = its 2025-26 / 2026-27 views
# by name (a.wpa_raw_5.real), h / g = the fixed_home_margins / from_game_20 checks by name, held.<season>.<view>,
# d = _rederive.json, s = _same_code.json, x = _extra.json, m = _margins_rederive.json, hc = counts of _handcheck.csv, git = commits. "|na" prints n/a for null.
# Usage: Rscript tools/wpa_change_board_render.R [--check | --selftest]
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
P <- "docs/research/wpa_change_board"; CLASSES <- c("year", "season", "issue", "section", "setting", "date")
BANNED <- c("caused", "because", "best", "won the game for", "spread", "odds", "line", "value", "edge", "slightly better", "a small gain",
            "leans", "significant", "bet", "betting", "wager", "stake", "vig", "moneyline", "will", "breakout")
rj <- function(s) fromJSON(paste0(P, "_", s), simplifyVector = FALSE)
load_keys <- function() {
  r <- rj("results.json"); nm <- function(l) setNames(l, vapply(l, function(v) paste0(v$stat, "_", v$window), ""))
  hv <- function(S) { h <- S$held$per_view; c(setNames(h, vapply(h, function(v) paste0(v$stat, "_", v$n), "")), setNames(S$held$pooled, vapply(S$held$pooled, function(v) paste0(v$stat, "_all"), ""))) }
  hc <- read.csv(paste0(P, "_handcheck.csv"), stringsAsFactors = FALSE)
  one <- function(...) tail(system2("git", c("log", "--format=%H", ...), stdout = TRUE), 1L)
  list(r = r, a = nm(r$seasons[["2025-26"]]$views), b = nm(r$seasons[["2026-27"]]$views), h = nm(r$checks_2025_26$fixed_home_margins), g = nm(r$checks_2025_26$from_game_20),
       held = list(a = hv(r$seasons[["2025-26"]]), b = hv(r$seasons[["2026-27"]])), d = rj("rederive.json"), s = rj("same_code.json"), x = rj("extra.json"), m = rj("margins_rederive.json"),
       hc = list(rows = nrow(hc), read = sum(nzchar(hc$seen)), correct = sum(hc$verdict == "correct"), wrong = sum(hc$verdict %in% c("false positive", "false negative")), unclear = sum(hc$verdict == "unclear"),
              one_game = sum(as.numeric(sub(".*largest recent game is ([0-9.]+)%.*", "\\1", hc$seen)) > 50)),
       git = list(rules = one("--diff-filter=A", "--", paste0(P, "_rules.json"))))
}
key <- function(x, path) { for (k in strsplit(path, ".", fixed = TRUE)[[1]]) {
    if (grepl("^[0-9]+$", k) && is.null(names(x))) { if (as.integer(k) > length(x)) stop("no key: ", path); x <- x[[as.integer(k)]] }
    else { if (!k %in% names(x)) stop("no key: ", path); x <- x[[k]] } }
  x }
fill <- function(t, K) { m <- gregexpr("\\{\\{[^}]+\\}\\}", t)
  regmatches(t, m) <- lapply(regmatches(t, m), function(ph) vapply(ph, function(p) { q <- strsplit(gsub("[{}]", "", p), "|", fixed = TRUE)[[1]]; v <- key(K, q[1])
    if (is.null(v)) { if (length(q) > 2 && q[3] == "na") return("n/a"); stop("null: ", q[1]) }
    if (is.logical(v)) return(if (v) "yes" else "no")
    if (length(q) < 2 || !nzchar(q[2])) return(paste(unlist(v), collapse = ", "))
    if (q[2] == "n") return(formatC(as.numeric(v), format = "d", big.mark = ","))
    if (q[2] == "pct") return(sprintf("%.1f%%", 100 * v))
    sub("^-(0\\.?0*)$", "\\1", sprintf(q[2], v)) }, ""))
  t }
typed <- function(t) { b <- gsub("\\{\\{[^}]+\\}\\}", " ", t); b <- gsub("`[^`]*`", " ", b); h <- regmatches(b, gregexpr("[0-9][0-9,]*(\\.[0-9]+)?", b))
  data.frame(line = rep(seq_along(t), lengths(h)), token = as.character(unlist(h)), stringsAsFactors = FALSE) }
run <- function(K, t, lit, check) {
  p <- character(); out <- tryCatch(fill(t, K), error = function(e) { p <<- c(p, conditionMessage(e)); NULL }); n <- typed(t)
  miss <- n[!paste(n$line, n$token) %in% paste(lit$line, lit$token), ]; if (nrow(miss)) p <- c(p, paste("typed number not allowed: line", miss$line, miss$token))
  if (any(!lit$class %in% CLASSES)) p <- c(p, "literal class not allowed")
  if (!is.null(out)) { if (!check) writeLines(out, paste0(P, ".md"), useBytes = TRUE)
    else if (!identical(out, readLines(paste0(P, ".md"), warn = FALSE, encoding = "UTF-8"))) p <- c(p, "the .md differs from a fresh render") }
  list(p = p, out = out) }
a <- commandArgs(TRUE); K <- load_keys(); t <- readLines(paste0(P, ".md.tmpl"), warn = FALSE, encoding = "UTF-8"); lit <- read.csv(paste0(P, "_literals.csv"), colClasses = "character")
if ("--selftest" %in% a) {
  k2 <- K; k2$a$wpa_raw_5$real <- k2$a$wpa_raw_5$real + 1L
  bad <- list(changed_figure = run(k2, t, lit, TRUE), typed_number = run(K, c(t, "typed by hand 0.42"), lit, TRUE), missing_key = run(K, c(t, "{{a.none.real}}"), lit, TRUE), literal_class = run(K, t, rbind(lit, data.frame(line = "1", token = "1", class = "figure")), TRUE))
  ok <- !length(run(K, t, lit, TRUE)$p) && all(vapply(bad, function(x) length(x$p) > 0, NA)); for (n in names(bad)) cat(n, "caught:", length(bad[[n]]$p) > 0, "\n")
  if (!ok) stop("selftest failed"); cat("SELFTEST PASSED\n"); quit(status = 0)
}
z <- run(K, t, lit, "--check" %in% a)
for (w in BANNED) { i <- grep(paste0("\\b", w, "\\b"), z$out, ignore.case = TRUE); if (length(i)) cat("banned word for the review:", w, "on", paste(i, collapse = ", "), "\n") }
if (length(z$p)) { cat(paste("PROBLEM:", z$p), sep = "\n"); quit(status = 1) }
cat(if ("--check" %in% a) "render check passed\n" else "rendered\n")
