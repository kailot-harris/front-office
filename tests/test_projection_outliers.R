# tests/test_projection_outliers.R - the projection outlier flag includes the
# PRA sum (front-office#422). Offline.
# Usage: Rscript tests/test_projection_outliers.R
REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "R", "projection_outliers.R"))
passes <- 0L; failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) { passes <<- passes + 1L; cat("PASS", label, "\n") }
  else { failures <<- failures + 1L; cat("FAIL", label, "\n") }
}

# One row per case: pts, reb, ast, pra z (published, 2 dp).
z <- data.frame(
  pts = c(0.50, 2.00, -2.10, 1.99, 1.90, 0.20, NA,   1.50),
  reb = c(0.40, 0.10,  0.00, 1.99, 1.80, 0.10, 0.30, NA),
  ast = c(0.30, 0.00,  0.00, 1.99, 1.70, 0.00, 0.20, 0.10),
  pra = c(0.60, 1.20, -1.00, 1.99, 2.05, -2.00, NA,  NA)
)
flag <- projection_is_outlier(z$pts, z$reb, z$ast, z$pra)
ok("ordinary player is not an outlier", !flag[1])
ok("points at exactly 2.00 sets the flag", flag[2])
ok("a negative z sets the flag (|z|)", flag[3])
ok("1.99 on every stat is not an outlier", !flag[4])
ok("extreme only on the combined PRA figure sets the flag (#422)", flag[5])
ok("PRA at exactly -2.00 sets the flag", flag[6])
ok("NA never sets the flag and never returns NA", !flag[7] && !flag[8] && !anyNA(flag))
ok("old three-stat rule would have missed the PRA-only player",
   !(abs(z$pts[5]) >= 2 | abs(z$reb[5]) >= 2 | abs(z$ast[5]) >= 2))

# Same rule as web/tests/contracts/invariants.test.ts: max |z| over all four >= 2.
mx <- apply(abs(as.matrix(z)), 1, function(r) if (all(is.na(r))) NA else max(r, na.rm = TRUE))
ok("matches the contract test's max|z| >= 2 rule", identical(flag, !is.na(mx) & mx >= 2))

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
