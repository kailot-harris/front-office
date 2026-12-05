# ==============================================================================
# tools/live_wp_model/models.R  (NFL_analytics#281)
#
# The four bake-off families, each fitted as a `full` (with timeouts) and a `no_timeouts`
# variant, and each returned as a contract ModelSpec (docs/live_wp_model_contract.md section 4).
# Every family is scored through lw_eval_spec() on the spec that ships, so the CV and final-test
# numbers describe exactly the exported model. A spec is passed through lw_spec_roundtrip()
# (JSON write + read) before scoring, so rounding in the file is part of what is scored.
#
# Tuning (xgboost, nnet): inner split by season inside the fold's training seasons only - fit on
# all training seasons but the last, validate on the last training season, pick the grid point
# with the lowest validation log loss, refit on all training seasons.
# ==============================================================================

# Feature sets (canonical names, products allowed). Timeout features only in `full`.
LW_FEATURES <- list(
  logistic = list(
    base = c("lead_scaled", "lead", "lead_scaled*frac_left", "pregame_margin", "pregame_x_frac",
             "ep_home", "ep_home*frac_left", "poss_home", "is_ot", "lead*is_ot", "ep_home*is_ot"),
    timeouts = c("timeouts_diff", "timeouts_diff*frac_left", "timeouts_diff*lead_scaled")
  ),
  tree = list(
    base = c("lead", "lead_scaled", "frac_left", "pregame_margin", "pregame_x_frac", "poss_home",
             "down", "ydstogo", "yardline_100", "ep_home", "is_ot"),
    timeouts = c("home_timeouts", "away_timeouts", "timeouts_diff")
  )
)

lw_feature_set <- function(kind, variant) {
  fs <- LW_FEATURES[[kind]]
  if (variant == "full") c(fs$base, fs$timeouts) else fs$base
}

lw_spec_json <- function(x) jsonlite::toJSON(x, auto_unbox = TRUE, digits = I(LIVE_WP_JSON_DIGITS),
                                             na = "null", null = "null")
lw_spec_roundtrip <- function(spec) jsonlite::fromJSON(lw_spec_json(spec), simplifyVector = FALSE)

lw_logloss_vec <- function(p, y, clip = LIVE_WP_PROB_CLIP) {
  p <- pmin(pmax(p, clip), 1 - clip)
  -(y * log(p) + (1 - y) * log(1 - p))
}

lw_nthreads <- function() max(1L, parallel::detectCores() - 2L)

# ---- logistic --------------------------------------------------------------------------------
lw_fit_logistic <- function(X, y, variant) {
  f <- lw_feature_set("logistic", variant)
  M <- cbind(1, lw_feature_matrix(X, f))
  fit <- glm.fit(M, y, family = binomial())
  b <- fit$coefficients
  spec <- list(family = "logistic", intercept = unname(b[1]),
               coef = setNames(as.list(unname(b[-1])), f))
  list(spec = lw_spec_roundtrip(spec), tuning = list())
}

# ---- gam ---------------------------------------------------------------------------------------
lw_gam_formula <- function(variant) {
  k <- LIVE_WP_GAM_K
  rhs <- c(sprintf("s(lead_scaled, k = %d)", k$lead_scaled),
           sprintf("te(frac_left, lead, k = c(%d, %d))", k$frac, k$lead),
           sprintf("te(frac_left, ep_home, k = c(%d, %d))", k$frac, k$ep),
           "pregame_margin", "pregame_x_frac", "poss_home", "is_ot")
  if (variant == "full") rhs <- c(rhs, sprintf("te(frac_left, timeouts_diff, k = c(%d, %d))", k$frac, k$timeouts))
  as.formula(paste("y ~", paste(rhs, collapse = " + ")))
}

lw_fit_gam <- function(X, y, variant) {
  d <- X; d$y <- y
  fit <- mgcv::bam(lw_gam_formula(variant), data = d, family = binomial(), discrete = TRUE,
                   nthreads = lw_nthreads())
  cf <- coef(fit)
  base <- X[1, , drop = FALSE]
  for (nm in names(base)) base[[nm]] <- 0
  # mgcv may reorder a smooth's variables in its label, so find the term by its variable set.
  term_on <- function(nd, vars) {
    lab <- NULL
    for (sm in fit$smooth) if (setequal(sm$term, vars) && length(sm$term) == length(vars)) lab <- sm$label
    if (is.null(lab)) stop("no smooth over ", paste(vars, collapse = ", "))
    pr <- predict(fit, newdata = nd, type = "terms")
    as.numeric(pr[, lab])
  }
  terms <- list()
    # Grid = training quantiles (dense where the data is) united with an even grid over the range
  # (the late-game tail, where lead_scaled jumps in large steps).
  rng <- range(X$lead_scaled)
  qx <- sort(unique(signif(c(quantile(X$lead_scaled, probs = seq(0, 1, length.out = LIVE_WP_GAM_1D_POINTS), names = FALSE),
                             seq(rng[1], rng[2], length.out = LIVE_WP_GAM_1D_POINTS)), LIVE_WP_JSON_DIGITS)))
  nd <- base[rep(1, length(qx)), ]; nd$lead_scaled <- qx
  terms[[length(terms) + 1]] <- list(type = "smooth1d", feature = "lead_scaled", x = qx,
                                     y = term_on(nd, "lead_scaled"))
  grid2 <- function(fx, fy, gx, gy) {
    g <- expand.grid(a = gx, b = gy)
    nd <- base[rep(1, nrow(g)), ]; nd[[fx]] <- g$a; nd[[fy]] <- g$b
    z <- matrix(term_on(nd, c(fx, fy)), nrow = length(gx), ncol = length(gy))
    list(type = "smooth2d", features = list(fx, fy), x = gx, y = gy,
         z = lapply(seq_along(gx), function(i) as.numeric(z[i, ])))
  }
  terms[[length(terms) + 1]] <- grid2("frac_left", "lead", LIVE_WP_GAM_FRAC_GRID, LIVE_WP_GAM_LEAD_GRID)
  terms[[length(terms) + 1]] <- grid2("frac_left", "ep_home", LIVE_WP_GAM_FRAC_GRID, LIVE_WP_GAM_EP_GRID)
  if (variant == "full") terms[[length(terms) + 1]] <- grid2("frac_left", "timeouts_diff", LIVE_WP_GAM_FRAC_GRID,
                                                             LIVE_WP_GAM_TO_GRID)
  for (f in c("pregame_margin", "pregame_x_frac", "poss_home", "is_ot")) {
    terms[[length(terms) + 1]] <- list(type = "linear", feature = f, coef = unname(cf[f]))
  }
  spec <- lw_spec_roundtrip(list(family = "gam", intercept = unname(cf["(Intercept)"]), terms = terms))
  # Grid error: exported grids vs mgcv's own linear predictor on a training sample.
  set.seed(LIVE_WP_SEED)
  idx <- sample.int(nrow(X), min(nrow(X), LIVE_WP_GRID_CHECK_ROWS))
  native <- as.numeric(predict(fit, newdata = X[idx, ], type = "link"))
  err <- abs(lw_eval_spec(spec, X[idx, ]) - native)
  list(spec = spec, tuning = list(grid_err_mean = mean(err), grid_err_p99 = unname(quantile(err, 0.99))))
}

# ---- xgboost -----------------------------------------------------------------------------------
lw_xgb_params <- function(g) {
  list(objective = "binary:logistic", eval_metric = "logloss", tree_method = "hist",
       eta = LIVE_WP_XGB_ETA, max_depth = as.integer(g$max_depth), min_child_weight = g$min_child_weight,
       subsample = LIVE_WP_XGB_SUBSAMPLE, base_score = LIVE_WP_XGB_BASE_SCORE, nthread = lw_nthreads())
}

lw_xgb_strip <- function(node) {
  if (!is.null(node$leaf)) return(list(nodeid = node$nodeid, leaf = node$leaf))
  list(nodeid = node$nodeid, split = node$split, split_condition = node$split_condition,
       yes = node$yes, no = node$no, missing = node$missing,
       children = lapply(node$children, lw_xgb_strip))
}

lw_fit_xgboost <- function(X, y, season, variant) {
  f <- lw_feature_set("tree", variant)
  M <- lw_feature_matrix(X, f)
  last <- max(season)
  itr <- which(season < last); iva <- which(season == last)
  dtr <- xgboost::xgb.DMatrix(M[itr, , drop = FALSE], label = y[itr])
  dva <- xgboost::xgb.DMatrix(M[iva, , drop = FALSE], label = y[iva])
  res <- lapply(seq_len(nrow(LIVE_WP_XGB_GRID)), function(k) {
    g <- LIVE_WP_XGB_GRID[k, ]
    set.seed(LIVE_WP_SEED)
    m <- xgboost::xgb.train(params = lw_xgb_params(g), data = dtr, nrounds = LIVE_WP_XGB_MAX_ROUNDS,
                            evals = list(val = dva), early_stopping_rounds = LIVE_WP_XGB_EARLY_STOP,
                            verbose = 0)
    ev <- attributes(m)$evaluation_log
    best <- which.min(ev$val_logloss)
    data.frame(max_depth = g$max_depth, min_child_weight = g$min_child_weight, nrounds = best,
               val_log_loss = ev$val_logloss[best])
  })
  res <- do.call(rbind, res)
  pick <- res[which.min(res$val_log_loss), ]
  dall <- xgboost::xgb.DMatrix(M, label = y)
  set.seed(LIVE_WP_SEED)
  m <- xgboost::xgb.train(params = lw_xgb_params(pick), data = dall, nrounds = pick$nrounds, verbose = 0)
  dump <- jsonlite::fromJSON(paste(xgboost::xgb.dump(m, dump_format = "json"), collapse = "
"), simplifyVector = FALSE)
  trees <- lapply(dump, lw_xgb_strip)
  # base_margin: the model's margin at an all-leaves-zero point = native margin - sum of leaves.
  spec0 <- list(family = "xgboost", base_margin = 0, features = as.list(f), trees = trees)
  spec0 <- lw_spec_roundtrip(spec0)
  set.seed(LIVE_WP_SEED)
  idx <- sample.int(nrow(X), min(nrow(X), LIVE_WP_GRID_CHECK_ROWS))
  native <- predict(m, xgboost::xgb.DMatrix(M[idx, , drop = FALSE]), outputmargin = TRUE)
  leaves <- lw_eval_spec(spec0, X[idx, ])
  bm <- stats::median(native - leaves)
  spec0$base_margin <- bm
  spec <- lw_spec_roundtrip(spec0)
  err <- abs(lw_eval_spec(spec, X[idx, ]) - native)
  list(spec = spec, tuning = list(grid = res, pick = pick, native_err_max = max(err)))
}

# ---- nnet --------------------------------------------------------------------------------------
lw_nnet_spec <- function(fit, f, center, scale) {
  p <- length(f); h <- fit$n[2]; w <- fit$wts
  W1 <- matrix(0, h, p); b1 <- numeric(h)
  for (j in seq_len(h)) {
    off <- (j - 1) * (p + 1)
    b1[j] <- w[off + 1]; W1[j, ] <- w[off + 1 + seq_len(p)]
  }
  off <- h * (p + 1)
  list(family = "nnet", features = as.list(f), center = as.numeric(center), scale = as.numeric(scale),
       W1 = lapply(seq_len(h), function(j) as.numeric(W1[j, ])), b1 = b1,
       W2 = w[off + 1 + seq_len(h)], b2 = w[off + 1])
}

lw_fit_nnet <- function(X, y, season, variant) {
  f <- lw_feature_set("tree", variant)
  M <- lw_feature_matrix(X, f)
  set.seed(LIVE_WP_SEED)
  sub <- if (nrow(M) > LIVE_WP_NNET_TRAIN_ROWS) sort(sample.int(nrow(M), LIVE_WP_NNET_TRAIN_ROWS)) else seq_len(nrow(M))
  center <- colMeans(M[sub, , drop = FALSE]); scale <- apply(M[sub, , drop = FALSE], 2, stats::sd)
  scale[!is.finite(scale) | scale == 0] <- 1
  S <- sweep(sweep(M, 2, center, "-"), 2, scale, "/")
  last <- max(season)
  itr <- sub[season[sub] < last]; iva <- which(season == last)
  if (length(itr) > LIVE_WP_NNET_TUNE_ROWS) { set.seed(LIVE_WP_SEED); itr <- sort(itr[sample.int(length(itr), LIVE_WP_NNET_TUNE_ROWS)]) }
  fit_one <- function(rows, g, maxit) {
    set.seed(LIVE_WP_SEED)
    nnet::nnet(S[rows, , drop = FALSE], y[rows], size = g$size, decay = g$decay, maxit = maxit,
               entropy = TRUE, trace = FALSE, MaxNWts = LIVE_WP_NNET_MAX_WEIGHTS)
  }
  res <- lapply(seq_len(nrow(LIVE_WP_NNET_GRID)), function(k) {
    g <- LIVE_WP_NNET_GRID[k, ]
    m <- fit_one(itr, g, LIVE_WP_NNET_TUNE_MAXIT)
    p <- as.numeric(predict(m, S[iva, , drop = FALSE]))
    data.frame(size = g$size, decay = g$decay, val_log_loss = mean(lw_logloss_vec(p, y[iva])))
  })
  res <- do.call(rbind, res)
  pick <- res[which.min(res$val_log_loss), ]
  m <- fit_one(sub, pick, LIVE_WP_NNET_MAXIT)
  spec <- lw_spec_roundtrip(lw_nnet_spec(m, f, center, scale))
  set.seed(LIVE_WP_SEED)
  idx <- sample.int(nrow(X), min(nrow(X), LIVE_WP_GRID_CHECK_ROWS))
  pn <- as.numeric(predict(m, S[idx, , drop = FALSE]))
  err <- abs(lw_sigmoid(lw_eval_spec(spec, X[idx, ])) - pn)
  list(spec = spec, tuning = list(grid = res, pick = pick, native_err_max = max(err)))
}

# ---- dispatcher --------------------------------------------------------------------------------
lw_fit_family <- function(family, variant, X, y, season) {
  switch(family,
         logistic = lw_fit_logistic(X, y, variant),
         gam = lw_fit_gam(X, y, variant),
         xgboost = lw_fit_xgboost(X, y, season, variant),
         nnet = lw_fit_nnet(X, y, season, variant),
         stop("unknown family ", family))
}
