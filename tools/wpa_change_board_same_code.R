# ==============================================================================
# tools/wpa_change_board_same_code.R - issue 676: runs the unchanged cb_test_view() on three seeded real nights and
# compares every p value and listing with the study's stored nights. Writes docs/research/wpa_change_board_same_code.json.
# Usage: Rscript tools/wpa_change_board_same_code.R <scratch folder>
# ==============================================================================
S <- commandArgs(TRUE)[1]
for (f in c("R/atomic_write.R", "R/hot_players.R", "R/change_board_fields.R", "R/change_board.R", "tools/change_board_study_lib.R", "tools/wpa_change_board_lib.R")) source(f)
wcb_add_stats()
m <- readRDS(file.path(S, "board/main/meta.rds")); set.seed(WCB_SEED); nights <- as.character(sort(sample(m$nights, 3)))
RUNS <- c("real", "fixden", "shuffle3"); tests <- same_p <- same_listed <- listings <- 0
for (t in nights) { stored <- readRDS(file.path(S, "board/main", paste0(t, ".rds")))$rows
  for (rn in RUNS) { e <- m$d; e[c("min", unname(WCB_STATS))] <- as.data.frame(m$runs[[rn]])
    for (s in names(WCB_STATS)) for (n in WCB_WINDOWS) {
      a <- cb_test_view(e, s, n, t, cbs_night_seed(WCB_SEED, t)); b <- stored[stored$run == rn & stored$stat == s & stored$n == n, ]
      if (!setequal(a$id, b$id)) stop("different players tested: ", t, " ", rn, " ", s, " ", n)
      b <- b[match(a$id, b$id), ]; tests <- tests + nrow(a); same_p <- same_p + sum(a$p == b$p); same_listed <- same_listed + sum(a$listed == b$listed); listings <- listings + sum(a$listed) } } }
write_json_atomic(list(nights = nights, runs = RUNS, tests = tests, same_p = same_p, same_listed = same_listed, listings = listings), "docs/research/wpa_change_board_same_code.json", auto_unbox = TRUE)
cat(tests, "tests,", same_p, "same p,", same_listed, "same listing,", listings, "listings\n")
