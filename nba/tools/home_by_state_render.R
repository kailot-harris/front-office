# ==============================================================================
# tools/home_by_state_render.R - render the #564 write-up from its results files
#
# Every figure in docs/research/home_by_state_study.md comes from a double-brace token in
# docs/research/home_by_state_study.template.md, evaluated against the study's own
# output files (results JSON, cells / per-season / comparisons CSVs, the second
# derivation, the first-pass copy and the hand-check CSVs). A token names its key, so
# each number is tied to where it came from. Literal numbers left in the template are
# rule constants, identifiers (issue numbers, seeds, game ids, commits) or play text.
#
# Usage: Rscript tools/home_by_state_render.R          (writes the .md)
#        Rscript tools/home_by_state_render.R --template T --out O   (another template, e.g. a PR body)
#        Rscript tools/home_by_state_render.R --check  (fails if the .md differs)
# Reads only docs/research/home_by_state_*; no R/ helpers, no data cache.
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
D <- file.path("docs", "research")
rd <- function(f, ...) read.csv(file.path(D, f), stringsAsFactors = FALSE, check.names = FALSE, ...)
RES <- fromJSON(file.path(D, "home_by_state_study_results.json"), simplifyVector = FALSE)
RED <- fromJSON(file.path(D, "home_by_state_rederive.json"), simplifyVector = FALSE)
FPJ <- fromJSON(file.path(D, "home_by_state_first_pass_results.json"), simplifyVector = TRUE)
CELLS <- rd("home_by_state_cells.csv")
PS <- rd("home_by_state_per_season.csv")
CMPT <- rd("home_by_state_comparisons.csv")
HC1 <- rd("home_by_state_round1_handcheck_results.csv", colClasses = c(game_id = "character"))
HC2 <- rd("home_by_state_round2_handcheck_results.csv", colClasses = c(game_id = "character"))
HC2F <- rd("home_by_state_round2_handcheck_stretches_final.csv", colClasses = c(game_id = "character"))
CAUSES <- rd("home_by_state_round2_causes.csv", colClasses = c(game_id = "character"))

# ---- formatting -----------------------------------------------------------------------------
f <- function(x, d = 1) {
  x <- round(as.numeric(x), d)
  x[x == 0] <- 0                                   # no "-0.0"
  formatC(x, format = "f", digits = d, big.mark = ",")
}
N <- function(x) formatC(round(as.numeric(x)), format = "d", big.mark = ",")
sg <- function(x, d = 1) { s <- f(x, d); ifelse(round(as.numeric(x), d) > 0, paste0("+", s), s) }
pct <- function(x, d = 1) paste0(f(100 * x, d), "%")

# ---- lookups (each stops on a missing key) ---------------------------------------------------
one <- function(df, cond, what) {
  r <- df[cond, , drop = FALSE]
  if (nrow(r) != 1) stop("lookup found ", nrow(r), " rows: ", what)
  r
}
row_c <- function(g, k) one(CELLS, CELLS$group == g & CELLS$key == k, paste(g, k))
row_ps <- function(s, k) one(PS, PS$group == as.character(s) & PS$key == k, paste(s, k))
row_cmp <- function(cmp, k) one(CMPT, CMPT$comparison == cmp & CMPT$key == k, paste(cmp, k))
C <- function(g, k, field = "estimate") row_c(g, k)[[field]]
E <- function(g, k, d = 1) f(C(g, k), d)
CI <- function(g, k, d = 1) { r <- row_c(g, k); sprintf("%s (%s to %s)", f(r$estimate, d), f(r$lo_game, d), f(r$hi_game, d)) }
SCI <- function(g, k, d = 1) { r <- row_c(g, k); sprintf("%s (%s to %s)", sg(r$estimate, d), f(r$lo_game, d), f(r$hi_game, d)) }
POSS <- function(g, k) { r <- row_c(g, k); sprintf("%s / %s", N(r$home_poss), N(r$road_poss)) }
G_IN <- function(g, k) N(C(g, k, "games_in_cell"))
CMPCI <- function(cmp, k, d = 1, signed = TRUE) {
  r <- row_cmp(cmp, k); e <- if (signed) sg(r$estimate, d) else f(r$estimate, d)
  sprintf("%s (%s to %s)", e, f(r$lo, d), f(r$hi, d))
}
CMPE <- function(cmp, k, d = 1) sg(row_cmp(cmp, k)$estimate, d)
J <- function(...) { x <- RES; for (p in list(...)) { x <- x[[p]]; if (is.null(x)) stop("missing JSON key ", paste(..., sep = ".")) }; x }
RJ <- function(...) { x <- RED; for (p in list(...)) { x <- x[[p]]; if (is.null(x)) stop("missing rederive key ", paste(..., sep = ".")) }; x }
AUD <- function(s, field) J("audit", "checks", as.character(s), field)
FP <- function(g, k, d = 2) {
  t <- FPJ$results$groups[[g]]; r <- t[t$key == k, ]
  if (nrow(r) != 1) stop("first-pass lookup ", g, " ", k)
  sprintf("%s (%s to %s)", f(r$estimate, d), f(r$lo_game, d), f(r$hi_game, d))
}
# minimum difference a group's interval could have detected (80% power, 5% two-sided):
# 2.8 standard errors, the standard error taken as the interval half-width / 1.96
MDE <- function(g, k, d = 1) { r <- row_c(g, k); f(2.8 * (r$hi_game - r$lo_game) / 2 / 1.96, d) }

# ---- seasons ---------------------------------------------------------------------------------
OLDER <- unlist(J("settings", "older")); HOLDOUT <- unlist(J("settings", "holdout")); CURRENT <- J("settings", "current")
KEPT_REG <- function(ss) paste(vapply(ss, function(s) N(AUD(s, "games_kept_regular")), ""), collapse = " / ")
DROP_REG <- function(ss) paste(vapply(ss, function(s) N(AUD(s, "regular_games_bad_any")), ""), collapse = ", ")
SUM_AUD <- function(ss, field) N(sum(vapply(ss, function(s) as.numeric(AUD(s, field)), 0)))
PG_RANGE <- function(field, d = 0, ss = c(OLDER, HOLDOUT, CURRENT)) {
  v <- vapply(ss, function(s) as.numeric(AUD(s, "per_game")[[field]]), 0)
  sprintf("%s to %s", f(min(v), d), f(max(v), d))
}
PG_MAX <- function(field, d = 3, ss = c(OLDER, HOLDOUT, CURRENT))
  f(max(vapply(ss, function(s) as.numeric(AUD(s, "per_game")[[field]]), 0)), d)

# per-season range of one key over a set of seasons; mean interval width
PS_RANGE <- function(k, ss = OLDER, d = 1) {
  v <- vapply(ss, function(s) row_ps(s, k)$estimate, 0); sprintf("%s to %s", f(min(v), d), f(max(v), d))
}
PS_WIDTH <- function(k, ss = OLDER, d = 0) f(mean(vapply(ss, function(s) { r <- row_ps(s, k); r$hi_game - r$lo_game }, 0)), d)

# range over cells (e.g. quarter possession counts, margin buckets)
RANGE <- function(g, keys, field = "estimate", d = 1, round_to = NULL) {
  v <- vapply(keys, function(k) as.numeric(C(g, k, field)), 0)
  if (!is.null(round_to)) return(sprintf("%s to %s", N(floor(min(v) / round_to) * round_to), N(ceiling(max(v) / round_to) * round_to)))
  sprintf("%s to %s", f(min(v), d), f(max(v), d))
}
QPOSS <- c(paste0("Q", 1:4, "|drop::per100"))
QPOSS_RANGE <- function(g) {
  v <- unlist(lapply(QPOSS, function(k) { r <- row_c(g, k); c(r$home_poss, r$road_poss) }))
  sprintf("%s to %s", N(floor(min(v) / 10000) * 10000), N(ceiling(max(v) / 10000) * 10000))
}
BKEYS <- function(side = "") unlist(lapply(c("BQ2", "BQ3", "BQ4"), function(q) paste0(q, " ", c("0-5", "6-10", "11-15", "16+"), side, "|drop::per100")))
# date and game intervals agree to within this much on the headline cells
DATE_GAP <- function(g, keys, d = 1) {
  v <- unlist(lapply(keys, function(k) { r <- row_c(g, k); abs(c(r$lo_game - r$lo_date, r$hi_game - r$hi_date)) }))
  f(max(v), d)
}
# who-led balance: mean of the home-ahead and road-ahead rows
BAL <- function(m, d = 1) f(mean(c(C("older13", paste0("CLL home_ahead|drop::", m)), C("older13", paste0("CLL road_ahead|drop::", m)))), d)

# ---- hand-checks -----------------------------------------------------------------------------
hc_sum <- function(h) {
  ex <- h$hand_home_poss == h$event_home_poss & h$hand_road_poss == h$event_road_poss
  td <- abs((h$hand_home_poss + h$hand_road_poss) - (h$event_home_poss + h$event_road_poss))
  list(n = nrow(h), exact = sum(ex), split = sum(!ex & td == 0), off1 = sum(td == 1), off2 = sum(td == 2),
       off3 = sum(td >= 3), hand = sum(h$hand_home_poss + h$hand_road_poss),
       event = sum(h$event_home_poss + h$event_road_poss), unclear = sum(as.logical(h$unclear)),
       pts_diff = sum(h$hand_home_pts != h$event_home_pts | h$hand_road_pts != h$event_road_pts))
}
H1 <- hc_sum(HC1); H2 <- hc_sum(HC2)
H2_HIGH <- function(d = 0) pct((H2$event - H2$hand) / H2$hand, d)
m2 <- merge(HC2, HC2F, by = "game_id", suffixes = c("", ".final"))
if (nrow(m2) != nrow(HC2)) stop("round-2 final stretches do not match the round-2 results")
P2_EQ <- sum(m2$hand_home_pts == m2$event_home_pts.final & m2$hand_road_pts == m2$event_road_pts.final)
P2_BAD <- m2[!(m2$hand_home_pts == m2$event_home_pts.final & m2$hand_road_pts == m2$event_road_pts.final), ]
P2_BAD_TXT <- paste(sprintf("%s: hand %d-%d, event %d-%d", P2_BAD$game_id, P2_BAD$hand_home_pts, P2_BAD$hand_road_pts,
                            P2_BAD$event_home_pts.final, P2_BAD$event_road_pts.final), collapse = "; ")
ne2 <- HC2$game_id[!(HC2$hand_home_poss == HC2$event_home_poss & HC2$hand_road_poss == HC2$event_road_poss)]
if (!setequal(ne2, CAUSES$game_id)) stop("round-2 causes file does not list exactly the inexact stretches")
CAUSE <- function(txt) N(sum(CAUSES$cause == txt))
H2_OFF <- N(H2$n - H2$exact)

# ---- added for the PR #577 review ------------------------------------------------------------
PBF <- fromJSON(file.path(D, "home_by_state_printed_before_final.json"), simplifyVector = FALSE)
PB <- function(g, k, d = 2) {
  r <- PBF$run2$groups[[g]][[k]]; if (is.null(r)) stop("printed-before-final lookup ", g, " ", k)
  sprintf("%s (%s to %s)", f(r$estimate, d), f(r$lo_game, d), f(r$hi_game, d))
}
SMK <- function(field, d = 2) { v <- PBF$smoke_run_2021_22[[field]]; if (is.null(v)) stop("smoke ", field); f(v, d) }
SENSJ <- fromJSON(file.path(D, "home_by_state_sensitivity_literal.json"), simplifyVector = TRUE)
SENS <- function(g, k, d = 1) {
  t <- SENSJ$groups[[g]]; r <- t[t$key == k, ]
  if (nrow(r) != 1) stop("sensitivity lookup ", g, " ", k)
  sprintf("%s (%s to %s)", f(r$estimate, d), f(r$lo_game, d), f(r$hi_game, d))
}
SENSCMP <- function(cmp, k, d = 1) {
  t <- SENSJ$comparisons; r <- t[t$comparison == cmp & t$key == k, ]
  if (nrow(r) != 1) stop("sensitivity comparison ", cmp, " ", k)
  sprintf("%s (%s to %s)", sg(r$estimate, d), f(r$lo, d), f(r$hi, d))
}
# verdict words come from the results (rows' verdict column), with the detectable size
V <- function(g, k) row_c(g, k)$verdict
VM <- function(g, k, d = 1) f(row_c(g, k)$mde, d)
CV <- function(cmp, k) row_cmp(cmp, k)$verdict
CVM <- function(cmp, k, d = 1) f(row_cmp(cmp, k)$mde, d)
# a comparison with its verdict and, unless beyond chance, the size it could detect
CMPV <- function(cmp, k, d = 1) {
  r <- row_cmp(cmp, k); s <- sprintf("%s: %s", CMPCI(cmp, k, d), r$verdict)
  if (r$verdict != "beyond chance") s <- sprintf("%s, could detect about %s", s, f(r$mde, d))
  s
}
CIV <- function(g, k, d = 1) {
  r <- row_c(g, k); s <- sprintf("%s: %s", CI(g, k, d), r$verdict)
  if (r$verdict != "beyond chance") s <- sprintf("%s, could detect about %s", s, f(r$mde, d))
  s
}
TEAMCI <- function(g, k, d = 1) { r <- row_c(g, k); sprintf("%s to %s", f(r$lo_team, d), f(r$hi_team, d)) }
DATECI <- function(g, k, d = 1) { r <- row_c(g, k); sprintf("%s to %s", f(r$lo_date, d), f(r$hi_date, d)) }
BLK <- function(g) { r <- row_c(g, "GAME|drop::per100"); sprintf("%s / %s / %s", N(r$blocks_game), N(r$blocks_date), N(r$blocks_team)) }
SEASON_CMPS <- CMPT[!grepl("within:", CMPT$comparison), ]
N_CMP <- N(nrow(SEASON_CMPS)); N_CMP_EX <- N(sum(SEASON_CMPS$excludes_zero))
Q_CMPS <- SEASON_CMPS[SEASON_CMPS$comparison == "holdout minus older13" & grepl("^(Q[1-4]|OT)\\|drop::per100$", SEASON_CMPS$key), ]
N_QCMP <- N(nrow(Q_CMPS)); N_QCMP_EX <- N(sum(Q_CMPS$excludes_zero))
WCMP <- function(g, a, b, d = 1) CMPV(paste(g, "within:", paste0(a, "|drop"), "minus", paste0(b, "|drop")), sprintf("%s|drop::per100 - %s|drop::per100", a, b), d)
# production constant, read from config.R
HCA <- local({
  l <- grep("^HCA_POINTS\\s*<-", readLines("config.R", warn = FALSE), value = TRUE)
  if (length(l) != 1) stop("HCA_POINTS not found once in config.R")
  as.numeric(sub("^HCA_POINTS\\s*<-\\s*([0-9.]+).*$", "\\1", l))
})
FINAL_CI <- function(g, d = 2) CI(g, "GAME|keep::per_game", d)
# game-drop reasons summed over regular seasons
DROP_WHY <- function(field, ss = c(OLDER, HOLDOUT, CURRENT)) SUM_AUD(ss, paste0("regular_games_bad_", field))
# round 2 on the stretches that hold a close-and-late possession
real2 <- (HC2$hand_home_poss + HC2$hand_road_poss + HC2$event_home_poss + HC2$event_road_poss) > 0
H2R <- hc_sum(HC2[real2, ])
H2_ZERO <- N(sum(!real2))
m2r <- m2[m2$game_id %in% HC2$game_id[real2], ]
P2R_EQ <- sum(m2r$hand_home_pts == m2r$event_home_pts.final & m2r$hand_road_pts == m2r$event_road_pts.final)
H2R_HIGH <- function(d = 0) pct((H2R$event - H2R$hand) / H2R$hand, d)
RC1_SAME <- if (isTRUE(J("results", "handcheck_round1_sample_same"))) "the same sample" else "a different sample"

# ---- added for the PR #577 re-review ------------------------------------------------------------
# verdict from whichever block intervals a stored row has (game, date, team), same rule as hbs_verdict
VERD <- function(r) {
  b <- intersect(c("game", "date", "team"), sub("^lo_", "", grep("^lo_(game|date|team)$", names(r), value = TRUE)))
  ex <- vapply(b, function(x) { lo <- r[[paste0("lo_", x)]]; hi <- r[[paste0("hi_", x)]]; lo > 0 || hi < 0 }, logical(1))
  if (all(ex)) "beyond chance" else if (!any(ex)) "cannot be told apart" else "checks disagree"
}
FPV <- function(g, k) { t <- FPJ$results$groups[[g]]; VERD(as.list(t[t$key == k, ])) }
PBV <- function(g, k) VERD(PBF$run2$groups[[g]][[k]])
SENSROW <- function(g, k) { t <- SENSJ$groups[[g]]; r <- t[t$key == k, ]; if (nrow(r) != 1) stop("sensitivity lookup ", g, " ", k); r }
SENSV <- function(g, k) SENSROW(g, k)$verdict
SENSCIV <- function(g, k, d = 1) { r <- SENSROW(g, k); sprintf("%s (%s to %s): %s", f(r$estimate, d), f(r$lo_game, d), f(r$hi_game, d), r$verdict) }
SCIV <- function(g, k, d = 1) sprintf("%s: %s", CI(g, k, d), V(g, k))
# points and possessions behind close and late, final vs literal assignment
LIT <- function(field) SENSROW("older13", "CL|drop::per100")[[field]]
FIN <- function(field) row_c("older13", "CL|drop::per100")[[field]]
# round-2 valid stretches: hand points against the literal assignment
LIT2 <- SENSJ$round2_stretches
m2l <- merge(m2r, LIT2[, c("game_id", "event_home_pts", "event_road_pts")], by = "game_id", suffixes = c("", ".lit"))
if (nrow(m2l) != nrow(m2r)) stop("literal round-2 stretches do not cover the valid ones")
P2L_EQ <- sum(m2l$hand_home_pts == m2l$event_home_pts.lit & m2l$hand_road_pts == m2l$event_road_pts.lit)
# where the final-score home margin interval sits against HCA_POINTS, per block choice
HCAV <- function(g) {
  r <- row_c(g, "GAME|keep::per_game")
  pos <- vapply(c("game", "date", "team"), function(b) {
    lo <- r[[paste0("lo_", b)]]; hi <- r[[paste0("hi_", b)]]
    if (hi < HCA) "below" else if (lo > HCA) "above" else "contains"
  }, character(1))
  if (length(unique(pos)) == 1) return(sprintf("all three block intervals %s the constant", if (pos[1] == "contains") "contain" else paste("lie", pos[1])))
  parts <- vapply(unique(pos), function(p) sprintf("%s on the %s block%s", if (p == "contains") "contains it" else paste(p, "it"),
                                                       paste(c(game = "game", date = "date", team = "team-season")[names(pos)[pos == p]], collapse = " and "), if (sum(pos == p) > 1) "s" else ""), character(1))
  sprintf("%s: checks disagree", paste(parts, collapse = ", "))
}
HCA_TEAM <- function(g, d = 2) TEAMCI(g, "GAME|keep::per_game", d)

# check results for the PR body, read from run logs (HBS_CHECK_LOGS = folder holding them)
LOGDIR <- Sys.getenv("HBS_CHECK_LOGS", "")
LOG <- function(name) {
  if (!nzchar(LOGDIR)) stop("HBS_CHECK_LOGS is not set")
  readLines(file.path(LOGDIR, name), warn = FALSE)
}
TESTLINE <- function(name) {
  l <- grep("^[0-9]+ checks, [0-9]+ failures$", LOG(name), value = TRUE)
  if (length(l) < 1) stop("no check count in ", name)
  l[length(l)]
}
PREPUSH <- function(name) {
  l <- LOG(name); t <- grep("^\\s*total [0-9]+s", l, value = TRUE)
  if (length(t) != 1) stop("no prepush total in ", name)
  paste(trimws(grep("^\\s*(PASS|FAIL)\\s", l, value = TRUE)), collapse = "; ")
}
PREPUSH_TOTAL <- function(name) trimws(grep("^\\s*total [0-9]+s", LOG(name), value = TRUE))
STAMP <- function(name) { l <- grep("^STARTED ", LOG(name), value = TRUE); if (length(l) != 1) stop("no STARTED line in ", name); sub("^STARTED ", "", l) }

# ---- render ---------------------------------------------------------------------------------
ca <- commandArgs(trailingOnly = TRUE)
argv <- function(flag, default) { i <- match(flag, ca); if (is.na(i)) default else ca[i + 1] }
TPL <- argv("--template", file.path(D, "home_by_state_study.template.md"))
tpl <- paste(readLines(TPL, encoding = "UTF-8", warn = FALSE), collapse = "\n")
m <- gregexpr("\\{\\{.*?\\}\\}", tpl)[[1]]
if (m[1] == -1) stop("template has no tokens")
toks <- regmatches(tpl, list(m))[[1]]
vals <- vapply(toks, function(t) {
  ex <- sub("^\\{\\{\\s*", "", sub("\\s*\\}\\}$", "", t))
  v <- tryCatch(eval(parse(text = ex)), error = function(e) stop("token ", t, ": ", conditionMessage(e)))
  if (length(v) != 1 || is.na(v)) stop("token ", t, " gave ", length(v), " values")
  as.character(v)
}, "")
out <- tpl
regmatches(out, list(m)) <- list(vals)
out <- paste0(out, "\n")
dst <- argv("--out", file.path(D, "home_by_state_study.md"))
if ("--check" %in% commandArgs(trailingOnly = TRUE)) {
  cur <- paste0(paste(readLines(dst, encoding = "UTF-8", warn = FALSE), collapse = "\n"), "\n")
  if (!identical(cur, out)) stop("home_by_state_study.md differs from the rendered template; rerun the renderer")
  message(sprintf("write-up matches the render (%d tokens)", length(toks)))
} else {
  con <- file(dst, "wb"); writeLines(out, con, sep = ""); close(con)
  message(sprintf("wrote %s (%d tokens)", dst, length(toks)))
}
