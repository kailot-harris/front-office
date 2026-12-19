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
check "web=false r=false" docs/SCHEDULING.md
check "web=true r=true"   web/public/data/manifest.json
check "web=true r=true"   config.R
check "web=true r=true"   build_momentum_board.R
check "web=true r=true"   tests/fixtures/classification_fixture.json
check "web=true r=true"   web/app/page.tsx R/gif_duration.R
check "web=true r=true"   # empty list: diff unknown, run both

# A push to main (NFL_analytics#444): published data runs the R tests only;
# everything else is classified as on a pull request.
pcheck() { CI_EVENT=push check "$@"; }
pcheck "web=false r=true"  web/public/data/teams_index.json web/public/data/flow/_state.json
pcheck "web=true r=true"   web/public/data/teams_index.json web/components/Foo.tsx
pcheck "web=true r=true"   web/public/media/clip.gif
pcheck "web=true r=false"  web/components/Foo.tsx
pcheck "web=false r=true"  R/gif_duration.R
pcheck "web=true r=true"   # empty list on a push still runs both
CI_EVENT=pull_request check "web=true r=true" web/public/data/teams_index.json
exit $fail
