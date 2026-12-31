#!/usr/bin/env bash
# ==============================================================================
# tools/merge_when_green.sh -- squash-merge a pull request only when every
# check on its reviewed head commit has passed.
#
# GitHub cannot enforce "checks must pass" on this private repository on the
# current plan, so this script is the guard. Agents merge with it, never with
# a bare `gh pr merge` (see CLAUDE.md, "Merging pull requests").
#
# Usage:
#   tools/merge_when_green.sh <pr-number> <reviewed-head-sha> [--timeout-min N] [--dry-run]
#
# It refuses (non-zero exit, nothing merged) when:
#   - the PR is not open, or its head is not the reviewed commit (full SHA);
#   - the list of expected checks cannot be read, or names none;
#   - an expected check is still not listed when the timeout ends;
#   - the PR has no checks at all;
#   - any check failed or was cancelled;
#   - checks are still running when the timeout (default 60 minutes) ends;
#   - the head moved while it was waiting.
# Otherwise it runs `gh pr merge --squash --match-head-commit <sha>`.
# --dry-run does every check and prints the merge command instead of running it.
#
# Expected checks (NBA_analytics#660): a job that waits on another (`needs:`)
# has no check until that one ends, so "nothing listed is pending" does not mean
# every check ran. .github/expected-checks.txt, in the repository gh is pointed
# at, names them one per line. It is read from the PR's base branch, or from the
# reviewed commit when the PR itself changes it. A skipped job is still listed.
#
# Exit codes: 0 merged (or would merge, with --dry-run), 1 refused, 2 bad usage.
# Needs: gh (signed in), and a checkout of the repository as the working
# directory so gh can find the repo.
# ==============================================================================
set -euo pipefail

usage() {
  echo "usage: tools/merge_when_green.sh <pr-number> <reviewed-head-sha> [--timeout-min N] [--dry-run]" >&2
  exit 2
}

[ $# -ge 2 ] || usage
PR="$1"; SHA="$2"; shift 2
TIMEOUT_MIN=60
DRY_RUN=0
POLL_SEC="${MERGE_WHEN_GREEN_POLL_SEC:-30}"
while [ $# -gt 0 ]; do
  case "$1" in
    --timeout-min) [ $# -ge 2 ] || usage; TIMEOUT_MIN="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    *) usage ;;
  esac
done
[[ "$PR" =~ ^[0-9]+$ ]] || { echo "refused: PR number must be numeric, got '$PR'" >&2; exit 2; }
[[ "$SHA" =~ ^[0-9a-f]{40}$ ]] || { echo "refused: give the full 40-character head SHA you reviewed, got '$SHA'" >&2; exit 2; }
[[ "$TIMEOUT_MIN" =~ ^[0-9]+$ ]] || usage

refuse() { echo "refused: $*" >&2; exit 1; }

head_and_state() {
  gh pr view "$PR" --json state,headRefOid --jq '.state + " " + .headRefOid'
}

read -r STATE HEAD <<< "$(head_and_state)"
[ "$STATE" = "OPEN" ] || refuse "PR #$PR is $STATE, not OPEN"
[ "$HEAD" = "$SHA" ] || refuse "PR #$PR head is $HEAD, not the reviewed commit $SHA"

LIST=".github/expected-checks.txt"
base="$(gh pr view "$PR" --json baseRefName --jq '.baseRefName')" && [ -n "$base" ] ||
  refuse "cannot read the base branch of PR #$PR, so which $LIST applies is unknown"
changed="$(gh api --paginate "repos/{owner}/{repo}/pulls/$PR/files" --jq '.[].filename')" ||
  refuse "cannot list the files PR #$PR changes, so which $LIST applies is unknown"
ref="$base"
if grep -Fxq -- "$LIST" <<< "$changed"; then ref="$SHA"; fi
list="$(gh api -X GET "repos/{owner}/{repo}/contents/$LIST" -f ref="$ref" -H "Accept: application/vnd.github.raw+json")" ||
  refuse "cannot read $LIST at $ref, so the expected checks are unknown (if the branch has none yet, add it)"
expected="$(printf '%s\n' "$list" | tr -d '\r' | awk '!/^[[:space:]]*(#|$)/')"
[ -n "$expected" ] || refuse "$LIST at $ref names no checks"

deadline=$(( $(date +%s) + TIMEOUT_MIN * 60 ))
while :; do
  # `gh pr checks` exits non-zero while checks are pending or failing, so its
  # exit code is ignored and the JSON is read instead.
  checks="$(gh pr checks "$PR" --json name,bucket --jq '.[] | .bucket + "\t" + .name' 2>/dev/null || true)"
  if [ -z "$checks" ]; then
    total=0
  else
    total=$(printf '%s\n' "$checks" | wc -l | tr -d ' ')
  fi
  failed=$(printf '%s\n' "$checks" | awk -F'\t' '$1=="fail" || $1=="cancel" {print $2}')
  pending=$(printf '%s\n' "$checks" | awk -F'\t' '$1=="pending" {print $2}')

  # Expected names that are not listed at all.
  missing="$(awk -F'\t' 'NR==FNR { seen[$2]=1; next } !($0 in seen)' <(printf '%s\n' "$checks") <(printf '%s\n' "$expected"))"

  if [ -n "$failed" ]; then
    echo "Checks on PR #$PR:" >&2
    printf '%s\n' "$checks" | sed 's/^/  /' >&2
    refuse "failed or cancelled check(s): $(printf '%s' "$failed" | paste -sd, -)"
  fi
  if [ "$total" -gt 0 ] && [ -z "$pending" ] && [ -z "$missing" ]; then
    break
  fi
  if [ "$(date +%s)" -ge "$deadline" ]; then
    if [ "$total" -eq 0 ]; then
      refuse "PR #$PR has no checks after ${TIMEOUT_MIN} min; CI did not run"
    fi
    if [ -n "$missing" ]; then
      refuse "expected check(s) never reported after ${TIMEOUT_MIN} min: $(printf '%s' "$missing" | paste -sd, -)"
    fi
    refuse "checks still running after ${TIMEOUT_MIN} min: $(printf '%s' "$pending" | paste -sd, -)"
  fi
  if [ "$total" -eq 0 ]; then
    echo "waiting: no checks reported yet on PR #$PR"
  elif [ -z "$pending" ]; then
    echo "waiting: expected check(s) not listed yet: $(printf '%s' "$missing" | paste -sd, -)"
  else
    echo "waiting: $(printf '%s\n' "$pending" | grep -c .) of $total check(s) still running"
  fi
  sleep "$POLL_SEC"
done

read -r STATE HEAD <<< "$(head_and_state)"
[ "$STATE" = "OPEN" ] || refuse "PR #$PR became $STATE while waiting"
[ "$HEAD" = "$SHA" ] || refuse "PR #$PR head moved to $HEAD while waiting; review it again"

echo "All $total check(s) passed on $SHA:"
printf '%s\n' "$checks" | sed 's/^/  /'
if [ "$DRY_RUN" -eq 1 ]; then
  echo "dry run: would run: gh pr merge $PR --squash --match-head-commit $SHA"
  exit 0
fi
gh pr merge "$PR" --squash --match-head-commit "$SHA"
echo "merged PR #$PR at $SHA"
