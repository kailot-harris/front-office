#!/usr/bin/env bash
# Cases for use-host-r.sh. Run from the repo root: bash .github/scripts/test-use-host-r.sh
# Uses fake R folders in a temporary directory; needs no R and changes nothing else.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0

fake_r() { # <case> <folder version> <version it reports> [exit code]
  mkdir -p "$tmp/$1/R/$2/bin"
  printf '#!/usr/bin/env bash\nprintf %%s "%s"\nexit %s\n' "$3" "${4:-0}" > "$tmp/$1/R/$2/bin/Rscript"
  chmod +x "$tmp/$1/R/$2/bin/Rscript"
}

run() { # <case> <runner kind>
  local d="$tmp/$1"
  mkdir -p "$d/home" "$d/temp" "$d/R"
  : > "$d/out"; : > "$d/env"; : > "$d/path"
  [ -e "$d/os-release" ] || echo 'VERSION_CODENAME=resolute' > "$d/os-release"
  env -u NOT_CRAN HOST_R_ROOT="$d/R" HOST_R_OS_RELEASE="$d/os-release" RUNNER_KIND="$2" \
    RUNNER_TEMP="$d/temp" HOME="$d/home" GITHUB_OUTPUT="$d/out" GITHUB_ENV="$d/env" \
    GITHUB_PATH="$d/path" bash "$here/use-host-r.sh" 4.5 > "$d/log" 2>&1
}

expect() { # <label> <condition...>
  local label="$1"; shift
  if "$@"; then echo "ok    $label"; else echo "FAIL  $label"; fail=1; fi
}

warned() { grep -q '^::warning ' "$tmp/$1/log"; }
silent() { ! warned "$1"; }

refused() { # says found=false and leaves everything else alone
  local d="$tmp/$1"
  [ "$(cat "$d/out")" = "found=false" ] && [ ! -s "$d/env" ] && [ ! -s "$d/path" ] &&
    [ -z "$(ls -A "$d/home")" ]
}

fake_r good 4.4.9 4.4.9; fake_r good 4.5.3 4.5.3; fake_r good 4.5.10 4.5.10; fake_r good 4.50.1 4.50.1
run good self-hosted
expect "newest 4.5.x is used"        grep -qx "$tmp/good/R/4.5.10/bin" "$tmp/good/path"
expect "found=true"                  grep -qx "found=true" "$tmp/good/out"
expect "library path is unchanged"   grep -qx "R_LIBS_USER=$tmp/good/temp/Library" "$tmp/good/env"
expect "library folder exists"       test -d "$tmp/good/temp/Library"
expect "package source is set"       grep -qx "RSPM=https://packagemanager.posit.co/cran/__linux__/resolute/latest" "$tmp/good/env"
expect "six variables are set"       test "$(wc -l < "$tmp/good/env")" -eq 6
expect "profile names the source"    grep -q "__linux__/resolute/latest" "$tmp/good/home/.Rprofile"
expect "no temporary profile left"   test "$(ls -A "$tmp/good/home")" = ".Rprofile"

fake_r hosted 4.5.3 4.5.3;      run hosted github-hosted
expect "hosted runner: setup-r"      refused hosted
expect "hosted runner: no warning"   silent hosted
expect "R found: no warning"         silent good
run none self-hosted
expect "no R installed: setup-r"     refused none
expect "no R installed: warning"     warned none
fake_r minor 4.4.3 4.4.3;       run minor self-hosted
expect "only R 4.4: setup-r"         refused minor
fake_r broken 4.5.3 4.5.3 1;    run broken self-hosted
expect "R does not run: setup-r"     refused broken
expect "R does not run: warning"     warned broken
fake_r wrong 4.5.3 4.5.1;       run wrong self-hosted
expect "version mismatch: setup-r"   refused wrong
mkdir -p "$tmp/norelease"; echo 'ID=other' > "$tmp/norelease/os-release"
fake_r norelease 4.5.3 4.5.3;   run norelease self-hosted
expect "unknown release: setup-r"    refused norelease

[ "$fail" -eq 0 ] && echo "All cases passed."
exit "$fail"
