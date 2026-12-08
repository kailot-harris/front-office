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
check "web=false r=true"  injury_scraper.R
check "web=true r=true"   .github/workflows/ci.yml
check "web=false r=false" README.md
check "web=false r=false" docs/some_note.md
check "web=true r=true"   web/public/data/player_leaders.json
check "web=true r=true"   config.R
check "web=true r=true"   build_clutch_dataset.R
check "web=true r=true"   tools/write_data_manifest.R
check "web=true r=true"   tests/fixtures/live/possession_cases.json
check "web=true r=true"   docs/research/leader_reliability_study_results.json
check "web=true r=true"   web/app/page.tsx injury_scraper.R
check "web=true r=false"  docs/rotation_floor_study.md
check "web=true r=true"   # empty list: diff unknown, run both
exit $fail
