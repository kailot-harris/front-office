# ==============================================================================
# tools/momentum_measures_render.R - Recipe 1 renderer & checker (#262)
# Usage:
#   Rscript tools/momentum_measures_render.R
#   Rscript tools/momentum_measures_render.R --check
#   Rscript tools/momentum_measures_render.R --check --posted-body <file>
#   Rscript tools/momentum_measures_render.R --check --posted-body=<file>
# ==============================================================================

args <- commandArgs(trailingOnly = TRUE)
CHECK_MODE <- "--check" %in% args

posted_body_file <- NULL
for (i in seq_along(args)) {
  if (args[i] == "--posted-body") {
    if (i == length(args)) stop("--posted-body requires a file path")
    posted_body_file <- args[i + 1L]
  } else if (grepl("^--posted-body=", args[i])) {
    posted_body_file <- sub("^--posted-body=", "", args[i])
  }
}
if (!is.null(posted_body_file) && !file.exists(posted_body_file)) {
  stop("Missing --posted-body file: ", posted_body_file)
}

# Minimal pure base R JSON parser for our results JSONs
parse_json_file <- function(path) {
  txt <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  if (grepl(":\\s*null\\b", txt)) {
    stop("Explicit JSON null found in ", path)
  }
  # Convert JSON to R list using safe regexes for our known flat/nested structure
  # Replace : with =, { with list(, } with ), [ with c(, ] with )
  # Better: use a small recursive descent or jsonlite if available
  if (requireNamespace("jsonlite", quietly = TRUE)) {
    return(jsonlite::fromJSON(txt, simplifyVector = TRUE))
  }
  # Base R fallback: parse simple JSON via R expression
  r_txt <- gsub("null", "NA", txt)
  r_txt <- gsub("true", "TRUE", r_txt)
  r_txt <- gsub("false", "FALSE", r_txt)
  r_txt <- gsub("\\{", "list(", r_txt)
  r_txt <- gsub("\\}", ")", r_txt)
  r_txt <- gsub("\\[", "c(", r_txt)
  r_txt <- gsub("\\]", ")", r_txt)
  r_txt <- gsub('"([^"]+)"\\s*:', "`\\1` =", r_txt)
  eval(parse(text = r_txt))
}

fit <- parse_json_file("docs/research/momentum_measures_fit_results.json")
res <- parse_json_file("docs/research/momentum_measures_study_results.json")

# Build flat lookup map
kv <- list(
  skill_version = res$settings$skill_version,
  issue = res$settings$issue,
  seed = res$settings$seed,
  source_commit = substr(res$audit$source_commit, 1L, 7L),
  rules_commit = "a6357e5",
  receipt_1 = "2026-12-25T15:20:13Z",
  receipt_2 = "2026-12-25T20:44:24Z",
  receipt_3 = "2026-12-25T20:44:31Z",
  receipt_4 = "2026-12-26T00:26:09Z",
  source_commit_full = res$audit$source_commit,
  data_md5 = res$audit$data_md5,
  data_size = res$audit$data_size,
  n_boot = res$settings$n_boot,
  n_perm = res$settings$n_perm,
  fit_n_obs = fit$primary_fit$n_eval,
  fit_n_total = fit$primary_fit$n_total,
  fit_n_dropped = fit$primary_fit$n_dropped_na,
  fit_rmse_base = fit$primary_fit$rmse_base,
  fit_rmse_ridge = fit$primary_fit$rmse_ridge,
  fit_rmse_diff = fit$primary_fit$rmse_diff,
  fit_ci_ts_low = fit$primary_fit$ci_team_season$ci_low,
  fit_ci_ts_high = fit$primary_fit$ci_team_season$ci_high,
  fit_ci_ts_blocks = fit$primary_fit$ci_team_season$n_blocks,
  fit_ci_tw_low = fit$primary_fit$ci_team_week$ci_low,
  fit_ci_tw_high = fit$primary_fit$ci_team_week$ci_high,
  fit_ci_tw_blocks = fit$primary_fit$ci_team_week$n_blocks,
  fit_detectable_size = fit$primary_fit$detectable_size,
  fit_perm_p = fit$primary_fit$perm_p,
  fit_n_fdr_sig = fit$primary_fit$n_fdr_sig,
  fit_verdict = fit$primary_fit$verdict,
  sens_2020_n_obs = fit$sensitivity_with_2020$n_eval,
  sens_2020_rmse_diff = fit$sensitivity_with_2020$rmse_diff,
  ho_v1_n_obs = res$holdout_v1$n_eval,
  ho_v1_rmse_base = res$holdout_v1$rmse_base,
  ho_v1_rmse_ridge = res$holdout_v1$rmse_ridge,
  ho_v1_rmse_diff = res$holdout_v1$rmse_diff,
  ho_n_obs = res$holdout$n_eval,
  ho_n_total = res$holdout$n_total,
  ho_n_dropped = res$holdout$n_dropped_na,
  ho_rmse_base = res$holdout$rmse_base,
  ho_rmse_ridge = res$holdout$rmse_ridge,
  ho_rmse_diff = res$holdout$rmse_diff,
  ho_ci_ts_low = res$holdout$ci_team_season$ci_low,
  ho_ci_ts_high = res$holdout$ci_team_season$ci_high,
  ho_ci_ts_blocks = res$holdout$ci_team_season$n_blocks,
  ho_ci_tw_low = res$holdout$ci_team_week$ci_low,
  ho_ci_tw_high = res$holdout$ci_team_week$ci_high,
  ho_ci_tw_blocks = res$holdout$ci_team_week$n_blocks,
  ho_detectable_size = res$holdout$detectable_size,
  ho_verdict = res$holdout$verdict,
  sec_ho_net1_n = res$secondary_holdout$net1_n,
  sec_ho_net1_rmse = res$secondary_holdout$net1_rmse_base,
  sec_ho_win_n = res$secondary_holdout$win_n,
  sec_ho_win_ll = res$secondary_holdout$win_logloss_base,
  sec_ho_win_brier = res$secondary_holdout$win_brier_base,
  sec_ho_win_auc = res$secondary_holdout$win_auc_base,
  dq_2019_reg = fit$data_quality$`2019`$reg_rows,
  dq_2020_reg = fit$data_quality$`2020`$reg_rows,
  dq_2021_reg = fit$data_quality$`2021`$reg_rows,
  dq_2022_reg = fit$data_quality$`2022`$reg_rows,
  dq_2023_reg = fit$data_quality$`2023`$reg_rows,
  dq_2024_reg = fit$data_quality$`2024`$reg_rows,
  dq_2025_reg = fit$data_quality$`2025`$reg_rows,
  dq_2026_reg = fit$data_quality$`2026`$reg_rows
)

format_val <- function(val, fmt) {
  if (fmt == "str") return(as.character(val))
  if (fmt == "int") return(sprintf("%d", as.integer(round(as.numeric(val)))))
  if (grepl("^f[0-9]+$", fmt)) {
    d <- as.integer(sub("^f", "", fmt))
    return(sprintf(paste0("%.", d, "f"), as.numeric(val)))
  }
  stop("Unknown format: ", fmt)
}

render_template <- function(tmpl_path) {
  lines <- readLines(tmpl_path, warn = FALSE, encoding = "UTF-8")
  out <- character(length(lines))
  for (i in seq_along(lines)) {
    line <- lines[i]
    m <- gregexpr("\\{\\{([a-zA-Z0-9_]+)\\|([a-zA-Z0-9_]+)\\}\\}", line, perl = TRUE)
    if (m[[1]][1] != -1L) {
      matches <- regmatches(line, m)[[1]]
      repls <- vapply(matches, function(tok) {
        inner <- sub("^\\{\\{(.*)\\}\\}$", "\\1", tok)
        parts <- strsplit(inner, "\\|")[[1]]
        k <- parts[1]; f <- parts[2]
        if (is.null(kv[[k]])) stop("Missing JSON key: ", k)
        format_val(kv[[k]], f)
      }, character(1))
      regmatches(line, m) <- list(repls)
    }
    out[i] <- line
  }
  out
}

# Recipe 1: typed_numbers() does NOT strip backtick code spans
typed_numbers <- function(lines) {
  hits <- list()
  for (i in seq_along(lines)) {
    m <- gregexpr("(?<![A-Za-z0-9_])[0-9]+(\\.[0-9]+)?(?![A-Za-z0-9_])", lines[i], perl = TRUE)
    if (m[[1]][1] != -1L) {
      toks <- regmatches(lines[i], m)[[1]]
      for (tk in toks) {
        hits[[length(hits) + 1L]] <- list(line = i, token = tk)
      }
    }
  }
  hits
}

check_literals <- function(tmpl_path, file_label, lit_df) {
  lines <- readLines(tmpl_path, warn = FALSE, encoding = "UTF-8")
  # Remove {{key|fmt}} placeholders before scanning for typed numbers
  clean_lines <- gsub("\\{\\{[a-zA-Z0-9_]+\\|[a-zA-Z0-9_]+\\}\\}", "PLACEHOLDER", lines, perl = TRUE)
  hits <- typed_numbers(clean_lines)
  allowed_classes <- c("year", "season", "issue", "section")
  bad <- character(0)
  for (h in hits) {
    sub_l <- lit_df[lit_df$file == file_label & lit_df$line == h$line & lit_df$token == h$token, , drop = FALSE]
    if (nrow(sub_l) == 0L) {
      bad <- c(bad, sprintf("%s:%d token '%s' not in literals.csv", file_label, h$line, h$token))
    } else if (!(sub_l$class[1] %in% allowed_classes)) {
      bad <- c(bad, sprintf("%s:%d token '%s' has disallowed class '%s'", file_label, h$line, h$token, sub_l$class[1]))
    }
  }
  if (length(bad) > 0L) stop("Literal check failed:\n", paste(bad, collapse = "\n"))
  # Decimal-value collision check: ensure no typed decimal in template matches a rounded JSON value
  dec_hits <- hits[grepl("\\.", vapply(hits, function(x) x$token, character(1)))]
  if (length(dec_hits) > 0L) {
    res_vals <- res[setdiff(names(res), c("settings", "audit"))]
    fit_vals <- fit[setdiff(names(fit), c("settings", "audit"))]
    json_nums <- suppressWarnings(as.numeric(c(unlist(res_vals), unlist(fit_vals))))
    json_nums <- json_nums[is.finite(json_nums)]
    for (dh in dec_hits) {
      d <- nchar(sub("^[^.]*\\.", "", dh$token))
      val <- as.numeric(dh$token)
      if (any(abs(round(abs(json_nums), d) - val) < 1e-12)) {
        stop(sprintf("Decimal collision in %s:%d token '%s' matches a JSON value", file_label, dh$line, dh$token))
      }
    }
  }
}

BANNED <- c(
  "caused", "best", "because", "spread", "odds", "bet", "betting", "bets",
  "wager", "wagers", "gambling", "edge", "value", "line", "won the game for",
  "slightly better", "a small gain", "leans", "significant",
  "shrunk", "grew", "stake", "stakes", "moneyline", "parlay",
  "sportsbook", "bookmaker", "vig", "vigorish", "over/under"
)
check_banned <- function(lines, file_label) {
  hits <- character(0)
  for (i in seq_along(lines)) {
    for (w in BANNED) {
      if (grepl(paste0("\\b", w, "\\b"), lines[i], ignore.case = TRUE, perl = TRUE)) {
        hits <- c(hits, sprintf("%s:%d banned word '%s'", file_label, i, w))
      }
    }
  }
  if (length(hits) > 0L) cat("BANNED WORD HITS (review must rule):\n", paste(hits, collapse = "\n"), "\n")
}

study_out <- render_template("docs/research/momentum_measures_study.md.tmpl")
pr_out <- render_template("docs/research/momentum_measures_pr_body.md.tmpl")

if (CHECK_MODE) {
  lit_df <- utils::read.csv("docs/research/momentum_measures_literals.csv", stringsAsFactors = FALSE, colClasses = c("character", "integer", "character", "character"))
  check_literals("docs/research/momentum_measures_study.md.tmpl", "momentum_measures_study.md.tmpl", lit_df)
  check_literals("docs/research/momentum_measures_pr_body.md.tmpl", "momentum_measures_pr_body.md.tmpl", lit_df)

  cur_study <- readLines("docs/research/momentum_measures_study.md", warn = FALSE, encoding = "UTF-8")
  cur_pr <- readLines("docs/research/momentum_measures_pr_body.md", warn = FALSE, encoding = "UTF-8")
  if (!identical(study_out, cur_study)) stop("momentum_measures_study.md differs from rendered output")
  if (!identical(pr_out, cur_pr)) stop("momentum_measures_pr_body.md differs from rendered output")
  if (!is.null(posted_body_file)) {
    cur_posted <- readLines(posted_body_file, warn = FALSE, encoding = "UTF-8")
    if (!identical(pr_out, cur_posted)) stop("Posted PR body differs from rendered momentum_measures_pr_body.md")
  }
  check_banned(study_out, "momentum_measures_study.md")
  check_banned(pr_out, "momentum_measures_pr_body.md")
  cat("RENDER CHECK PASSED.\n")
} else {
  writeLines(study_out, "docs/research/momentum_measures_study.md", useBytes = TRUE)
  writeLines(pr_out, "docs/research/momentum_measures_pr_body.md", useBytes = TRUE)
  cat("Rendered momentum_measures_study.md and momentum_measures_pr_body.md.\n")
}
