#!/usr/bin/env bash
# Runs tools/sync_gate.sh (the per-sport gate of sync-sports.yml) against a
# scratch git repo with a local bare "origin" and a stub `gh`, replaying the
# workflow's loop: record baselines, "pull" each sport (commit its files),
# call sync_gate_sport. Checks what was kept on HEAD, what was reset, which
# hold branches were pushed and which pull requests were asked for
# (front-office#498). Nothing outside a temp folder is touched.
#
# Usage: bash tools/test_sync_gate.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
SPORTS="mlb nba nfl wnba"
pass=0; fail=0

new_world() {
  W="$(mktemp -d)"
  git init -q --bare "$W/origin.git"
  git init -q -b main "$W/repo" && git -C "$W/repo" config core.autocrlf false
  mkdir -p "$W/bin" "$W/repo/tools" "$W/repo/assets"
  cat > "$W/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GH_LOG"
[ "${GH_FAIL:-0}" = 1 ] && exit 1
exit 0
EOF
  chmod +x "$W/bin/gh"
  # A git that can be told to fail `reset --hard` (FAIL_RESET=1).
  printf '#!/usr/bin/env bash\nif [ "${FAIL_RESET:-0}" = 1 ] && [ "$1" = reset ]; then echo "reset refused (test)" >&2; exit 1; fi\nexec "%s" "$@"\n' "$(command -v git)" > "$W/bin/git"
  chmod +x "$W/bin/git"
  cp "$REPO/tools/sync_gate.sh" "$REPO/tools/sync_sport_checks.mjs" "$REPO/tools/check_r_offline_imports.mjs" \
     "$REPO/tools/check_design_tokens.mjs" "$W/repo/tools/"
  printf '{"entries": []}\n' > "$W/repo/tools/r_offline_imports_allowlist.json"
  cp "$REPO/assets/design-tokens.css" "$REPO/assets/design-tokens.sha256" "$W/repo/assets/"
  for s in $SPORTS; do
    mkdir -p "$W/repo/$s/R" "$W/repo/$s/web/app"
    printf 'x <- 1\n' > "$W/repo/$s/R/ok.R"
    cp "$REPO/assets/design-tokens.css" "$W/repo/$s/web/app/design-tokens.css"
  done
  (cd "$W/repo" && git add -A && git -c user.name=t -c user.email=t@t commit -qm base \
     && git remote add origin "$W/origin.git" && git push -q origin main)
  : > "$W/gh.log"
  NAV_FAIL=''   # sport whose pull makes the nav stub fail
}

# Replays the workflow loop in its own `bash -euo pipefail` process, the shell
# options of the sync step, so `set -e` holds inside sync_gate_sport whatever
# context the test calls this from (an `if` turns it off in the caller).
# Args: one "sport:relpath:content" per pulled file. Writes $W/outputs and the
# driver's exit code to $W/rc; like the workflow it pushes HEAD to origin main
# after the loop only when HEAD moved.
run_sync() {
  local rc=0
  W="$W" SPORTS="$SPORTS" NAV_FAIL="${NAV_FAIL:-}" bash -euo pipefail "$HERE/test_sync_gate_driver.sh" "$@" || rc=$?
  echo "$rc" > "$W/rc"
}

out() { grep "^$1=" "$W/outputs" | cut -d= -f2-; }
rc() { cat "$W/rc"; }
origin_main() { git --git-dir="$W/origin.git" log --format=%s -1 refs/heads/main; }
on_head() { (cd "$W/repo" && git log --format=%s | grep -qx "pull $1"); }
branch_has() { git --git-dir="$W/origin.git" log --format=%s "refs/heads/$1" 2>/dev/null | grep -qx "pull $2"; }
check() { local name="$1"; shift; if "$@"; then pass=$((pass+1)); echo "ok - $name"; else fail=$((fail+1)); echo "not ok - $name"; fi; }
cleanup() { rm -rf "$W"; }

CLEAN='if (!requireNamespace("hoopR", quietly = TRUE)) stop("x")\n'

t_all_clean() {
  new_world; run_sync "mlb:R/n.R:$CLEAN" "nba:R/n.R:$CLEAN" "nfl:R/n.R:$CLEAN" "wnba:R/n.R:$CLEAN"
  [ "$(out synced)" = "mlb, nba, nfl, wnba" ] && [ -z "$(out held)" ] && on_head mlb && on_head wnba && [ ! -s "$W/gh.log" ]
  local r=$?; cleanup; return $r
}
t_one_fails() {
  new_world; run_sync "mlb:R/n.R:$CLEAN" "nba:R/n.R:$CLEAN" "nfl:tools/s.R:library(nflreadr)\n" "wnba:R/n.R:$CLEAN"
  [ "$(out synced)" = "mlb, nba, wnba" ] && [ "$(out held)" = "nfl (checks)" ] && ! on_head nfl && on_head wnba \
    && branch_has sync/checks-hold-nfl nfl && grep -q -- '--head sync/checks-hold-nfl' "$W/gh.log" \
    && grep -q 'nfl/tools/s.R:1 library(nflreadr)' "$W/log.nfl" && [ -z "$(out crashed)" ]
  local r=$?; cleanup; return $r
}
t_two_fail() {
  new_world; run_sync "mlb:R/n.R:$CLEAN" "nba:x.R:library(hoopR)\n" "nfl:R/n.R:$CLEAN" "wnba:web/app/design-tokens.css:/* drift */\n"
  [ "$(out synced)" = "mlb, nfl" ] && [ "$(out held)" = "nba (checks), wnba (checks)" ] && ! on_head nba && ! on_head wnba \
    && branch_has sync/checks-hold-nba nba && branch_has sync/checks-hold-wnba wnba
  local r=$?; cleanup; return $r
}
t_all_fail() {
  new_world; run_sync "mlb:x.R:library(baseballr)\n" "nba:x.R:library(hoopR)\n" "nfl:x.R:library(nflreadr)\n" "wnba:x.R:library(wehoop)\n"
  [ -z "$(out synced)" ] && [ "$(out held)" = "mlb (checks), nba (checks), nfl (checks), wnba (checks)" ] \
    && [ "$(cd "$W/repo" && git log --format=%s -1)" = base ] && [ "$(grep -c -- "^pr create" "$W/gh.log")" -eq 4 ]
  local r=$?; cleanup; return $r
}
t_gate_crash() {
  new_world; export CHECKS_ARGS_nba='--no-such-flag x'
  run_sync "mlb:R/n.R:$CLEAN" "nba:R/n.R:$CLEAN" "nfl:R/n.R:$CLEAN" "wnba:R/n.R:$CLEAN"
  unset CHECKS_ARGS_nba
  [ "$(out synced)" = "mlb, nfl, wnba" ] && [ "$(out held)" = "nba (checks)" ] && [ "$(out crashed)" = nba ] \
    && ! on_head nba && grep -q 'GATE CRASHED' "$W/log.nba" && grep -q 'Gate crashed' "$W/gh.log" && grep -q '(crashed)' "$W/gh.log"
  local r=$?; cleanup; return $r
}
t_data_only_skips() {
  new_world; export CHECKS_ARGS_nba='--no-such-flag x'   # would crash if the gate ran
  run_sync "nba:web/public/data/x.json:{}\n"
  unset CHECKS_ARGS_nba
  [ "$(out synced)" = nba ] && [ -z "$(out held)" ] && on_head nba && grep -q 'data-only pull' "$W/log.nba"
  local r=$?; cleanup; return $r
}
t_r_in_data_dir_is_gated() {
  new_world; run_sync "nba:data/x.R:library(hoopR)\n"
  [ "$(out held)" = "nba (checks)" ] && ! on_head nba
  local r=$?; cleanup; return $r
}
t_nav_hold_unchanged() {
  new_world; NAV_FAIL=nfl; export NAV_FAIL
  run_sync "nfl:.nav-break:x\n" "mlb:R/n.R:$CLEAN"
  [ "$(out held)" = "nfl (nav)" ] && [ "$(out synced)" = mlb ] && branch_has sync/nav-hold-nfl nfl
  local r=$?; unset NAV_FAIL; cleanup; return $r
}
t_existing_branch() {
  new_world
  (cd "$W/repo" && git push -q origin main:refs/heads/sync/checks-hold-nfl)
  run_sync "nfl:x.R:library(nflreadr)\n"
  [ "$(out held)" = "nfl (checks)" ] && ! on_head nfl && [ ! -s "$W/gh.log" ] && ! branch_has sync/checks-hold-nfl nfl \
    && grep -q 'already exists; left as it is' "$W/log.nfl"
  local r=$?; cleanup; return $r
}
t_gh_fails() {
  new_world; export GH_FAIL=1
  run_sync "nfl:x.R:library(nflreadr)\n"
  unset GH_FAIL
  [ "$(out hold_errors)" = 1 ] && [ "$(out held)" = "nfl (checks)" ] && ! on_head nfl
  local r=$?; cleanup; return $r
}

t_check_could_not_run() {
  new_world; printf 'not json' > "$W/repo/tools/r_offline_imports_allowlist.json"
  (cd "$W/repo" && git -c user.name=t -c user.email=t@t commit -qam 'broken central list')
  run_sync "mlb:R/n.R:$CLEAN" "nba:R/n.R:$CLEAN"
  [ "$(rc)" = 0 ] && [ "$(out held)" = "mlb (checks), nba (checks)" ] && [ "$(out unrun)" = "mlb, nba" ] && [ -z "$(out crashed)" ] \
    && ! on_head mlb && grep -q 'CHECK COULD NOT RUN' "$W/log.mlb" && grep -q 'Check could not run' "$W/gh.log"
  local r=$?; cleanup; return $r
}
t_reset_fails_stops_before_push() {
  new_world; export FAIL_RESET=1
  run_sync "mlb:R/n.R:$CLEAN" "nfl:x.R:library(nflreadr)\n" "wnba:R/n.R:$CLEAN"
  unset FAIL_RESET
  [ "$(rc)" != 0 ] && [ "$(origin_main)" = base ] && [ ! -e "$W/outputs" ] && ! grep -q '^wnba=' "$W/results" 2>/dev/null
  local r=$?; cleanup; return $r
}
t_kept_pull_pushed() {
  new_world; run_sync "mlb:R/n.R:$CLEAN" "nfl:x.R:library(nflreadr)\n"
  [ "$(rc)" = 0 ] && [ "$(origin_main)" = "pull mlb" ]
  local r=$?; cleanup; return $r
}

check 'all clean: every sport kept, no hold branch, no PR' t_all_clean
check 'one fails: only nfl held, reset off HEAD, hold branch pushed, PR asked for, reason logged' t_one_fails
check 'two fail (import, token drift): nba and wnba held, mlb and nfl kept' t_two_fail
check 'all four fail: all held, HEAD back at base, four PRs' t_all_fail
check 'gate crashes for nba only: nba held and listed as crashed, PR says so, others kept' t_gate_crash
check 'data-only pull skips the gates' t_data_only_skips
check 'an .R file under data/ is not data-only: gated and held' t_r_in_data_dir_is_gated
check 'nav hold unchanged: nfl on sync/nav-hold-nfl, mlb kept' t_nav_hold_unchanged
check 'existing hold branch: not pushed again, no new PR, still reset and held' t_existing_branch
check 'a check inside the gate could not run (broken central allow-list): held, listed as unrun, not as crashed' t_check_could_not_run
check 'a failed reset stops the run before anything is pushed to main' t_reset_fails_stops_before_push
check 'kept pulls are pushed to main after the loop, held ones are not' t_kept_pull_pushed
check 'PR cannot be opened: hold_errors=1, still held and reset' t_gh_fails

echo "$pass/$((pass+fail)) tests passed"
[ "$fail" = 0 ]
