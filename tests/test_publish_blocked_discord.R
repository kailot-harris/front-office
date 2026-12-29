# ==============================================================================
# tests/test_publish_blocked_discord.R
#
# A blocked live publish posts to Discord through DISCORD_WEBHOOK when neither of
# publish_web.R's own names is set. Successful publishes do not use that fallback,
# and neither does slot A, whose wrapper (run_slot_a.ps1) posts the block itself.
#
# Every post goes to a recording fake; nothing reaches Discord.
#
# Usage: Rscript tests/test_publish_blocked_discord.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)
source(file.path(REPO_ROOT, "tools", "publish_web.R"))

n_pass <- 0L; n_fail <- 0L
check <- function(cond, label) {
  if (isTRUE(cond)) { n_pass <<- n_pass + 1L; cat("  PASS:", label, "\n") }
  else { n_fail <<- n_fail + 1L; cat("  FAIL:", label, "\n") }
}

NAMES <- c("NBA_DISCORD_WEBHOOK", "DISCORD_WEBHOOK_URL", "DISCORD_WEBHOOK", "FRONT_OFFICE_SLOT")
fake_url <- function(x) paste0("https://example.invalid/", x)

make_result <- function(blocked) list(
  dry_run = FALSE, blocked = blocked, published = !blocked, run_start = as.POSIXct("2026-12-29 02:11:00"),
  assertions_passed = "A", stage_warnings = character(0), slate_published = NULL,
  checks = list(list(id = "G", name = "web dataset contracts", pass = !blocked, fatal = TRUE,
                     summary = "781/783 passed, 2 NEW", detail = character(0))))

# Runs the notifier with only `env` set; returns the URLs and bodies posted.
post_with <- function(blocked, env = list(), status = 204L) {
  old <- Sys.getenv(NAMES, unset = NA)
  on.exit(for (n in NAMES) if (is.na(old[[n]])) Sys.unsetenv(n) else do.call(Sys.setenv, setNames(list(old[[n]]), n)))
  Sys.unsetenv(NAMES)
  if (length(env)) do.call(Sys.setenv, env)
  rec <- new.env(); rec$urls <- character(0); rec$bodies <- list()
  rec$log <- capture.output(rec$ok <- .pw_notify_discord(make_result(blocked), poster = function(url, body) {
    rec$urls <- c(rec$urls, url); rec$bodies <- c(rec$bodies, list(body)); list(status_code = status)
  }), type = "message")
  rec
}

r <- post_with(TRUE, list(DISCORD_WEBHOOK = fake_url("shared")))
check(identical(r$urls, fake_url("shared")), "blocked: falls back to DISCORD_WEBHOOK")
check(isTRUE(r$ok), "blocked: reports the post as sent")
check(length(r$bodies) == 1L && grepl("BLOCKED", r$bodies[[1]]$embeds[[1]]$title), "blocked: the message says BLOCKED")
check(length(r$bodies) == 1L && grepl("2 NEW", r$bodies[[1]]$embeds[[1]]$fields[[4]]$value), "blocked: the message names the failed check")
check(!any(grepl("example.invalid", r$log)), "the webhook address is never logged")

r <- post_with(TRUE, list(DISCORD_WEBHOOK = fake_url("shared"), FRONT_OFFICE_SLOT = "B"))
check(length(r$urls) == 1L, "blocked in slot B: posted")
r <- post_with(TRUE, list(DISCORD_WEBHOOK = fake_url("shared"), FRONT_OFFICE_SLOT = "A"))
check(length(r$urls) == 0L, "blocked in slot A: left to the slot wrapper, no second message")
r <- post_with(FALSE, list(DISCORD_WEBHOOK = fake_url("shared")))
check(length(r$urls) == 0L, "published: DISCORD_WEBHOOK is not used")
r <- post_with(TRUE, list(NBA_DISCORD_WEBHOOK = fake_url("nba"), DISCORD_WEBHOOK = fake_url("shared")))
check(identical(r$urls, fake_url("nba")), "NBA_DISCORD_WEBHOOK still comes first")
r <- post_with(TRUE, list(DISCORD_WEBHOOK_URL = fake_url("url"), DISCORD_WEBHOOK = fake_url("shared")))
check(identical(r$urls, fake_url("url")), "DISCORD_WEBHOOK_URL still comes before DISCORD_WEBHOOK")
r <- post_with(TRUE)
check(length(r$urls) == 0L && any(grepl("skipping Discord", r$log)), "nothing set: skipped, and the log says so")
r <- post_with(TRUE, list(DISCORD_WEBHOOK = fake_url("shared")), status = 500L)
check(!isTRUE(r$ok) && any(grepl("\\[WARN\\]", r$log)), "a failed post is a warning, not an error")

cat(sprintf("\n%d passed, %d failed\n", n_pass, n_fail))
if (n_fail > 0L) quit(status = 1L)
