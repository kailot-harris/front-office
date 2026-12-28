#!/usr/bin/env bash
# Cases for ci-changes.sh. Run from the repo root: bash .github/scripts/test-ci-changes.sh
set -uo pipefail
here="$(dirname "$0")"
fail=0
check() {
  local want="$1"; shift
  local got
  got="$(printf '%s\n' "$@" | bash "$here/ci-changes.sh" | tr '\n' ' ' | sed 's/ $//')"
  if [ "$got" = "$want" ]; then echo "ok    [$got] <- $*"; else echo "FAIL  want [$want] got [$got] <- $*"; fail=1; fi
}
check "web=true r=false"  web/components/Foo.tsx
check "web=false r=true"  R/gif_duration.R
check "web=true r=true"   .github/workflows/ci.yml
check "web=false r=false" README.md
check "web=false r=false" docs/some_note.md
check "web=true r=true"   web/public/data/archive/offseason_2026_editions.json
check "web=true r=true"   config.R
check "web=true r=true"   tests/fixtures/classification_fixture.json
check "web=true r=true"   build_offseason_monitor.R
check "web=true r=true"   web/app/page.tsx R/gif_duration.R
check "web=true r=true"   # empty list: diff unknown, run both

# A push that changes R sources but no web code runs the R tests only, even
# when web tests read the file (front-office#532).
pcheck() { CI_EVENT=push check "$@"; }
pcheck "web=false r=true"  config.R
pcheck "web=false r=true"  build_offseason_monitor.R tests/fixtures/classification_fixture.json
pcheck "web=false r=true"  .github/scripts/run-tests.R config.R
# Web code, web/public, the workflow or the R dependency list: as before.
pcheck "web=true r=false"  web/components/Foo.tsx
pcheck "web=true r=true"   config.R web/components/Foo.tsx
pcheck "web=true r=true"   config.R web/public/data/archive/offseason_2026_editions.json
pcheck "web=true r=true"   web/public/data/archive/offseason_2026_editions.json
pcheck "web=true r=true"   config.R .github/r-dependencies.txt
pcheck "web=true r=true"   config.R .github/workflows/ci.yml
pcheck "web=true r=true"   # empty list on a push still runs both
# Pull requests are unchanged.
CI_EVENT=pull_request check "web=true r=true" config.R
exit $fail
