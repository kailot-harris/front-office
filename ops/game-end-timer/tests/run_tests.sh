#!/usr/bin/env bash
# Plain-bash tests for the Game-end watch timer tick (front-office#349).
# Run with:  bash ops/game-end-timer/tests/run_tests.sh
# Stubs gh and curl on PATH; never calls GitHub or Discord.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/../heartbeat.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/fo-timer-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/bin" "$WORK/state"
printf 'GH_TOKEN=test-token\nDISCORD_WEBHOOK_URL=https://discord.invalid/hook\n' > "$WORK/env"

# gh stub: behaviour comes from files the tests write.
#   $WORK/dispatch_err   if present, `gh workflow run` prints it and fails
#   $WORK/last_success   output for `gh run list` ("<iso> <url>"), may be empty
#   $WORK/list_err       if present, `gh run list` prints it and fails
cat > "$WORK/bin/gh" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$WORK/gh_calls"
case "\$1 \$2" in
  "workflow run")
    if [ -f "$WORK/dispatch_err" ]; then cat "$WORK/dispatch_err" >&2; exit 1; fi
    exit 0 ;;
  "run list")
    if [ -f "$WORK/list_err" ]; then cat "$WORK/list_err" >&2; exit 1; fi
    cat "$WORK/last_success" 2>/dev/null; exit 0 ;;
esac
exit 3
EOF
# curl stub: records each message; fails if $WORK/curl_fail exists.
cat > "$WORK/bin/curl" <<EOF
#!/usr/bin/env bash
[ -f "$WORK/curl_fail" ] && exit 22
while [ \$# -gt 0 ]; do
  if [ "\$1" = "-d" ]; then printf '%s\n' "\$2" >> "$WORK/posts"; fi
  shift
done
exit 0
EOF
chmod +x "$WORK/bin/gh" "$WORK/bin/curl"

export PATH="$WORK/bin:$PATH"
export FO_TIMER_ENV_FILE="$WORK/env" FO_TIMER_STATE_DIR="$WORK/state" FO_TIMER_ALLOW_ANY_MODE=1

PASS=0
FAIL=0
check() { # check "description" command...
  local desc="$1"; shift
  if "$@"; then PASS=$((PASS + 1)); printf 'ok   - %s\n' "$desc"
  else FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$desc"; fi
}
reset() { rm -rf "$WORK/state"/* "$WORK/posts" "$WORK/gh_calls" "$WORK/dispatch_err" "$WORK/list_err" "$WORK/curl_fail"; }
posts() { [ -f "$WORK/posts" ] && wc -l < "$WORK/posts" | tr -d ' ' || echo 0; }
iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
tick() { FO_TIMER_NOW="$1" bash "$SCRIPT" > "$WORK/out" 2>&1; echo $? > "$WORK/rc"; }
rc() { cat "$WORK/rc"; }

# 2026-12-09 20:00 UTC, inside the window.
T=$(date -u -d '2026-12-09 20:00:00' +%s)
fresh() { printf '%s https://github.com/run/1\n' "$(iso $((T - 600)))" > "$WORK/last_success"; }

# --- window ---
reset; fresh
tick "$(date -u -d '2026-12-09 14:00:00' +%s)"
check "outside the window: exit 0, no gh call, no post" \
  test "$(rc)" = 0 -a ! -f "$WORK/gh_calls" -a "$(posts)" = 0
reset; fresh
tick "$(date -u -d '2026-12-09 11:59:00' +%s)"
check "11:59 UTC is inside the window" grep -q "workflow run" "$WORK/gh_calls"
reset; fresh
tick "$(date -u -d '2026-12-09 12:00:00' +%s)"
check "12:00 UTC is outside the window" test ! -f "$WORK/gh_calls"
reset; fresh
tick "$(date -u -d '2026-12-09 17:00:00' +%s)"
check "17:00 UTC is inside the window" grep -q "workflow run" "$WORK/gh_calls"

# --- clean tick ---
reset; fresh; tick "$T"
check "clean tick: dispatches game-end-watch.yml on front-office" \
  grep -q "workflow run game-end-watch.yml -R kailot-harris/front-office" "$WORK/gh_calls"
check "clean tick: exit 0, no post" test "$(rc)" = 0 -a "$(posts)" = 0

# --- dispatch failures, de-duplication, recovery ---
reset; fresh
echo "HTTP 401: Bad credentials (https://api.github.com/...)" > "$WORK/dispatch_err"
tick "$T"
check "401 -> one dispatch-auth alert, exit 1" \
  test "$(rc)" = 1 -a "$(posts)" = 1
check "alert names the kind and links the workflow" \
  grep -q 'dispatch-auth. https://github.com/kailot-harris/front-office/actions/workflows/game-end-watch.yml' "$WORK/posts"
check "alert never contains the token or gh's error text" \
  bash -c "! grep -qE 'test-token|Bad credentials' '$WORK/posts'"
tick $((T + 900)); tick $((T + 1800))
check "same failure 15 and 30 minutes later: no repeat" test "$(posts)" = 1
tick $((T + 7200))
check "same failure 2 hours later: alerts again" test "$(posts)" = 2
rm -f "$WORK/dispatch_err"
printf '%s https://github.com/run/2\n' "$(iso $((T + 7800)))" > "$WORK/last_success"
tick $((T + 8100))
check "next clean tick: one recovered message" \
  test "$(posts)" = 3 -a "$(tail -n 1 "$WORK/posts" | grep -c 'recovered from dispatch-auth')" = 1
tick $((T + 9000))
check "after recovery: nothing more" test "$(posts)" = 3

reset; fresh
echo "could not create workflow dispatch event: HTTP 403: Workflow is disabled" > "$WORK/dispatch_err"
tick "$T"
check "disabled workflow -> dispatch-workflow-disabled" grep -q 'dispatch-workflow-disabled' "$WORK/posts"
reset; fresh
echo 'error connecting to api.github.com: dial tcp: lookup api.github.com: no such host' > "$WORK/dispatch_err"
tick "$T"
check "network failure -> dispatch-network" grep -q 'dispatch-network' "$WORK/posts"
reset; fresh
echo 'To get started with GitHub CLI, please run:  gh auth login' > "$WORK/dispatch_err"
tick "$T"
check "gh logged out -> gh-logged-out" grep -q 'gh-logged-out' "$WORK/posts"

# --- stale successes ---
reset
printf '%s https://github.com/run/9\n' "$(iso $((T - 7300)))" > "$WORK/last_success"
tick "$T"
check "last success over 2 hours ago -> no-successful-run-2h with the run link" \
  grep -q 'no-successful-run-2h. https://github.com/run/9' "$WORK/posts"
check "a stale heartbeat alone exits 0 (the dispatch worked)" test "$(rc)" = 0
reset; : > "$WORK/last_success"
tick "$T"
check "no successful run at all -> no-successful-run-2h" grep -q 'no-successful-run-2h' "$WORK/posts"
reset; fresh
echo 'HTTP 401: Bad credentials' > "$WORK/list_err"
tick "$T"
check "run list failing -> run-list-auth alert" grep -q 'run-list-auth' "$WORK/posts"

# --- two kinds at once, recovery lists both ---
reset; fresh
echo 'HTTP 401: Bad credentials' > "$WORK/dispatch_err"; tick "$T"
rm -f "$WORK/dispatch_err"
printf '%s https://github.com/run/9\n' "$(iso $((T - 9000)))" > "$WORK/last_success"
tick $((T + 900))
fresh; tick $((T + 1800))
check "recovery after two kinds names both" \
  bash -c "tail -n 1 '$WORK/posts' | grep -q 'dispatch-auth' && tail -n 1 '$WORK/posts' | grep -q 'no-successful-run-2h'"

# --- Discord down ---
reset; fresh
echo 'HTTP 401: Bad credentials' > "$WORK/dispatch_err"
touch "$WORK/curl_fail"; tick "$T"
check "Discord down: kind stays active" test -f "$WORK/state/active-dispatch-auth"
rm -f "$WORK/curl_fail"; tick $((T + 900))
check "Discord back: the alert is sent on the next tick" test "$(posts)" = 1

# --- config ---
reset; fresh
FO_TIMER_ENV_FILE="$WORK/missing" FO_TIMER_NOW="$T" bash "$SCRIPT" > /dev/null 2>&1
check "missing env file: exit 2, nothing dispatched" test $? = 2 -a ! -f "$WORK/gh_calls"
if [ "$(uname -s)" = Linux ]; then
  chmod 644 "$WORK/env"
  FO_TIMER_ALLOW_ANY_MODE=0 FO_TIMER_NOW="$T" bash "$SCRIPT" > /dev/null 2>&1
  check "env file readable by others: refused" test $? = 2 -a ! -f "$WORK/gh_calls"
  chmod 600 "$WORK/env"
fi
reset
FO_TIMER_NOW="$T" bash "$SCRIPT" --test-alert > /dev/null 2>&1
check "--test-alert posts one message and calls no gh" \
  test "$(posts)" = 1 -a ! -f "$WORK/gh_calls"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
