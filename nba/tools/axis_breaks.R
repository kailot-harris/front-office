# tools/axis_breaks.R
# sparse_breaks(): pick at most `max_n` (default 8) evenly spaced axis labels from
# a set of steps (weeks, game numbers, counts) so a long x axis never prints
# every value. Starts at the first value and keeps a constant step, so the
# labels read 1, 4, 7, ... not an uneven mix. A short axis (<= max_n values) is
# returned unchanged. Result: 6-8 labels for axes of 12 steps or more, 5 for 9-11.
sparse_breaks <- function(values, max_n = 8L) {
  v <- sort(unique(values[is.finite(values)]))
  n <- length(v)
  if (n <= max_n) return(v)
  v[seq(1L, n, by = ceiling((n - 1) / (max_n - 1)))]
}
