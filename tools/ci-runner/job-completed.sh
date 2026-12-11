#!/usr/bin/env bash
# job-completed.sh - GitHub Actions runner job-completed hook.
#
# Releases the host-wide CI lock slot taken by job-started.sh, but only the
# slot this job owns. Wire it up with
#   ACTIONS_RUNNER_HOOK_JOB_COMPLETED=/opt/actions-runner/hooks/job-completed.sh
# in each runner's .env file. See README.md in this directory.
#
# Uses the same FRONT_OFFICE_CI_LOCK_DIR override as job-started.sh. It looks
# at slot 1 (the lock directory) and every "<lock>.slotN" directory, so it
# does not need FRONT_OFFICE_CI_LOCK_MAX_SLOTS.
#
# Exit status: always 0. A missing lock or a lock owned by another job is
# logged and left alone; a hook failure here would only fail a finished job.

set -u

LOCK_DIR="${FRONT_OFFICE_CI_LOCK_DIR:-/var/lock/front-office-ci.lock}"

RUNNER="${RUNNER_NAME:-unknown-runner}"
RUN_ID="${GITHUB_RUN_ID:-no-run-id}"
RUN_ATTEMPT="${GITHUB_RUN_ATTEMPT:-1}"
JOB="${GITHUB_JOB:-unknown-job}"
REPO="${GITHUB_REPOSITORY:-unknown-repo}"
OWNER_ID="${RUNNER}|${REPO}|${RUN_ID}|${RUN_ATTEMPT}|${JOB}"

log() { printf '[ci-lock] %s\n' "$*"; }

owner_of() { sed -n 's/^owner=//p' "$1/owner" 2>/dev/null | head -n 1; }

# Light jobs (front-office#441): job-started.sh skipped the lock and left a
# marker. Such a job holds no slot, so release nothing: remove only its own
# marker and stop before looking at any slot.
LIGHT_DIR="${FRONT_OFFICE_CI_LOCK_LIGHT_DIR:-${LOCK_DIR}.light}"
LIGHT_MARKER="$LIGHT_DIR/$(printf '%s' "$OWNER_ID" | tr -c 'A-Za-z0-9._-' '_').light"
if [ -f "$LIGHT_MARKER" ] \
  && [ "$(sed -n 's/^owner=//p' "$LIGHT_MARKER" 2>/dev/null | head -n 1)" = "$OWNER_ID" ]; then
  rm -f "$LIGHT_MARKER" 2>/dev/null || true
  log "Light job ($OWNER_ID) took no host CI lock slot; nothing to release."
  exit 0
fi

# Slot directories that exist: the lock dir itself, then <lock>.slotN.
slots=""
[ -d "$LOCK_DIR" ] && slots="$LOCK_DIR"
for d in "$LOCK_DIR".slot*; do
  [ -d "$d" ] || continue
  case "${d#"$LOCK_DIR".slot}" in
    ''|*[!0-9]*) continue ;;  # skip e.g. <lock>.slot2.stale.* graves
  esac
  slots="${slots}${slots:+
}$d"
done

if [ -z "$slots" ]; then
  log "No host CI lock at '$LOCK_DIR'; nothing to release."
  exit 0
fi

mine=""
others=""
while IFS= read -r d; do
  [ -n "$d" ] || continue
  h="$(owner_of "$d")"
  if [ "$h" = "$OWNER_ID" ]; then
    mine="$d"
    break
  fi
  others="${others}${others:+, }${h:-unknown}"
done <<EOT
$slots
EOT

if [ -z "$mine" ]; then
  log "Host CI lock is held by '${others:-unknown}', not this job ($OWNER_ID); leaving it in place."
  exit 0
fi

started="$(sed -n 's/^started_epoch=//p' "$mine/owner" 2>/dev/null | head -n 1)"
label="host CI lock"
[ "$mine" != "$LOCK_DIR" ] && label="host CI lock slot ${mine##*.slot}"
if rm -rf "$mine" 2>/dev/null && [ ! -d "$mine" ]; then
  case "$started" in
    ''|*[!0-9]*) log "Released $label." ;;
    *) log "Released $label after holding it for $(( $(date -u +%s) - started ))s." ;;
  esac
else
  log "WARNING: could not remove '$mine'; it will be taken over once stale."
fi
exit 0
