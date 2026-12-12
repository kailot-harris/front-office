#!/usr/bin/env bash
# job-started.sh - GitHub Actions runner job-started hook.
#
# Acquires a host-wide FIFO lock so only one CI job runs at a time across every
# runner service on this host. Wire it up with
#   ACTIONS_RUNNER_HOOK_JOB_STARTED=/opt/actions-runner/hooks/job-started.sh
# in each runner's .env file. See README.md in this directory.
#
# Environment overrides:
#   FRONT_OFFICE_CI_LOCK_DIR                      lock directory (default /var/lock/front-office-ci.lock)
#   FRONT_OFFICE_CI_LOCK_QUEUE_DIR                FIFO ticket queue dir (default ${LOCK_DIR}.queue)
#   FRONT_OFFICE_CI_LOCK_POLL_SECONDS             seconds between attempts (default 10)
#   FRONT_OFFICE_CI_LOCK_STALE_SECONDS            labelled lock age treated as stale (default 3600)
#   FRONT_OFFICE_CI_LOCK_UNLABELLED_GRACE_SECONDS unlabelled lock age treated as stale (default 60)
#   FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS     queue ticket heartbeat age treated as stale
#                                                 (default max(60, POLL_SECONDS*6), clamped <= STALE_SECONDS)
#
# Multi-slot admission (all optional; the defaults keep one job at a time):
#   FRONT_OFFICE_CI_LOCK_MAX_SLOTS                most jobs at once (default 1)
#   FRONT_OFFICE_CI_LOCK_JOB_PEAK_MB              memory one job may grow to (default 4096)
#   FRONT_OFFICE_CI_LOCK_RESERVE_MB               memory always left free (default 1024)
#   FRONT_OFFICE_CI_LOCK_RAMP_SECONDS             a job younger than this is counted at
#                                                 its full peak, since it has not grown yet (default 600)
#   FRONT_OFFICE_CI_LOCK_MAX_LOAD_PCT             1-minute load average as % of CPUs above
#                                                 which no extra job starts; 0 = no CPU check (default 85)
#   FRONT_OFFICE_CI_LOCK_MEMINFO_FILE             default /proc/meminfo (tests override it)
#   FRONT_OFFICE_CI_LOCK_LOADAVG_FILE             default /proc/loadavg (tests override it)
#   FRONT_OFFICE_CI_LOCK_CPUS                     CPU count (default: nproc)
# Slot 1 is the lock directory itself; slot N >= 2 is "<lock>.slotN". The
# first job always starts when slot 1 is free; each further job starts only
# when a slot is free and the memory and CPU checks pass.
#
# Light jobs (front-office#441):
#   FRONT_OFFICE_CI_LIGHT_JOBS                    space-separated "owner/repo:job_id" entries
#                                                 that skip the lock (default: LIGHT_JOBS_DEFAULT
#                                                 below; set it empty to turn the bypass off)
#   FRONT_OFFICE_CI_LOCK_LIGHT_DIR                where light jobs leave a marker for
#                                                 job-completed.sh (default ${LOCK_DIR}.light)
# A light job takes no slot and no queue ticket. The list lives here, not in a
# workflow `env:`, because the runner starts this hook with only its own
# environment plus the GITHUB_*/RUNNER_* variables; a job-level `env:` is not
# passed to it (actions/runner src/Runner.Worker/JobHookProvider.cs).
#
# Exit status: 0 once the lock is held. A non-zero exit fails the job, so it is
# used only when the lock can never be taken (e.g. the parent or queue
# directory is missing or not writable), never for an ordinary wait.

set -u

LOCK_DIR="${FRONT_OFFICE_CI_LOCK_DIR:-/var/lock/front-office-ci.lock}"
BASE_LOCK_DIR="$LOCK_DIR"
QUEUE_DIR="${FRONT_OFFICE_CI_LOCK_QUEUE_DIR:-${LOCK_DIR}.queue}"
POLL_SECONDS="${FRONT_OFFICE_CI_LOCK_POLL_SECONDS:-10}"
STALE_SECONDS="${FRONT_OFFICE_CI_LOCK_STALE_SECONDS:-3600}"
UNLABELLED_GRACE_SECONDS="${FRONT_OFFICE_CI_LOCK_UNLABELLED_GRACE_SECONDS:-60}"
OWNER_FILE="$LOCK_DIR/owner"
CUR_SLOT=1

MAX_SLOTS="${FRONT_OFFICE_CI_LOCK_MAX_SLOTS:-1}"
JOB_PEAK_MB="${FRONT_OFFICE_CI_LOCK_JOB_PEAK_MB:-4096}"
RESERVE_MB="${FRONT_OFFICE_CI_LOCK_RESERVE_MB:-1024}"
RAMP_SECONDS="${FRONT_OFFICE_CI_LOCK_RAMP_SECONDS:-600}"
MAX_LOAD_PCT="${FRONT_OFFICE_CI_LOCK_MAX_LOAD_PCT:-85}"
MEMINFO_FILE="${FRONT_OFFICE_CI_LOCK_MEMINFO_FILE:-/proc/meminfo}"
LOADAVG_FILE="${FRONT_OFFICE_CI_LOCK_LOADAVG_FILE:-/proc/loadavg}"
ADMIT_REASON=""
ADMIT_MEM=""

RUNNER="${RUNNER_NAME:-unknown-runner}"
RUN_ID="${GITHUB_RUN_ID:-no-run-id}"
RUN_ATTEMPT="${GITHUB_RUN_ATTEMPT:-1}"
JOB="${GITHUB_JOB:-unknown-job}"
REPO="${GITHUB_REPOSITORY:-unknown-repo}"
OWNER_ID="${RUNNER}|${REPO}|${RUN_ID}|${RUN_ATTEMPT}|${JOB}"

# Jobs that need about a minute and run none of Playwright, `next build`, the
# web app's `npm ci` or the R pipeline. Matched on GITHUB_REPOSITORY and
# GITHUB_JOB (the job id, not its display name), case-insensitively. Each
# sport workflow marks the same jobs with `FRONT_OFFICE_CI_LIGHT: "1"`; keep
# the two in step (README.md, "Light jobs").
LIGHT_JOBS_DEFAULT="
kailot-harris/NBA_analytics:changes
kailot-harris/NBA_analytics:test-git-noninteractive
kailot-harris/NFL_analytics:changes
kailot-harris/NFL_analytics:test-git-noninteractive
kailot-harris/WNBA_analytics:changes
kailot-harris/WNBA_analytics:test-git-noninteractive
kailot-harris/MLB-Analytics:changes
kailot-harris/MLB-Analytics:test-git-noninteractive
"
LIGHT_JOBS="${FRONT_OFFICE_CI_LIGHT_JOBS-$LIGHT_JOBS_DEFAULT}"
LIGHT_DIR="${FRONT_OFFICE_CI_LOCK_LIGHT_DIR:-${BASE_LOCK_DIR}.light}"

TICKET_FILE=""
TICKET_CREATED=""
SLEEP_PID=""
QUEUE_HEAD_NAME=""
QUEUE_HEAD_OWNER=""
QUEUE_POS=0
QUEUE_LEN=0

log() { printf '[ci-lock] %s\n' "$*"; }
now() { date -u +%s; }

is_uint() {
  case "${1:-}" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

if ! is_uint "$POLL_SECONDS" || ! is_uint "$STALE_SECONDS" || ! is_uint "$UNLABELLED_GRACE_SECONDS"; then
  log "ERROR: timing overrides must be non-negative integers."
  exit 1
fi

if ! is_uint "$MAX_SLOTS" || [ "$MAX_SLOTS" -lt 1 ] || ! is_uint "$JOB_PEAK_MB" \
  || ! is_uint "$RESERVE_MB" || ! is_uint "$RAMP_SECONDS" || ! is_uint "$MAX_LOAD_PCT"; then
  log "ERROR: slot overrides must be non-negative integers (MAX_SLOTS at least 1)."
  exit 1
fi

if [ -n "${FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS:-}" ]; then
  TICKET_STALE_SECONDS="$FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS"
  if ! is_uint "$TICKET_STALE_SECONDS"; then
    log "ERROR: FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS must be a non-negative integer."
    exit 1
  fi
else
  TICKET_STALE_SECONDS=$(( POLL_SECONDS * 6 ))
  [ "$TICKET_STALE_SECONDS" -lt 60 ] && TICKET_STALE_SECONDS=60
  [ "$TICKET_STALE_SECONDS" -gt "$STALE_SECONDS" ] && TICKET_STALE_SECONDS="$STALE_SECONDS"
fi

# Monotonic-friendly nanosecond epoch for lexicographic FIFO ordering even when
# multiple waiters start inside the same second. Falls back to %s000000000 when
# date +%N is unavailable (e.g. BSD/macOS date).
now_ns() {
  local ts
  ts="$(date -u '+%s%N' 2>/dev/null || true)"
  case "$ts" in
    ''|*[!0-9]*)
      printf '%s000000000\n' "$(now)"
      ;;
    *)
      printf '%s\n' "$ts"
      ;;
  esac
}

# Read KEY=VALUE from a metadata file without spawning external processes.
read_kv_field() {
  local key="$1" file="$2" k="" v=""
  [ -f "$file" ] || return 0
  {
    while IFS='=' read -r k v || [ -n "$k" ]; do
      if [ "$k" = "$key" ]; then
        v="${v%$'\r'}"
        printf '%s\n' "$v"
        return 0
      fi
    done < "$file"
  } 2>/dev/null || true
}

# Print the value of KEY from the lock owner file (empty if missing).
owner_field() {
  read_kv_field "$1" "${2:-$OWNER_FILE}"
}

# Modification time of a path in epoch seconds (GNU or BSD stat).
path_mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || true
}

# Epoch seconds when the current lock was taken (empty if unknown).
lock_started_epoch() {
  local started
  started="$(owner_field started_epoch)"
  case "$started" in
    ''|*[!0-9]*) path_mtime "$LOCK_DIR" ;;
    *) printf '%s\n' "$started" ;;
  esac
}

describe_holder() {
  local holder
  if [ ! -f "$OWNER_FILE" ]; then
    printf '%s' "unknown (owner file not written yet)"
    return 0
  fi
  holder="$(owner_field owner)"
  if [ -n "$holder" ]; then
    printf '%s' "$holder"
  else
    printf '%s' "unknown (empty or invalid owner file)"
  fi
}

# Retry mv -f briefly to tolerate transient sharing locks when another waiter is
# concurrently reading the target file (e.g. on Windows Git Bash / NTFS).
mv_replace() {
  local src="$1" dst="$2" attempt=0
  while [ "$attempt" -lt 5 ]; do
    if mv -f "$src" "$dst" 2>/dev/null; then
      return 0
    fi
    attempt=$(( attempt + 1 ))
    sleep 0.05 2>/dev/null || true
  done
  return 1
}

write_owner() {
  local t tmp
  t="$(now)"
  tmp="$OWNER_FILE.tmp.$$"
  if {
    printf 'owner=%s\n' "$OWNER_ID"
    printf 'runner=%s\n' "$RUNNER"
    printf 'repository=%s\n' "$REPO"
    printf 'run_id=%s\n' "$RUN_ID"
    printf 'run_attempt=%s\n' "$RUN_ATTEMPT"
    printf 'job=%s\n' "$JOB"
    printf 'slot=%s\n' "$CUR_SLOT"
    printf 'started_epoch=%s\n' "$t"
    printf 'started_utc=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  } > "$tmp" 2>/dev/null && mv_replace "$tmp" "$OWNER_FILE"; then
    return 0
  fi
  rm -f "$tmp" 2>/dev/null || true
  return 1
}

write_ticket_atomically() {
  local target="$1" created="$2" hb="$3" tmp
  tmp="$(mktemp "$QUEUE_DIR/.hb.$$.XXXXXX" 2>/dev/null)" || return 1
  if {
    printf 'owner=%s\n' "$OWNER_ID"
    printf 'created_epoch=%s\n' "$created"
    printf 'heartbeat_epoch=%s\n' "$hb"
  } > "$tmp" 2>/dev/null && mv_replace "$tmp" "$target"; then
    return 0
  fi
  rm -f "$tmp" 2>/dev/null || true
  return 1
}

enqueue_ticket() {
  local ts pid_pad tmp suffix t target
  ts="$(now_ns)"
  pid_pad="$(printf '%010d' "$$")"
  t="$(now)"
  tmp="$(mktemp "$QUEUE_DIR/.tmp.${pid_pad}.XXXXXX" 2>/dev/null)" || return 1
  suffix="${tmp##*.}"
  target="$QUEUE_DIR/${ts}-${pid_pad}-${suffix}.ticket"
  if {
    printf 'owner=%s\n' "$OWNER_ID"
    printf 'created_epoch=%s\n' "$t"
    printf 'heartbeat_epoch=%s\n' "$t"
  } > "$tmp" 2>/dev/null && mv_replace "$tmp" "$target"; then
    TICKET_FILE="$target"
    TICKET_CREATED="$t"
    return 0
  fi
  rm -f "$tmp" 2>/dev/null || true
  return 1
}

refresh_ticket() {
  local t
  t="$(now)"
  if [ -z "${TICKET_FILE:-}" ] || [ ! -f "$TICKET_FILE" ]; then
    log "WARNING: queue ticket '${TICKET_FILE:-unset}' missing; re-enqueueing at tail."
    enqueue_ticket
    return $?
  fi
  write_ticket_atomically "$TICKET_FILE" "$TICKET_CREATED" "$t"
}

remove_own_ticket() {
  local pid_pad
  if [ -n "${TICKET_FILE:-}" ]; then
    rm -f "$TICKET_FILE" 2>/dev/null || true
  fi
  if [ -n "${QUEUE_DIR:-}" ] && [ -d "$QUEUE_DIR" ]; then
    pid_pad="$(printf '%010d' "$$")"
    rm -f "$QUEUE_DIR/.hb.$$."* "$QUEUE_DIR/.tmp.${pid_pad}."* 2>/dev/null || true
  fi
}

cleanup_on_exit() {
  if [ -n "${SLEEP_PID:-}" ]; then
    kill "$SLEEP_PID" 2>/dev/null || true
    SLEEP_PID=""
  fi
  remove_own_ticket
}

interruptible_sleep() {
  local secs="$1"
  [ "$secs" -gt 0 ] 2>/dev/null || return 0
  sleep "$secs" &
  SLEEP_PID=$!
  wait "$SLEEP_PID" 2>/dev/null || true
  SLEEP_PID=""
}

scan_queue_and_purge() {
  local t f name hb age stale_grave stale_owner
  local live_names="" sorted_names="" own_name idx line

  t="$(now)"
  own_name="${TICKET_FILE##*/}"

  # Clean up any leftover hidden temp files from crashed processes.
  for f in "$QUEUE_DIR"/.*; do
    name="${f##*/}"
    [ "$name" = "." ] || [ "$name" = ".." ] && continue
    [ -f "$f" ] || continue
    hb="$(path_mtime "$f")"
    is_uint "$hb" || continue
    age=$(( t - hb ))
    if [ "$age" -ge "$TICKET_STALE_SECONDS" ]; then
      rm -f "$f" 2>/dev/null || true
    fi
  done

  for f in "$QUEUE_DIR"/*.ticket; do
    [ -f "$f" ] || continue
    if [ "$f" = "$TICKET_FILE" ]; then
      live_names="${live_names}${own_name}
"
      continue
    fi

    hb="$(read_kv_field heartbeat_epoch "$f")"
    if ! is_uint "$hb"; then
      hb="$(read_kv_field created_epoch "$f")"
      if ! is_uint "$hb"; then
        hb="$(path_mtime "$f")"
      fi
    fi

    if is_uint "$hb"; then
      age=$(( t - hb ))
      if [ "$age" -ge "$TICKET_STALE_SECONDS" ]; then
        stale_grave="$QUEUE_DIR/.stale.$$.$(now_ns)"
        if mv "$f" "$stale_grave" 2>/dev/null; then
          stale_owner="$(read_kv_field owner "$stale_grave")"
          rm -f "$stale_grave" 2>/dev/null || true
          log "Purged stale queue ticket for '${stale_owner:-unknown}' (heartbeat age ${age}s, stale threshold ${TICKET_STALE_SECONDS}s)."
        fi
        continue
      fi
    fi

    live_names="${live_names}${f##*/}
"
  done

  QUEUE_HEAD_NAME=""
  QUEUE_HEAD_OWNER=""
  QUEUE_POS=0
  QUEUE_LEN=0

  [ -n "$live_names" ] || return 0

  sorted_names="$(printf '%s' "$live_names" | LC_ALL=C sort)"
  idx=0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    idx=$(( idx + 1 ))
    if [ "$idx" -eq 1 ]; then
      QUEUE_HEAD_NAME="$line"
      QUEUE_HEAD_OWNER="$(read_kv_field owner "$QUEUE_DIR/$line")"
    fi
    if [ "$line" = "$own_name" ]; then
      QUEUE_POS="$idx"
    fi
  done <<EOF
$sorted_names
EOF
  QUEUE_LEN="$idx"
}

# --- slots ------------------------------------------------------------------

slot_dir() {
  if [ "$1" -eq 1 ]; then printf '%s\n' "$BASE_LOCK_DIR"; else printf '%s.slot%s\n' "$BASE_LOCK_DIR" "$1"; fi
}

# Point LOCK_DIR / OWNER_FILE (used by every lock helper above) at slot $1.
use_slot() {
  CUR_SLOT="$1"
  LOCK_DIR="$(slot_dir "$1")"
  OWNER_FILE="$LOCK_DIR/owner"
}

# Print the slot this job already holds, or nothing.
find_own_slot() {
  local k=1
  while [ "$k" -le "$MAX_SLOTS" ]; do
    use_slot "$k"
    if [ -d "$LOCK_DIR" ] && [ "$(owner_field owner)" = "$OWNER_ID" ]; then
      printf '%s\n' "$k"
      use_slot 1
      return 0
    fi
    k=$(( k + 1 ))
  done
  use_slot 1
}

# Count slots that exist right now (no takeover); sets BUSY_SLOTS.
count_busy_slots() {
  local k=1
  BUSY_SLOTS=0
  while [ "$k" -le "$MAX_SLOTS" ]; do
    [ -d "$(slot_dir "$k")" ] && BUSY_SLOTS=$(( BUSY_SLOTS + 1 ))
    k=$(( k + 1 ))
  done
}

# MemAvailable in MB from MEMINFO_FILE (empty if unreadable).
mem_available_mb() {
  local k v rest
  [ -r "$MEMINFO_FILE" ] || return 0
  while read -r k v rest; do
    if [ "$k" = "MemAvailable:" ] && is_uint "$v"; then
      printf '%s\n' $(( v / 1024 ))
      return 0
    fi
  done < "$MEMINFO_FILE"
}

cpu_count() {
  local n="${FRONT_OFFICE_CI_LOCK_CPUS:-}"
  is_uint "$n" || n="$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || true)"
  is_uint "$n" && [ "$n" -gt 0 ] || n=1
  printf '%s\n' "$n"
}

# 1-minute load average x 100 from LOADAVG_FILE (empty if unreadable).
load_x100() {
  local first whole frac
  [ -r "$LOADAVG_FILE" ] || return 0
  read -r first _ < "$LOADAVG_FILE" || [ -n "${first:-}" ] || return 0
  whole="${first%%.*}"
  frac="${first#*.}"
  [ "$frac" = "$first" ] && frac="00"
  frac="${frac}00"
  frac="${frac:0:2}"
  is_uint "$whole" && is_uint "$frac" || return 0
  printf '%s\n' $(( 10#$whole * 100 + 10#$frac ))
}

# May one more job start while $1 slots are held, $2 of them still ramping up?
# The first job always may. Sets ADMIT_REASON when the answer is no.
admission_check() {
  local held="$1" young="$2" avail need lx cpus pct
  ADMIT_REASON=""
  ADMIT_MEM=""
  [ "$held" -eq 0 ] && return 0

  avail="$(mem_available_mb)"
  if ! is_uint "$avail"; then
    ADMIT_REASON="memory: cannot read MemAvailable from '$MEMINFO_FILE'"
    return 1
  fi
  ADMIT_MEM="$avail"
  need=$(( JOB_PEAK_MB + RESERVE_MB + young * JOB_PEAK_MB ))
  if [ "$avail" -lt "$need" ]; then
    ADMIT_REASON="memory: ${avail} MB available, need ${need} MB (peak ${JOB_PEAK_MB} + reserve ${RESERVE_MB} + ${young} ramping job(s) x ${JOB_PEAK_MB})"
    return 1
  fi

  if [ "$MAX_LOAD_PCT" -gt 0 ]; then
    lx="$(load_x100)"
    if is_uint "$lx"; then
      cpus="$(cpu_count)"
      pct=$(( lx / cpus ))
      if [ "$pct" -gt "$MAX_LOAD_PCT" ]; then
        ADMIT_REASON="CPU: load average is ${pct}% of ${cpus} CPUs, limit ${MAX_LOAD_PCT}%"
        return 1
      fi
    fi
  fi
  return 0
}

# Remove a stale lock. The lock is renamed first (atomic) so two waiters that
# both see it as stale cannot both delete it; only the one whose rename
# succeeds inspects $grave/owner. If the owner changed between the pre-check
# and the rename (another waiter took over and created a fresh lock), restore
# $grave instead of deleting it.
take_over_stale() {
  local holder="$1" age="$2" threshold="${3:-$STALE_SECONDS}"
  local grave actual_match=0 grave_owner actual_desc

  grave="$LOCK_DIR.stale.$$.$(now_ns)"
  # Re-check the holder right before the rename so a lock that changed hands
  # in the meantime is not moved.
  if [ "$(describe_holder)" != "$holder" ]; then
    return 0
  fi

  if mv "$LOCK_DIR" "$grave" 2>/dev/null; then
    if [ "$holder" = "unknown (owner file not written yet)" ]; then
      [ ! -f "$grave/owner" ] && actual_match=1
    elif [ "$holder" = "unknown (empty or invalid owner file)" ]; then
      [ -f "$grave/owner" ] && [ -z "$(owner_field owner "$grave/owner")" ] && actual_match=1
    else
      grave_owner="$(owner_field owner "$grave/owner")"
      [ "$grave_owner" = "$holder" ] && actual_match=1
    fi

    if [ "$actual_match" -ne 1 ]; then
      if [ ! -f "$grave/owner" ]; then
        actual_desc="unknown (owner file not written yet)"
      else
        actual_desc="$(owner_field owner "$grave/owner")"
        [ -n "$actual_desc" ] || actual_desc="unknown (empty or invalid owner file)"
      fi
      if [ ! -d "$LOCK_DIR" ]; then
        if mv "$grave" "$LOCK_DIR" 2>/dev/null; then
          log "WARNING: stale-lock takeover aborted; lock owner changed from '$holder' to '$actual_desc' before rename; restored lock."
        else
          log "WARNING: stale-lock takeover aborted; lock owner changed from '$holder' to '$actual_desc' before rename; could not restore '$grave' (left in place)."
        fi
      else
        log "WARNING: stale-lock takeover aborted; lock owner changed from '$holder' to '$actual_desc' before rename and '$LOCK_DIR' already exists (leaving '$grave' intact)."
      fi
      return 0
    fi

    rm -rf "$grave"
    log "Removed stale lock held by '$holder' (age ${age}s, stale threshold ${threshold}s)."
  elif [ -d "$LOCK_DIR" ]; then
    log "WARNING: could not remove stale lock held by '$holder' (age ${age}s); check that every runner account can remove it (sticky lock parent directory?)."
  fi
}

# --- light jobs (front-office#441) -----------------------------------------

# Is this job on the light list? Compares "repo:job" case-insensitively.
is_light_job() {
  local want entry
  want="$(printf '%s:%s' "$REPO" "$JOB" | tr '[:upper:]' '[:lower:]')"
  for entry in $LIGHT_JOBS; do
    entry="$(printf '%s' "$entry" | tr '[:upper:]' '[:lower:]')"
    [ "$entry" = "$want" ] && return 0
  done
  return 1
}

# Marker file for this job; job-completed.sh computes the same name.
light_marker_path() {
  printf '%s/%s.light\n' "$LIGHT_DIR" "$(printf '%s' "$OWNER_ID" | tr -c 'A-Za-z0-9._-' '_')"
}

# Record that this job skipped the lock, so job-completed.sh releases nothing
# for it. Prunes markers older than a day (a job whose completed hook never
# ran). A failure only logs: job-completed.sh then finds no slot owned by
# this job and leaves every slot alone anyway.
record_light_job() {
  local marker tmp f m t
  t="$(now)"
  mkdir -p "$LIGHT_DIR" 2>/dev/null || true
  if [ ! -d "$LIGHT_DIR" ] || [ ! -w "$LIGHT_DIR" ]; then
    log "WARNING: cannot write light-job marker directory '$LIGHT_DIR'; continuing without a marker."
    return 0
  fi
  for f in "$LIGHT_DIR"/*.light; do
    [ -f "$f" ] || continue
    m="$(path_mtime "$f")"
    is_uint "$m" && [ $(( t - m )) -ge 86400 ] && rm -f "$f" 2>/dev/null
  done
  marker="$(light_marker_path)"
  tmp="$marker.tmp.$$"
  if { printf 'owner=%s\n' "$OWNER_ID"; printf 'started_epoch=%s\n' "$t"; } > "$tmp" 2>/dev/null \
    && mv_replace "$tmp" "$marker"; then
    return 0
  fi
  rm -f "$tmp" 2>/dev/null || true
  log "WARNING: could not write light-job marker '$marker'; continuing without it."
  return 0
}

main() {
  local parent_dir wait_start announced
  local waited holder t started age threshold status_key
  local held young free_slot holders holder_ids first_holder first_age k own

  # A light job neither queues nor takes a slot, and never touches the lock.
  if is_light_job; then
    record_light_job
    log "Light job '$REPO:$JOB' (front-office#441): not taking the host CI lock; starting now ($OWNER_ID)."
    exit 0
  fi

  parent_dir="$(dirname "$LOCK_DIR")"
  if [ ! -d "$parent_dir" ] || [ ! -w "$parent_dir" ]; then
    log "ERROR: lock parent directory '$parent_dir' is missing or not writable; cannot take the lock."
    exit 1
  fi

  if [ -e "$QUEUE_DIR" ] && [ ! -d "$QUEUE_DIR" ]; then
    log "ERROR: lock queue path '$QUEUE_DIR' exists and is not a directory; cannot take the lock."
    exit 1
  fi
  if [ ! -d "$QUEUE_DIR" ]; then
    mkdir -p "$QUEUE_DIR" 2>/dev/null || true
  fi
  if [ ! -d "$QUEUE_DIR" ] || [ ! -w "$QUEUE_DIR" ]; then
    log "ERROR: lock queue directory '$QUEUE_DIR' is missing or not writable; cannot take the lock."
    exit 1
  fi

  if [ -n "$(find_own_slot)" ]; then
    log "Host CI lock is already held by this job; continuing."
    exit 0
  fi

  wait_start="$(now)"
  announced=""
  if [ "$MAX_SLOTS" -eq 1 ]; then
    log "Requesting host CI lock '$LOCK_DIR' for $OWNER_ID."
  else
    log "Requesting host CI lock '$LOCK_DIR' (up to $MAX_SLOTS slots; per-job peak ${JOB_PEAK_MB} MB, reserve ${RESERVE_MB} MB) for $OWNER_ID."
  fi

  trap 'cleanup_on_exit' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  if ! enqueue_ticket; then
    log "ERROR: could not create queue ticket in '$QUEUE_DIR'; cannot take the lock."
    exit 1
  fi

  while :; do
    if ! refresh_ticket; then
      if [ ! -d "$QUEUE_DIR" ] || [ ! -w "$QUEUE_DIR" ]; then
        log "ERROR: queue directory '$QUEUE_DIR' is no longer writable; cannot continue."
        exit 1
      fi
      log "WARNING: transient failure refreshing queue ticket '$TICKET_FILE'; retrying on next poll."
      interruptible_sleep "$POLL_SECONDS"
      continue
    fi

    scan_queue_and_purge

    if [ "$QUEUE_POS" -eq 1 ]; then
      # Head of the queue: look at every slot, recover stale ones, and pick
      # the first free slot.
      t="$(now)"
      held=0
      young=0
      free_slot=0
      holders=""
      holder_ids=""
      first_holder=""
      first_age=""
      k=1
      while [ "$k" -le "$MAX_SLOTS" ]; do
        use_slot "$k"
        if [ ! -d "$LOCK_DIR" ]; then
          [ "$free_slot" -eq 0 ] && free_slot="$k"
          k=$(( k + 1 ))
          continue
        fi

        holder="$(describe_holder)"
        if [ "$holder" = "$OWNER_ID" ]; then
          remove_own_ticket
          log "Host CI lock is already held by this job; continuing."
          exit 0
        fi

        age=""
        threshold="$STALE_SECONDS"
        if [ ! -f "$OWNER_FILE" ]; then
          started="$(path_mtime "$LOCK_DIR")"
          threshold="$UNLABELLED_GRACE_SECONDS"
          [ "$threshold" -gt "$STALE_SECONDS" ] && threshold="$STALE_SECONDS"
        else
          started="$(lock_started_epoch)"
        fi
        [ -n "$started" ] && age=$(( t - started ))

        if [ -n "$age" ] && [ "$age" -ge "$threshold" ]; then
          take_over_stale "$holder" "$age" "$threshold"
          if [ ! -d "$LOCK_DIR" ]; then
            [ "$free_slot" -eq 0 ] && free_slot="$k"
            k=$(( k + 1 ))
            continue
          fi
          # A failed or aborted takeover leaves the slot held; re-read it.
          holder="$(describe_holder)"
        fi

        held=$(( held + 1 ))
        if [ -z "$age" ] || [ "$age" -lt "$RAMP_SECONDS" ]; then
          young=$(( young + 1 ))
        fi
        holders="${holders}${holders:+, }'${holder}' (${age:-?}s)"
        holder_ids="${holder_ids}|${holder}"
        if [ -z "$first_holder" ]; then
          first_holder="$holder"
          first_age="$age"
        fi
        k=$(( k + 1 ))
      done

      waited=$(( t - wait_start ))

      if [ "$free_slot" -eq 0 ]; then
        if [ "$MAX_SLOTS" -eq 1 ]; then
          if [ "$first_holder" != "$announced" ]; then
            log "Lock held by '$first_holder' (held for ${first_age:-?}s). Waiting, polling every ${POLL_SECONDS}s."
            announced="$first_holder"
          else
            log "Still waiting on '$first_holder' (held for ${first_age:-?}s); this job has waited ${waited}s."
          fi
        else
          status_key="full${holder_ids}"
          if [ "$status_key" != "$announced" ]; then
            log "All $MAX_SLOTS host CI slots are busy: $holders. Waiting, polling every ${POLL_SECONDS}s."
            announced="$status_key"
          else
            log "Still waiting; all $MAX_SLOTS slots busy; this job has waited ${waited}s."
          fi
        fi
        interruptible_sleep "$POLL_SECONDS"
        continue
      fi

      if ! admission_check "$held" "$young"; then
        status_key="gate:${ADMIT_REASON%%:*}${holder_ids}"
        if [ "$status_key" != "$announced" ]; then
          log "Slot $free_slot/$MAX_SLOTS is free, but holding back ($ADMIT_REASON). Running: $holders. Waiting, polling every ${POLL_SECONDS}s."
          announced="$status_key"
        else
          log "Still holding back ($ADMIT_REASON); this job has waited ${waited}s."
        fi
        interruptible_sleep "$POLL_SECONDS"
        continue
      fi

      use_slot "$free_slot"
      if mkdir "$LOCK_DIR" 2>/dev/null; then
        if ! write_owner; then
          log "WARNING: could not write owner file '$OWNER_FILE'; lock is held but unlabeled."
        fi
        remove_own_ticket
        waited=$(( $(now) - wait_start ))
        if [ "$MAX_SLOTS" -eq 1 ]; then
          log "Acquired host CI lock after waiting ${waited}s ($(( waited / 60 ))m $(( waited % 60 ))s)."
        else
          log "Acquired host CI lock after waiting ${waited}s ($(( waited / 60 ))m $(( waited % 60 ))s) in slot $free_slot/$MAX_SLOTS; ${held} other job(s) running${ADMIT_MEM:+, ${ADMIT_MEM} MB available}."
        fi
        exit 0
      fi

      # mkdir failed: lost a race with another process, or a permission
      # problem. Retry quickly; the parent check above covers the permanent case.
      [ -d "$LOCK_DIR" ] || interruptible_sleep 1
      continue
    fi

    # Not at the head of the FIFO queue yet; wait for earlier waiter(s).
    t="$(now)"
    waited=$(( t - wait_start ))
    own="$(find_own_slot)"
    if [ -n "$own" ]; then
      remove_own_ticket
      log "Host CI lock is already held by this job; continuing."
      exit 0
    fi
    if [ "$MAX_SLOTS" -gt 1 ]; then
      count_busy_slots
      status_key="slots:${BUSY_SLOTS}:head:${QUEUE_HEAD_NAME}"
      if [ "$status_key" != "$announced" ]; then
        log "${BUSY_SLOTS}/${MAX_SLOTS} host CI slots busy; queued at position ${QUEUE_POS}/${QUEUE_LEN} behind '${QUEUE_HEAD_OWNER:-unknown}'. Waiting, polling every ${POLL_SECONDS}s."
        announced="$status_key"
      else
        log "Still queued at position ${QUEUE_POS}/${QUEUE_LEN} behind '${QUEUE_HEAD_OWNER:-unknown}'; this job has waited ${waited}s."
      fi
    elif [ -d "$LOCK_DIR" ]; then
      holder="$(describe_holder)"
      if [ "$holder" = "$OWNER_ID" ]; then
        remove_own_ticket
        log "Host CI lock is already held by this job; continuing."
        exit 0
      fi
      started="$(lock_started_epoch)"
      age=""
      [ -n "$started" ] && age=$(( t - started ))
      status_key="held:${holder}:head:${QUEUE_HEAD_NAME}"
      if [ "$status_key" != "$announced" ]; then
        log "Lock held by '$holder' (held for ${age:-?}s); queued at position ${QUEUE_POS}/${QUEUE_LEN} behind '${QUEUE_HEAD_OWNER:-unknown}'. Waiting, polling every ${POLL_SECONDS}s."
        announced="$status_key"
      else
        log "Still waiting on '$holder' (held for ${age:-?}s); queued at position ${QUEUE_POS}/${QUEUE_LEN}; this job has waited ${waited}s."
      fi
    else
      status_key="free:head:${QUEUE_HEAD_NAME}"
      if [ "$status_key" != "$announced" ]; then
        log "Lock is free, queued at position ${QUEUE_POS}/${QUEUE_LEN} behind '${QUEUE_HEAD_OWNER:-unknown}'. Waiting, polling every ${POLL_SECONDS}s."
        announced="$status_key"
      else
        log "Still queued at position ${QUEUE_POS}/${QUEUE_LEN} behind '${QUEUE_HEAD_OWNER:-unknown}'; this job has waited ${waited}s."
      fi
    fi
    interruptible_sleep "$POLL_SECONDS"
  done
}

if [ "${BASH_SOURCE[0]:-}" = "$0" ]; then
  main "$@"
fi
