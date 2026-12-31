#!/usr/bin/env bash
# Cases for tools/merge_when_green.sh (NBA_analytics#660), run against a fake
# `gh` and `date`, so nothing touches GitHub and timeouts take no real time.
# Run from the repo root: bash .github/scripts/test-merge-when-green.sh
set -uo pipefail
root="$(pwd)"
script="${MERGE_SCRIPT:-$root/tools/merge_when_green.sh}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"

cat > "$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view")
    case "$*" in
      *baseRefName*)
        [ -f "$FAKE/base-fails" ] && { echo "HTTP 502" >&2; exit 1; }
        if [ -f "$FAKE/base-empty" ]; then echo; else echo main; fi ;;
      *) echo "OPEN $FAKE_SHA" ;;
    esac ;;
  "pr checks")
    # checks.N answers the Nth poll; the last one written repeats.
    n=$(( $(cat "$FAKE/polls" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$FAKE/polls"
    while [ "$n" -gt 1 ] && [ ! -f "$FAKE/checks.$n" ]; do n=$((n - 1)); done
    cat "$FAKE/checks.$n" 2>/dev/null ;;
  "pr merge")
    echo "$*" > "$FAKE/merged" ;;
  "api "*)
    case "$*" in
      *"/pulls/7/files"*) [ -f "$FAKE/files" ] || { echo "HTTP 500" >&2; exit 1; }; cat "$FAKE/files" ;;
      *"/contents/.github/expected-checks.txt"*)
        ref=""; for a in "$@"; do case "$a" in ref=*) ref="${a#ref=}" ;; esac; done
        [ "$ref" = "$FAKE_SHA" ] && ref=head
        [ -n "$ref" ] || ref=main # GitHub reads the default branch for an empty ref
        [ -f "$FAKE/list.$ref" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
        cat "$FAKE/list.$ref" ;;
      *) echo "fake gh: unexpected: $*" >&2; exit 99 ;;
    esac ;;
  *) echo "fake gh: unexpected: $*" >&2; exit 99 ;;
esac
FAKE
cat > "$tmp/bin/date" <<'FAKE'
#!/usr/bin/env bash
# Each call is 20 seconds after the one before.
n=$(( $(cat "$FAKE/clock" 2>/dev/null || echo 0) + 20 )); echo "$n" > "$FAKE/clock"
echo "$n"
FAKE
chmod +x "$tmp/bin/gh" "$tmp/bin/date"

export FAKE_SHA=0123456789012345678901234567890123456789
fail=0

# rows "pass:Name" "pending:Other" -> bucket<TAB>name lines
rows() { local r; for r in "$@"; do printf '%s\t%s\n' "${r%%:*}" "${r#*:}"; done; }

# new_case: a PR that does not touch the list; main's list has three names.
new_case() {
  FAKE="$(mktemp -d "$tmp/case.XXXX")"; export FAKE
  printf '# comment\n\nQuick checks (a, b 5/6)\nWeb suite\nR pipeline tests\n' > "$FAKE/list.main"
  echo "web/app/page.tsx" > "$FAKE/files"
}
quick='pass:Quick checks (a, b 5/6)'
all=("$quick" 'pass:Web suite' 'pass:R pipeline tests')

run() {
  out="$(PATH="$tmp/bin:$PATH" MERGE_WHEN_GREEN_POLL_SEC=0 bash "$script" 7 "$FAKE_SHA" --timeout-min 2 "$@" 2>&1)"
  code=$?
}

# expect <label> <exit code> <merged yes|no> [text the output must hold]
expect() {
  local merged=no
  [ -f "$FAKE/merged" ] && merged=yes
  if [ "$code" = "$2" ] && [ "$merged" = "$3" ] && { [ -z "${4:-}" ] || printf '%s' "$out" | grep -qF -- "$4"; }; then
    echo "ok    $1"
  else
    echo "FAIL  $1: want exit=$2 merged=$3 text='${4:-}', got exit=$code merged=$merged"
    printf '%s\n' "$out" | sed 's/^/        /'
    fail=1
  fi
}

new_case; rows "${all[@]}" > "$FAKE/checks.1"; run
expect "a. all expected passed: merges" 0 yes
grep -qF -- "--squash --match-head-commit $FAKE_SHA" "$FAKE/merged" 2>/dev/null || { echo "FAIL  merge flags changed"; fail=1; }

new_case; rows "$quick" 'pass:R pipeline tests' > "$FAKE/checks.1"; run
expect "b. one expected check never listed: refused, named" 1 no "never reported after 2 min: Web suite"
expect "b. it waited before giving up" 1 no "waiting: expected check(s) not listed yet: Web suite"

new_case; rows "$quick" 'pass:R pipeline tests' > "$FAKE/checks.1"
cp "$FAKE/checks.1" "$FAKE/checks.2"; rows "${all[@]}" > "$FAKE/checks.3"; run
expect "c. missing check appears later and passes: merges" 0 yes "All 3 check(s) passed"

new_case; rm "$FAKE/list.main"; rows "${all[@]}" > "$FAKE/checks.1"; run
expect "d. no list: refused" 1 no "cannot read .github/expected-checks.txt"

new_case; printf '# only a comment\n\n' > "$FAKE/list.main"; rows "${all[@]}" > "$FAKE/checks.1"; run
expect "d. list with no names: refused" 1 no "names no checks"

new_case; rm "$FAKE/files"; rows "${all[@]}" > "$FAKE/checks.1"; run
expect "d. changed files unreadable: refused" 1 no "cannot list the files"

new_case; rows "$quick" 'pass:Web suite' 'skipping:R pipeline tests' > "$FAKE/checks.1"; run
expect "e. skipped counts as passed (a .github-only or web-only PR)" 0 yes

new_case; rows "$quick" 'fail:Web suite' 'pass:R pipeline tests' > "$FAKE/checks.1"; run
expect "f. failed check blocks" 1 no "failed or cancelled check(s): Web suite"

new_case; rows "${all[@]}" 'pending:Extra job' > "$FAKE/checks.1"; run
expect "unexpected pending check still blocks" 1 no "checks still running"

new_case; : > "$FAKE/checks.1"; run
expect "no checks at all: refused" 1 no "has no checks"

new_case; rows 'pass:Web suite extra' "$quick" 'pass:R pipeline tests' > "$FAKE/checks.1"; run
expect "names match whole, not as a prefix" 1 no "never reported after 2 min: Web suite"

new_case; printf 'Web suite\r\n' > "$FAKE/list.main"; rows 'pass:Web suite' > "$FAKE/checks.1"; run
expect "CRLF list is read" 0 yes

new_case; echo "Web suite" > "$FAKE/list.head"; rows "$quick" 'pass:R pipeline tests' > "$FAKE/checks.1"; run
expect "PR that leaves the list alone: base list applies" 1 no "never reported after 2 min: Web suite"

new_case; rm "$FAKE/list.main"; echo "Web suite" > "$FAKE/list.head"
echo ".github/expected-checks.txt" >> "$FAKE/files"; rows 'pass:Web suite' > "$FAKE/checks.1"; run
expect "PR that changes the list: head list applies" 0 yes

new_case; echo ".github/expected-checks.txt" >> "$FAKE/files"; rows "${all[@]}" > "$FAKE/checks.1"; run
expect "PR that deletes the list: refused" 1 no "cannot read .github/expected-checks.txt"

new_case; : > "$FAKE/base-fails"; rows "${all[@]}" > "$FAKE/checks.1"; run
expect "d. base branch lookup fails: refused" 1 no "refused: cannot read the base branch"

new_case; : > "$FAKE/base-empty"; rows "${all[@]}" > "$FAKE/checks.1"; run
expect "d. base branch comes back empty: refused" 1 no "refused: cannot read the base branch"

new_case; rows "${all[@]}" > "$FAKE/checks.1"; run --dry-run
expect "dry run does not merge" 0 no "dry run: would run"

# This repo's list must name exactly the jobs its pull_request workflows run.
# A workflow with a `paths:` filter reports nothing on other PRs, so its jobs
# cannot be listed; this repo has none.
jobs="$(for f in "$root"/.github/workflows/*.yml; do
  grep -qE '^  pull_request:' "$f" || continue
  tr -d '\r' < "$f" | awk '
    /^jobs:/ { in_jobs = 1; next }
    in_jobs && /^[^ #]/ { in_jobs = 0 }
    in_jobs && /^  [A-Za-z0-9_-]+:/ { if (id != "") print id; id = $1; sub(/:$/, "", id) }
    in_jobs && /^    name:/ { sub(/^    name:[ ]*/, ""); id = $0 }
    END { if (id != "") print id }'
done | sort)"
listed="$(tr -d '\r' < "$root/.github/expected-checks.txt" 2>/dev/null | grep -vE '^[[:space:]]*(#|$)' | sort)"
if [ -n "$listed" ] && [ "$jobs" = "$listed" ]; then
  echo "ok    .github/expected-checks.txt matches the pull_request jobs"
else
  echo "FAIL  .github/expected-checks.txt differs from the pull_request jobs (< jobs, > list):"
  diff <(echo "$jobs") <(echo "$listed") | sed 's/^/        /'
  fail=1
fi

exit $fail
