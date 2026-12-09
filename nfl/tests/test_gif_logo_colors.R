# tests/test_gif_logo_colors.R
# Offline check on every tools/gif_*.R: a team-logo layer must not inherit a colour
# mapping from its plot.
#
# nflplotR::geom_nfl_logos() treats a `colour` aesthetic as a tint and recolours the whole
# logo in that one colour. A plot that maps `color = division` for its lines passes that
# mapping to every layer, so the logos came out in the line colours and lost the teams' own
# colours (gif_playoff_prob_bump.R and gif_point_diff_race.R, fixed 2026-12-09). A logo layer
# in a plot whose ggplot() aes maps colour/color must set inherit.aes = FALSE.
# Parses the scripts only; nothing is rendered.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}

LOGO_GEOMS <- c("geom_nfl_logos", "geom_nfl_wordmarks", "geom_nfl_headshots")

fn_name <- function(e) {
  if (!is.call(e)) return("")
  f <- e[[1]]
  if (is.call(f) && identical(f[[1]], as.name("::"))) f <- f[[3]]
  if (is.name(f)) as.character(f) else ""
}

# All calls named `name` anywhere inside `e`.
find_calls <- function(e, name) {
  out <- list()
  if (is.call(e)) {
    if (fn_name(e) %in% name) out <- list(e)
    for (i in seq_along(as.list(e))[-1]) {
      if (!is.null(e[[i]]) && !identical(e[[i]], quote(expr = ))) out <- c(out, find_calls(e[[i]], name))
    }
  }
  out
}

maps_colour <- function(aes_call) {
  any(names(as.list(aes_call)) %in% c("colour", "color", "col"))
}

arg_false <- function(call, arg) {
  v <- as.list(call)[[arg]]
  !is.null(v) && identical(v, FALSE)
}

# One plot = the right-hand side of an assignment that contains ggplot().
plot_exprs <- function(e) {
  out <- list()
  if (is.call(e)) {
    if (fn_name(e) %in% c("<-", "=") && length(find_calls(e[[3]], "ggplot")) > 0) {
      return(list(e[[3]]))
    }
    for (i in seq_along(as.list(e))[-1]) {
      if (!is.null(e[[i]]) && !identical(e[[i]], quote(expr = ))) out <- c(out, plot_exprs(e[[i]]))
    }
  }
  out
}

check_script <- function(path) {
  exprs <- parse(path, keep.source = FALSE)
  problems <- character(0)
  n_logo <- 0L
  for (ex in as.list(exprs)) {
    for (p in plot_exprs(ex)) {
      plot_aes <- unlist(lapply(find_calls(p, "ggplot"), function(g) find_calls(g, "aes")), recursive = FALSE)
      colour_mapped <- any(vapply(plot_aes, maps_colour, logical(1)))
      for (lg in find_calls(p, LOGO_GEOMS)) {
        n_logo <- n_logo + 1L
        if (colour_mapped && !arg_false(lg, "inherit.aes")) {
          problems <- c(problems, paste(deparse(lg, width.cutoff = 200L), collapse = " "))
        }
      }
    }
  }
  list(problems = problems, n_logo = n_logo)
}

scripts <- sort(Sys.glob("tools/gif_*.R"))
ok("found the GIF scripts", length(scripts) >= 10)
total_logo <- 0L
for (s in scripts) {
  r <- check_script(s)
  total_logo <- total_logo + r$n_logo
  ok(sprintf("%s: no logo layer inherits a colour mapping", basename(s)), length(r$problems) == 0)
  for (p in r$problems) cat("   ", p, "\n")
}
ok("the check saw the logo layers (parser sanity)", total_logo >= 10)

# The check itself catches the bug it guards against.
bad <- tempfile(fileext = ".R")
writeLines(c(
  "p <- ggplot(d, aes(x = week, y = v, group = team, color = division)) +",
  "  geom_line() +",
  "  geom_nfl_logos(data = t, aes(x = week, y = v, team_abbr = team), width = 0.04)"
), bad)
ok("flags a logo layer that inherits color = division", length(check_script(bad)$problems) == 1)
good <- tempfile(fileext = ".R")
writeLines(c(
  "p <- ggplot(d, aes(x = week, y = v, group = team, color = division)) +",
  "  nflplotR::geom_nfl_logos(data = t, aes(x = week, y = v, team_abbr = team), inherit.aes = FALSE)"
), good)
ok("accepts inherit.aes = FALSE", length(check_script(good)$problems) == 0)
nocol <- tempfile(fileext = ".R")
writeLines(c(
  "p <- ggplot(d, aes(x = rank, y = w, fill = division)) +",
  "  geom_nfl_logos(aes(team_abbr = team), width = 0.09)"
), nocol)
ok("a fill mapping alone is fine (logos have no fill aesthetic)", length(check_script(nocol)$problems) == 0)

if (failures > 0L) quit(status = 1L)
