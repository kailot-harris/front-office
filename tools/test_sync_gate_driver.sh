# shellcheck shell=bash
# Driver for tools/test_sync_gate.sh: the sync step's loop around
# sync_gate_sport, run as `bash -euo pipefail` like the workflow step.
# Env: W (scratch world), SPORTS, NAV_FAIL, CHECKS_ARGS_<sport>, GH_FAIL,
# FAIL_RESET. Args: "sport:relpath:content" per pulled file.
cd "$W/repo"
export PATH="$W/bin:$PATH" GH_LOG="$W/gh.log"
SYNC_REF_NAME=main SYNC_RUN_URL=https://example.invalid/run
before="$(git rev-parse HEAD)"
synced=''; held=''; hold_errors=0; crashed=''; unrun=''
nav_checks() { if [ -n "${NAV_FAIL:-}" ] && [ -f "$NAV_FAIL/.nav-break" ]; then echo "nav broken by $NAV_FAIL"; return 1; fi; echo nav ok; }
drift_checks() { echo drift ok; }
# shellcheck source=/dev/null
. tools/sync_gate.sh
nav_baseline="$(nav_checks 2>&1 || true)"; drift_baseline="$(drift_checks 2>&1 || true)"
checks_baseline="$W/checks_baseline.txt"
node tools/sync_sport_checks.mjs --record-baseline "$checks_baseline" --root . >/dev/null
for sport in $SPORTS; do
  sport_before="$(git rev-parse HEAD)"
  changed=0
  for spec in "$@"; do
    s="${spec%%:*}"; rest="${spec#*:}"; rel="${rest%%:*}"; content="${rest#*:}"
    [ "$s" = "$sport" ] || continue
    mkdir -p "$(dirname "$sport/$rel")"; printf '%b' "$content" > "$sport/$rel"; changed=1
  done
  [ "$changed" = 1 ] || continue
  git add -A && git -c user.name=t -c user.email=t@t commit -qm "pull $sport"
  SYNC_CHECKS_ARGS="$(eval "echo \${CHECKS_ARGS_$sport:-}")"
  sync_gate_sport > "$W/log.$sport" 2>&1
  echo "$sport=$gate_result" >> "$W/results"
done
printf 'synced=%s\nheld=%s\ncrashed=%s\nunrun=%s\nhold_errors=%s\n' "$synced" "$held" "$crashed" "$unrun" "$hold_errors" > "$W/outputs"
if [ "$(git rev-parse HEAD)" != "$before" ]; then git push -q origin HEAD:main; fi
