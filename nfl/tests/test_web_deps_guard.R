# tests/test_web_deps_guard.R  (front-office#252)
# Offline tests for publish_web.R's web dependency guard: before assertion G
# runs the vitest suite, web/node_modules must match web/package-lock.json.
# A stale install (vitest 4 under a vitest 5 lockfile) silently dropped the
# configured test timeout and blocked NFL publishes on 2026-12-03/04.
# Uses temp directories and a fake installer only; no npm, no network.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
suppressPackageStartupMessages(library(jsonlite))
root <- normalizePath(getwd(), winslash = "/")
source("tools/publish_web.R")
setwd(root)

ok("guard helpers are defined", exists(".pw_web_deps_drift", mode = "function") &&
     exists(".pw_ensure_web_deps", mode = "function"))

# A web/ dir with a lockfile and (optionally) an installed hidden lockfile.
# The root project entry has key "" in real lockfiles; the guard must skip it.
lock_pkgs <- setNames(
  list(list(name = "web"),
       list(version = "5.1.2", dev = TRUE),
       list(version = "19.2.0"),
       list(version = "0.25.0", optional = TRUE)),
  c("", "node_modules/vitest", "node_modules/react", "node_modules/@esbuild/linux-x64"))
mk <- function(installed = list("node_modules/vitest" = list(version = "5.1.2"),
                                "node_modules/react" = list(version = "19.2.0"))) {
  d <- tempfile("web_"); dir.create(d)
  writeLines(toJSON(list(lockfileVersion = 3, packages = lock_pkgs), auto_unbox = TRUE),
             file.path(d, "package-lock.json"))
  if (!is.null(installed)) {
    dir.create(file.path(d, "node_modules"))
    writeLines(toJSON(list(lockfileVersion = 3, packages = installed), auto_unbox = TRUE),
               file.path(d, "node_modules", ".package-lock.json"))
  }
  d
}
stale <- list("node_modules/vitest" = list(version = "4.1.12"),
              "node_modules/react" = list(version = "19.2.0"))
fake_install <- function(result_pkgs, status = 0L) {
  calls <- 0L
  f <- function(web_dir) {
    calls <<- calls + 1L
    writeLines(toJSON(list(lockfileVersion = 3, packages = result_pkgs), auto_unbox = TRUE),
               file.path(web_dir, "node_modules", ".package-lock.json"))
    status
  }
  list(f = f, calls = function() calls)
}

# --- drift detection ----------------------------------------------------------
ok("in-step install has no drift", length(.pw_web_deps_drift(mk())) == 0L)
dr <- .pw_web_deps_drift(mk(stale))
ok("stale vitest is reported with both versions",
   length(dr) == 1L && grepl("vitest", dr) && grepl("4.1.12", dr) && grepl("5.1.2", dr))
ok("an optional package absent on this platform is not drift",
   !any(grepl("esbuild", .pw_web_deps_drift(mk()))))
miss <- mk(list("node_modules/vitest" = list(version = "5.1.2")))
ok("a missing non-optional package is drift", any(grepl("react", .pw_web_deps_drift(miss))))
noh <- mk(); unlink(file.path(noh, "node_modules", ".package-lock.json"))
ok("a missing hidden lockfile is drift", length(.pw_web_deps_drift(noh)) >= 1L)

# --- ensure: reinstall only when needed ---------------------------------------
inst <- fake_install(stale)
r <- .pw_ensure_web_deps(mk(), install = inst$f)
ok("in-step install: ok, installer not called", isTRUE(r$ok) && inst$calls() == 0L)

good <- list("node_modules/vitest" = list(version = "5.1.2"),
             "node_modules/react" = list(version = "19.2.0"))
inst <- fake_install(good)
r <- .pw_ensure_web_deps(mk(stale), install = inst$f)
ok("stale install: installer called once and result ok", isTRUE(r$ok) && inst$calls() == 1L)
ok("stale install: detail says it reinstalled and why",
   any(grepl("npm ci", r$detail)) && any(grepl("4.1.12", r$detail)))

inst <- fake_install(stale, status = 1L)
r <- .pw_ensure_web_deps(mk(stale), install = inst$f)
ok("failed npm ci: not ok, says npm ci failed", !isTRUE(r$ok) && any(grepl("exit 1", r$detail)))

inst <- fake_install(stale, status = 0L)
r <- .pw_ensure_web_deps(mk(stale), install = inst$f)
ok("npm ci that leaves drift: not ok", !isTRUE(r$ok) && any(grepl("still", r$detail)))

if (failures > 0L) { cat(sprintf("\n%d failure(s)\n", failures)); quit(status = 1L) }
cat("\nall web deps guard tests passed\n")
