# tests/testthat/test-gif-logo-colors.R
# Offline check on every tools/gif_*.R: a team-logo layer must not inherit a colour
# mapping from its plot.
#
# mlbplotR::geom_mlb_logos() treats a `colour` aesthetic as a tint and recolours the whole
# logo in that one colour. A plot that maps `color = division` for its lines passes that
# mapping to every layer, so the logos came out in the line colours and lost the teams' own
# colours (gif_rolling_pythag_momentum.R, fixed 2026-12-09; the same bug hit two NFL GIFs). A logo layer
# in a plot whose ggplot() aes maps colour/color must set inherit.aes = FALSE.
# Parses the scripts only; nothing is rendered.
LOGO_GEOMS <- c("geom_mlb_logos", "geom_mlb_headshots", "geom_mlb_dark_logos", "geom_image")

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


test_that("no GIF logo layer inherits a colour mapping", {
  scripts <- sort(Sys.glob(file.path(proj_dir, "tools", "gif_*.R")))
  expect_gte(length(scripts), 10)
  total_logo <- 0L
  for (s in scripts) {
    r <- check_script(s)
    total_logo <- total_logo + r$n_logo
    expect(length(r$problems) == 0,
           sprintf("%s: logo layer inherits a colour mapping: %s", basename(s), paste(r$problems, collapse = " | ")))
  }
  expect_gte(total_logo, 10)
})

test_that("the logo-colour check catches the bug it guards against", {
  snippet <- function(lines) { f <- tempfile(fileext = ".R"); writeLines(lines, f); f }
  bad <- snippet(c(
    "p <- ggplot(d, aes(x = g, y = v, group = team_abbr, color = division)) +",
    "  geom_line() +",
    "  mlbplotR::geom_mlb_logos(data = h, aes(x = g, y = v, team_abbr = team_abbr), width = 0.16)"
  ))
  expect_length(check_script(bad)$problems, 1)
  good <- snippet(c(
    "p <- ggplot(d, aes(x = g, y = v, group = team_abbr, color = division)) +",
    "  mlbplotR::geom_mlb_logos(data = h, aes(x = g, y = v, team_abbr = team_abbr), inherit.aes = FALSE)"
  ))
  expect_length(check_script(good)$problems, 0)
  fill_only <- snippet(c(
    "p <- ggplot(d, aes(x = rank, y = w, fill = division)) +",
    "  geom_mlb_logos(aes(team_abbr = team_abbr), width = 0.09)"
  ))
  expect_length(check_script(fill_only)$problems, 0)
})
