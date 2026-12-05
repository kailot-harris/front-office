# ==============================================================================
# tools/live_wp_model/features.R  (NFL_analytics#281)
#
# Canonical live-WP features (docs/live_wp_model_contract.md section 2), the EP table
# (section 3) and the R reference evaluator of a ModelSpec (section 4). Pure functions, no
# side effects; constants come from config.R (source it first).
# ==============================================================================

# Live state -> seconds left (contract: period <= 4 counts the remaining regulation quarters;
# overtime counts only the current period's clock).
lw_sec_left <- function(period, clock_sec) {
  ifelse(period <= LIVE_WP_REG_PERIODS, (LIVE_WP_REG_PERIODS - period) * LIVE_WP_PERIOD_SEC + clock_sec, clock_sec)
}

# ---- EP table ------------------------------------------------------------------------------
# Fit EP per down from nflfastR `ep` (training plays only; `plays` = lw_build_plays() rows) and tabulate it at the config breaks.
lw_fit_ep_table <- function(plays, seed = LIVE_WP_SEED,
                            yd_breaks = LIVE_WP_EP_YDSTOGO_BREAKS,
                            yl_breaks = LIVE_WP_EP_YARDLINE_BREAKS,
                            max_rows = LIVE_WP_EP_FIT_ROWS) {
  vals <- array(NA_real_, dim = c(4L, length(yd_breaks), length(yl_breaks)))
  grid <- expand.grid(ydstogo = yd_breaks, yardline_100 = yl_breaks)
  for (d in 1:4) {
    keep <- plays$down == d & !is.na(plays$ep) & plays$ydsToGo <= max(yd_breaks)
    sub <- data.frame(ep = plays$ep[keep], ydstogo = plays$ydsToGo[keep], yardline_100 = plays$yardline100[keep])
    if (nrow(sub) > max_rows) {
      set.seed(seed + d)
      sub <- sub[sample.int(nrow(sub), max_rows), ]
    }
    fit <- mgcv::bam(ep ~ te(ydstogo, yardline_100, k = c(6, 10)), data = sub, discrete = TRUE)
    pr <- as.numeric(predict(fit, newdata = grid))
    vals[d, , ] <- matrix(pr, nrow = length(yd_breaks), ncol = length(yl_breaks))
  }
  list(ydstogo_breaks = yd_breaks, yardline_breaks = yl_breaks, values = vals)
}

# EP table as contract JSON: values[down-1][i][j].
lw_ep_table_json <- function(tab) {
  list(ydstogo_breaks = tab$ydstogo_breaks, yardline_breaks = tab$yardline_breaks,
       values = lapply(1:4, function(d) lapply(seq_along(tab$ydstogo_breaks), function(i) as.numeric(tab$values[d, i, ]))))
}

# Interval index and weight for linear interpolation, inputs clamped to the grid.
.lw_interval <- function(x, br) {
  n <- length(br)
  xc <- pmin(pmax(x, br[1]), br[n])
  i <- findInterval(xc, br, all.inside = TRUE)
  t <- (xc - br[i]) / (br[i + 1] - br[i])
  list(i = i, t = t)
}

# Bilinear interpolation on a matrix z[i, j] at (x[i], y[j]).
lw_bilinear <- function(xv, yv, xb, yb, z) {
  a <- .lw_interval(xv, xb); b <- .lw_interval(yv, yb)
  i <- a$i; j <- b$i; tx <- a$t; ty <- b$t
  (1 - tx) * (1 - ty) * z[cbind(i, j)] + tx * (1 - ty) * z[cbind(i + 1, j)] +
    (1 - tx) * ty * z[cbind(i, j + 1)] + tx * ty * z[cbind(i + 1, j + 1)]
}

lw_ep_lookup <- function(down, ydstogo, yardline, tab) {
  out <- numeric(length(down))
  d <- pmin(pmax(as.integer(round(down)), 1L), 4L)
  for (k in 1:4) {
    idx <- which(d == k)
    if (length(idx)) out[idx] <- lw_bilinear(ydstogo[idx], yardline[idx], tab$ydstogo_breaks,
                                            tab$yardline_breaks, tab$values[k, , ])
  }
  out
}

# ---- Canonical features --------------------------------------------------------------------
# `st` is a data frame of live states with contract section 1 columns:
# lead, period, clockSec, pregameMargin, poss ('home'/'away'), down, ydsToGo, yardline100,
# homeTimeouts, awayTimeouts. Returns every canonical feature (section 2).
lw_features <- function(st, ep_tab, frac_eps = LIVE_WP_FRAC_EPS) {
  sec_left <- lw_sec_left(st$period, st$clockSec)
  frac_left <- sec_left / LIVE_WP_GAME_SEC
  poss_home <- ifelse(st$poss == "home", 1, -1)
  ep_off <- lw_ep_lookup(st$down, st$ydsToGo, st$yardline100, ep_tab)
  data.frame(
    lead = st$lead,
    sec_left = sec_left,
    frac_left = frac_left,
    is_ot = as.numeric(st$period > LIVE_WP_REG_PERIODS),
    lead_scaled = st$lead / sqrt(frac_left + frac_eps),
    pregame_margin = st$pregameMargin,
    pregame_x_frac = st$pregameMargin * frac_left,
    poss_home = poss_home,
    down = st$down,
    ydstogo = st$ydsToGo,
    yardline_100 = st$yardline100,
    ep_off = ep_off,
    ep_home = poss_home * ep_off,
    home_timeouts = st$homeTimeouts,
    away_timeouts = st$awayTimeouts,
    timeouts_diff = st$homeTimeouts - st$awayTimeouts
  )
}

# Value of a (possibly product) feature name such as "lead_scaled*is_ot".
lw_feature_value <- function(X, name) {
  parts <- strsplit(name, "*", fixed = TRUE)[[1]]
  v <- rep(1, nrow(X))
  for (p in parts) {
    if (!p %in% names(X)) stop("unknown canonical feature: ", p)
    v <- v * X[[p]]
  }
  v
}

lw_feature_matrix <- function(X, names) {
  m <- vapply(names, function(n) lw_feature_value(X, n), numeric(nrow(X)))
  if (is.null(dim(m))) m <- matrix(m, nrow = nrow(X))
  colnames(m) <- names
  m
}

# ---- ModelSpec evaluator (R reference; tests/test_live_wp_model.R holds an independent one) --
lw_eval_spec <- function(spec, X) {
  fam <- spec$family
  if (fam == "logistic") {
    z <- rep(spec$intercept, nrow(X))
    for (f in names(spec$coef)) z <- z + spec$coef[[f]] * lw_feature_value(X, f)
    return(z)
  }
  if (fam == "gam") {
    z <- rep(spec$intercept, nrow(X))
    for (tm in spec$terms) {
      if (tm$type == "linear") {
        z <- z + tm$coef * lw_feature_value(X, tm$feature)
      } else if (tm$type == "smooth1d") {
        x <- unlist(tm$x); y <- unlist(tm$y)
        v <- lw_feature_value(X, tm$feature)
        a <- .lw_interval(v, x)
        z <- z + (1 - a$t) * y[a$i] + a$t * y[a$i + 1]
      } else if (tm$type == "smooth2d") {
        zz <- do.call(rbind, lapply(tm$z, unlist))
        z <- z + lw_bilinear(lw_feature_value(X, tm$features[[1]]), lw_feature_value(X, tm$features[[2]]),
                             unlist(tm$x), unlist(tm$y), zz)
      } else stop("unknown gam term type: ", tm$type)
    }
    return(z)
  }
  if (fam == "xgboost") {
    M <- lw_feature_matrix(X, unlist(spec$features))
    z <- rep(spec$base_margin, nrow(X))
    for (tr in spec$trees) z <- z + .lw_eval_tree(tr, M)
    return(z)
  }
  if (fam == "nnet") {
    M <- lw_feature_matrix(X, unlist(spec$features))
    Xs <- sweep(sweep(M, 2, unlist(spec$center), "-"), 2, unlist(spec$scale), "/")
    W1 <- do.call(rbind, lapply(spec$W1, unlist))
    H <- 1 / (1 + exp(-(Xs %*% t(W1) + matrix(unlist(spec$b1), nrow(Xs), nrow(W1), byrow = TRUE))))
    return(as.numeric(H %*% unlist(spec$W2) + spec$b2))
  }
  stop("unknown family: ", fam)
}

# Round doubles to the nearest 32-bit float (JavaScript Math.fround). xgboost stores features
# and split thresholds as 32-bit floats, so splits compare in float32; leaves sum in double.
lw_f32 <- function(x) {
  if (!length(x)) return(numeric(0))
  out <- readBin(writeBin(as.numeric(x), raw(), size = 4), "numeric", size = 4, n = length(x))
  out[is.na(x)] <- NA_real_
  out
}

# Flatten one xgboost JSON-dump tree into node vectors, then route all rows level by level.
.lw_flatten_tree <- function(node, acc = NULL) {
  if (is.null(acc)) acc <- new.env()
  id <- as.character(node$nodeid)
  if (!is.null(node$leaf)) {
    acc[[id]] <- list(leaf = node$leaf)
  } else {
    acc[[id]] <- list(split = node$split, cond = node$split_condition, yes = node$yes, no = node$no,
                      missing = node$missing)
    for (ch in node$children) .lw_flatten_tree(ch, acc)
  }
  acc
}

.lw_eval_tree <- function(tree, M) {
  acc <- .lw_flatten_tree(tree)
  ids <- as.integer(ls(acc)); n <- max(ids) + 1L
  is_leaf <- rep(TRUE, n); leaf <- numeric(n); feat <- character(n); cond <- numeric(n)
  yes <- integer(n); no <- integer(n); miss <- integer(n)
  for (k in ids) {
    nd <- acc[[as.character(k)]]
    if (!is.null(nd$leaf)) { leaf[k + 1] <- nd$leaf } else {
      is_leaf[k + 1] <- FALSE; feat[k + 1] <- nd$split; cond[k + 1] <- nd$cond
      yes[k + 1] <- nd$yes; no[k + 1] <- nd$no; miss[k + 1] <- nd$missing
    }
  }
  col <- match(feat, colnames(M))
  cond <- lw_f32(cond)
  cur <- rep(as.integer(tree$nodeid), nrow(M))
  repeat {
    active <- which(!is_leaf[cur + 1])
    if (!length(active)) break
    nd <- cur[active] + 1L
    x <- lw_f32(M[cbind(active, col[nd])])
    nxt <- ifelse(is.na(x), miss[nd], ifelse(x < cond[nd], yes[nd], no[nd]))
    cur[active] <- nxt
  }
  leaf[cur + 1]
}

lw_sigmoid <- function(z) 1 / (1 + exp(-z))
