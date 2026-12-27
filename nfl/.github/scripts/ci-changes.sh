#!/usr/bin/env bash
# Decide which CI jobs a pull request needs (front-office#302).
#
# Reads changed paths, one per line, on stdin. Prints `web=true|false` and
# `r=true|false`, ready to append to $GITHUB_OUTPUT. Run from the repo root.
#
# The rule of thumb is: when in doubt, run the job. A false skip lets a broken
# change merge; a false run only costs minutes.
#
#   .github/**        both (workflow, CI scripts, R dependency list)
#   web/public/**     both (R tests check the published data and media there),
#                     except web/public/data/** on a push to main: r only
#                     (NFL_analytics#444; see CI_EVENT below)
#   web/**            web
#   docs/**           neither, unless a web or R test names that file (see
#                     `read_by` below), in which case that side runs
#   top-level *.md    neither (README, CLAUDE.md, findings notes)
#   anything else     r, plus web when web tests, scripts, lib or published
#                     data name that file, or it is under tests/fixtures/
#                     (shared fixtures)
#
# "Reads by name" is a fixed-string git grep for the file's basename. Web tests
# build these paths from parts (path.join(cwd, '..', 'config.R')), so the full
# path never appears; the basename does. A common basename can match something
# unrelated, which only makes the job run when it didn't need to.
#
# An empty list (the diff could not be computed) runs both.
#
# CI_EVENT (optional env): the GitHub event name. On `push` (to main), the web
# job runs only when the push holds web code (web/** outside web/public/data/)
# or a .github file that is not an R script. Everything else, R sources and
# published data included, selects the R job at most (front-office#532): an
# R-only merge would otherwise start the web tier for any file web tests read,
# and for those the nightly run is the web check on main. A file under
# web/public/data/ runs the R tests only. For the pipeline publishes made by
# tools/publish_web.R, its contracts assertion already ran the web contract and
# component suites on that data before the commit. The results refresh and
# game-flow archive commits come from other scripts, not checked for that; for
# them the nightly run is the web check. The full web tier (build, Playwright)
# on every data push would hold the one-slot CI host far longer than the R
# suite. Any other event keeps the rule above, so pull requests are
# unchanged.
set -euo pipefail

web=false
r=false
seen=false
web_code=false   # a changed path that may start the web job on a push

# web/public/data is included because some web tests take the files they read
# from published JSON (a methodology file lists its source scripts).
WEB_READERS=(web/tests web/scripts web/lib web/public/data)
WEB_TESTS=(web/tests)
R_TESTS=(tests)

read_by() {
  # read_by <basename> <dir>...: true when any tracked file under the dirs
  # mentions the basename.
  local name="$1"; shift
  git grep -qF -- "$name" -- "$@" 2>/dev/null
}

while IFS= read -r path || [ -n "$path" ]; do
  path="${path%$'\r'}"
  [ -z "$path" ] && continue
  seen=true
  base="${path##*/}"
  case "$path" in
    .github/*)
      web=true; r=true
      [[ "$path" == *.R ]] || web_code=true ;;
    web/public/data/*)
      r=true
      if [ "${CI_EVENT:-}" != "push" ]; then web=true; fi ;;
    web/public/*)
      web=true; r=true; web_code=true ;;
    web/*)
      web=true; web_code=true ;;
    docs/*)
      # Some tests read files under docs/ (a study's JSON results, a study
      # write-up). Only the test folders are searched: tools and scripts
      # mention docs in comments far more often than they read them.
      if read_by "$base" "${WEB_TESTS[@]}"; then web=true; fi
      if read_by "$base" "${R_TESTS[@]}"; then r=true; fi
      ;;
    *.md)
      # Top-level *.md (README, CLAUDE, findings notes): no test reads them;
      # the mentions are comments. A nested .md elsewhere falls to the default.
      if [[ "$path" == */* ]]; then
        r=true
        if read_by "$base" "${WEB_READERS[@]}"; then web=true; fi
      fi
      ;;
    *)
      r=true
      if [[ "$path" == tests/fixtures/* ]] || read_by "$base" "${WEB_READERS[@]}"; then
        web=true
      fi
      ;;
  esac
done

if [ "$seen" = false ]; then
  web=true; r=true
elif [ "${CI_EVENT:-}" = "push" ] && [ "$web_code" = false ]; then
  web=false
fi

echo "web=$web"
echo "r=$r"
