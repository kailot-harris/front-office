# ==============================================================================
# tools/home_advantage_counts_only.R -- MLB-Analytics#307. Research only.
#
# Owner decision 2026-12-19 ("counts only"): tracked study files hold counts, not
# per-game rows. The study now writes tie counts; this one-off rewrites the results
# file the holdout stage already wrote (scored once, not re-run) so its audit.ties
# holds counts per season instead of the tied games. Nothing else in the file
# changes: the script edits only that block's lines and stops unless the parsed file
# is otherwise identical.
# Idempotent. The tied games themselves are rebuilt into the ignored cache by
# HA307_STAGE=games Rscript --vanilla tools/home_advantage_study.R.
# Usage (repo root): Rscript --vanilla tools/home_advantage_counts_only.R
# ==============================================================================
f <- "docs/research/home_advantage_study_results.json"
x <- readLines(f, warn = FALSE)
before <- jsonlite::fromJSON(f, simplifyVector = FALSE)
i <- grep('^    "ties": \\{', x)
if (length(i) != 1) stop("cannot find audit.ties in ", f)
k <- i + which(grepl("^    \\},?$", x[(i + 1):length(x)]))[1]   # the block's closing line
cnt <- vapply(before$audit$ties, function(t) if (is.list(t)) length(t) else as.numeric(t), numeric(1))
body <- sprintf('      "%s": %d', names(cnt), as.integer(cnt))
if (length(body) > 1) body[-length(body)] <- paste0(body[-length(body)], ",")
x <- c(x[seq_len(i)], body, x[k:length(x)])
tmp <- tempfile(fileext = ".json"); writeLines(x, tmp)
after <- jsonlite::fromJSON(tmp, simplifyVector = FALSE)
b0 <- before; b0$audit$ties <- NULL; a0 <- after; a0$audit$ties <- NULL
if (!identical(b0, a0)) stop("rewrite would change more than audit.ties; not written")
if (!identical(as.numeric(unlist(after$audit$ties)), unname(cnt))) stop("tie counts differ after rewrite")
file.copy(tmp, f, overwrite = TRUE); unlink(tmp)
cat("[INFO] audit.ties now holds counts per season; the rest of the file is unchanged\n")
