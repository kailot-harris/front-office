# tests/test_axis_breaks.R
# Offline tests for sparse_breaks() in tools/axis_breaks.R.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
source("tools/axis_breaks.R")

ok("short axis unchanged", identical(sparse_breaks(1:8), 1:8))
ok("18 weeks -> 1,4,...,16", identical(sparse_breaks(1:18), seq(1L, 16L, by = 3L)))
ok("starts at the first value", sparse_breaks(5:40)[1] == 5)
ok("order and duplicates do not matter", isTRUE(all.equal(sparse_breaks(c(18:1, 3, 3)), sparse_breaks(1:18))))
ok("NA ignored", isTRUE(all.equal(sparse_breaks(c(NA, 1:20)), sparse_breaks(1:20))))
counts <- vapply(9:200, function(n) length(sparse_breaks(seq_len(n))), integer(1))
ok("never more than 8 labels for 9..200 steps", all(counts <= 8L))
ok("at least 5 labels for 9..200 steps", all(counts >= 5L))
ok("12+ steps give 6-8 labels", all(counts[(12:200) - 8L] >= 6L))
ok("gaps are constant", all(vapply(9:120, function(n) length(unique(diff(sparse_breaks(seq_len(n))))) <= 1L, logical(1))))

if (failures > 0L) { cat(sprintf("%d failure(s)\n", failures)); quit(status = 1L) }
cat("All sparse_breaks tests passed\n")
