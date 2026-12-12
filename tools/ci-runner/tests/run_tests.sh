#!/usr/bin/env bash
# Plain-bash tests for the CI runner lock hooks (no bats needed).
# Run with:  bash tools/ci-runner/tests/run_tests.sh
# Uses a temporary directory only; never touches /var/lock.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
STARTED="$HERE/../job-started.sh"
COMPLETED="$HERE/../job-completed.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/ci-lock-test.XXXXXX")"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$WORK"' EXIT

export FRONT_OFFICE_CI_LOCK_DIR="$WORK/front-office-ci.lock"
export FRONT_OFFICE_CI_LOCK_POLL_SECONDS=1
export FRONT_OFFICE_CI_LOCK_STALE_SECONDS=3600
LOCK="$FRONT_OFFICE_CI_LOCK_DIR"
QUEUE="${LOCK}.queue"

PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); printf 'ok   - %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$1"; }
check() { # check "description" command...
  local desc="$1"; shift
  if "$@"; then pass "$desc"; else fail "$desc"; fi
}
owner_of_lock() { sed -n 's/^owner=//p' "$LOCK/owner" 2>/dev/null; }
reset_lock() { rm -rf "$LOCK" "$LOCK".stale.* "$LOCK".slot* "$QUEUE"; }
owner_of_slot() { local d="$LOCK"; [ "$1" -eq 1 ] || d="$LOCK.slot$1"; sed -n 's/^owner=//p' "$d/owner" 2>/dev/null; }

ticket_count() {
  local dir="${1:-$QUEUE}" count=0 f
  [ -d "$dir" ] || { printf '0\n'; return 0; }
  for f in "$dir"/*.ticket; do
    [ -f "$f" ] && count=$((count + 1))
  done
  printf '%s\n' "$count"
}

stale_count() {
  local count=0 d
  for d in "$LOCK".stale.*; do
    [ -e "$d" ] && count=$((count + 1))
  done
  printf '%s\n' "$count"
}

wait_for_tickets() {
  local dir="$1" want="$2" tries=0
  while [ "$tries" -lt 80 ]; do
    if [ "$(ticket_count "$dir")" -ge "$want" ]; then
      return 0
    fi
    sleep 0.1 2>/dev/null || sleep 1
    tries=$((tries + 1))
  done
  return 1
}

# Run a hook as a simulated job: as_job <runner> <job> <script>
# The subshell execs the hook, so when backgrounded `$!` is the hook process
# itself and `kill` actually stops it.
as_job() {
  local runner="$1" job="$2" script="$3"
  ( exec env RUNNER_NAME="$runner" GITHUB_REPOSITORY="example/repo" GITHUB_RUN_ID="100" \
    GITHUB_RUN_ATTEMPT="1" GITHUB_JOB="$job" bash "$script" )
}
# Background variant: as_job_bg <runner> <job> <script> <logfile>; sets BG_PID.
as_job_bg() {
  local runner="$1" job="$2" script="$3" logfile="$4"
  ( exec env RUNNER_NAME="$runner" GITHUB_REPOSITORY="example/repo" GITHUB_RUN_ID="100" \
    GITHUB_RUN_ATTEMPT="1" GITHUB_JOB="$job" bash "$script" ) > "$logfile" 2>&1 &
  BG_PID=$!
}
stop_job() { kill "$1" 2>/dev/null; wait "$1" 2>/dev/null; }
id_of() { printf '%s|example/repo|100|1|%s' "$1" "$2"; }

# ---------------------------------------------------------------------------
echo "# test 1: second job waits until the first releases the lock"
reset_lock
as_job runner-a web "$STARTED" > "$WORK/a-start.log" 2>&1
check "job A acquires the free lock with exit 0" test $? -eq 0
check "lock is owned by job A" test "$(owner_of_lock)" = "$(id_of runner-a web)"

as_job_bg runner-b r "$STARTED" "$WORK/b-start.log"
B_PID=$BG_PID
sleep 3
check "job B is still waiting while A holds the lock" kill -0 "$B_PID"
check "lock is still owned by job A while B waits" test "$(owner_of_lock)" = "$(id_of runner-a web)"
check "job B logs who it is waiting on" grep -q "Lock held by '$(id_of runner-a web)'" "$WORK/b-start.log"

as_job runner-a web "$COMPLETED" > "$WORK/a-done.log" 2>&1
check "job A's completed hook exits 0" test $? -eq 0
wait "$B_PID"
B_RC=$?
check "job B's started hook exits 0 after an ordinary wait" test "$B_RC" -eq 0
check "lock is now owned by job B" test "$(owner_of_lock)" = "$(id_of runner-b r)"
check "job B logs the time spent waiting" grep -Eq "Acquired host CI lock after waiting [1-9][0-9]*s" "$WORK/b-start.log"
echo "  job B log:"; sed 's/^/    | /' "$WORK/b-start.log"

as_job runner-b r "$COMPLETED" > /dev/null 2>&1
check "job B releases the lock" test ! -d "$LOCK"

# ---------------------------------------------------------------------------
echo "# test 2: stale lock is taken over"
reset_lock
mkdir "$LOCK"
old=$(( $(date -u +%s) - 7200 ))
printf 'owner=%s\nstarted_epoch=%s\n' "crashed-runner|example/repo|1|1|web" "$old" > "$LOCK/owner"
as_job runner-c web "$STARTED" > "$WORK/c-start.log" 2>&1
check "started hook exits 0 after stale takeover" test $? -eq 0
check "stale takeover is logged" grep -q "Removed stale lock held by 'crashed-runner|example/repo|1|1|web'" "$WORK/c-start.log"
check "lock is now owned by the new job" test "$(owner_of_lock)" = "$(id_of runner-c web)"
echo "  takeover log:"; sed 's/^/    | /' "$WORK/c-start.log"

# A lock younger than the threshold must NOT be taken over.
reset_lock
mkdir "$LOCK"
printf 'owner=%s\nstarted_epoch=%s\n' "busy-runner|example/repo|2|1|r" "$(date -u +%s)" > "$LOCK/owner"
as_job_bg runner-d web "$STARTED" "$WORK/d-start.log"
D_PID=$BG_PID
sleep 2
check "a fresh lock is not taken over" test "$(owner_of_lock)" = "busy-runner|example/repo|2|1|r"
check "waiting job stays blocked on a fresh lock" kill -0 "$D_PID"
stop_job "$D_PID"
check "stopped waiter is gone (no stray process)" sh -c "! kill -0 $D_PID 2>/dev/null"
check "SIGTERM trap removes stopped waiter's queue ticket" test "$(ticket_count)" -eq 0

# ---------------------------------------------------------------------------
echo "# test 3: completed hook does not remove someone else's lock"
reset_lock
mkdir "$LOCK"
printf 'owner=%s\nstarted_epoch=%s\n' "other-runner|example/repo|9|1|web" "$(date -u +%s)" > "$LOCK/owner"
as_job runner-e web "$COMPLETED" > "$WORK/e-done.log" 2>&1
check "completed hook exits 0 for a lock owned by another job" test $? -eq 0
check "the other job's lock is left in place" test "$(owner_of_lock)" = "other-runner|example/repo|9|1|web"
check "leaving the lock is logged" grep -q "leaving it in place" "$WORK/e-done.log"

# Same runner and job name but a different run attempt is a different owner.
RUNNER_NAME=other-runner GITHUB_REPOSITORY=example/repo GITHUB_RUN_ID=9 \
  GITHUB_RUN_ATTEMPT=2 GITHUB_JOB=web bash "$COMPLETED" > /dev/null 2>&1
check "a different run attempt does not remove the lock" test -d "$LOCK"

# ---------------------------------------------------------------------------
echo "# test 4: completed hook with the lock already gone"
reset_lock
as_job runner-f web "$COMPLETED" > "$WORK/f-done.log" 2>&1
check "completed hook exits 0 when no lock exists" test $? -eq 0
check "missing lock is logged" grep -q "nothing to release" "$WORK/f-done.log"

# ---------------------------------------------------------------------------
echo "# test 5: fallback identity when runner env vars are unset"
reset_lock
env -u RUNNER_NAME -u GITHUB_RUN_ID -u GITHUB_RUN_ATTEMPT -u GITHUB_JOB -u GITHUB_REPOSITORY \
  bash "$STARTED" > /dev/null 2>&1
check "started hook exits 0 with no runner env" test $? -eq 0
check "fallback owner id is recorded" test "$(owner_of_lock)" = "unknown-runner|unknown-repo|no-run-id|1|unknown-job"
env -u RUNNER_NAME -u GITHUB_RUN_ID -u GITHUB_RUN_ATTEMPT -u GITHUB_JOB -u GITHUB_REPOSITORY \
  bash "$COMPLETED" > /dev/null 2>&1
check "completed hook with the same fallback id releases the lock" test ! -d "$LOCK"

# ---------------------------------------------------------------------------
echo "# test 6: FIFO queueing prevents starvation and queue-jumping"
reset_lock
as_job runner-a web "$STARTED" > /dev/null 2>&1

as_job_bg runner-b r "$STARTED" "$WORK/fifo-b.log"
B_PID=$BG_PID
check "waiter B enqueues first" wait_for_tickets "$QUEUE" 1

as_job_bg runner-c web "$STARTED" "$WORK/fifo-c.log"
C_PID=$BG_PID
check "waiter C enqueues second" wait_for_tickets "$QUEUE" 2

as_job_bg runner-d web "$STARTED" "$WORK/fifo-d.log"
D_PID=$BG_PID
check "waiter D enqueues third" wait_for_tickets "$QUEUE" 3

as_job runner-a web "$COMPLETED" > /dev/null 2>&1
wait "$B_PID"
check "earliest waiter B acquires first with exit 0" test $? -eq 0
check "lock belongs to earliest waiter B" test "$(owner_of_lock)" = "$(id_of runner-b r)"
check "later waiters C and D remain queued behind B" sh -c "kill -0 $C_PID 2>/dev/null && kill -0 $D_PID 2>/dev/null"

as_job runner-b r "$COMPLETED" > /dev/null 2>&1
wait "$C_PID"
check "second waiter C acquires before D with exit 0" test $? -eq 0
check "lock belongs to second waiter C" test "$(owner_of_lock)" = "$(id_of runner-c web)"
check "third waiter D remains queued behind C" kill -0 "$D_PID"

as_job runner-c web "$COMPLETED" > /dev/null 2>&1
wait "$D_PID"
check "third waiter D acquires last with exit 0" test $? -eq 0
check "lock belongs to third waiter D" test "$(owner_of_lock)" = "$(id_of runner-d web)"
as_job runner-d web "$COMPLETED" > /dev/null 2>&1
check "queue is empty after all FIFO waiters complete" test "$(ticket_count)" -eq 0

# New job arriving while the lock is free during an earlier waiter's sleep must NOT jump the queue.
reset_lock
as_job runner-a web "$STARTED" > /dev/null 2>&1
FRONT_OFFICE_CI_LOCK_POLL_SECONDS=3 as_job_bg runner-x web "$STARTED" "$WORK/fifo-x.log"
X_PID=$BG_PID
check "slow-polling waiter X enqueues while A holds lock" wait_for_tickets "$QUEUE" 1
sleep 1
as_job runner-a web "$COMPLETED" > /dev/null 2>&1

FRONT_OFFICE_CI_LOCK_POLL_SECONDS=1 as_job_bg runner-y r "$STARTED" "$WORK/fifo-y.log"
Y_PID=$BG_PID
check "fast-polling newcomer Y enqueues after X" wait_for_tickets "$QUEUE" 2
sleep 1
check "newcomer Y does not jump ahead while X finishes poll sleep" kill -0 "$Y_PID"
wait "$X_PID"
check "earlier waiter X acquires ahead of newcomer Y" test $? -eq 0
check "lock belongs to earlier waiter X" test "$(owner_of_lock)" = "$(id_of runner-x web)"
check "newcomer Y waits until X finishes" kill -0 "$Y_PID"
as_job runner-x web "$COMPLETED" > /dev/null 2>&1
wait "$Y_PID"
check "newcomer Y acquires after X releases" test $? -eq 0
check "lock belongs to newcomer Y" test "$(owner_of_lock)" = "$(id_of runner-y r)"
as_job runner-y r "$COMPLETED" > /dev/null 2>&1

# ---------------------------------------------------------------------------
echo "# test 7: killed waiter (SIGKILL) ticket is purged after TICKET_STALE_SECONDS"
reset_lock
as_job runner-a web "$STARTED" > /dev/null 2>&1

FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS=2 as_job_bg runner-b r "$STARTED" "$WORK/kill-b.log"
B_PID=$BG_PID
check "waiter B enqueues before SIGKILL" wait_for_tickets "$QUEUE" 1
kill -9 "$B_PID" 2>/dev/null || true
wait "$B_PID" 2>/dev/null || true
check "SIGKILL leaves orphaned ticket in queue" test "$(ticket_count)" -eq 1

as_job runner-a web "$COMPLETED" > /dev/null 2>&1
FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS=2 as_job_bg runner-c web "$STARTED" "$WORK/kill-c.log"
C_PID=$BG_PID
wait "$C_PID"
check "subsequent waiter C recovers and acquires with exit 0" test $? -eq 0
check "stale ticket purge is logged" grep -q "Purged stale queue ticket" "$WORK/kill-c.log"
check "lock belongs to waiter C after stale ticket eviction" test "$(owner_of_lock)" = "$(id_of runner-c web)"
check "no stale tickets remain in queue" test "$(ticket_count)" -eq 0
as_job runner-c web "$COMPLETED" > /dev/null 2>&1

check "default TICKET_STALE_SECONDS is 60 at POLL=10 STALE=3600" bash -c '
  unset FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS
  export FRONT_OFFICE_CI_LOCK_POLL_SECONDS=10 FRONT_OFFICE_CI_LOCK_STALE_SECONDS=3600
  source "$1"
  test "$TICKET_STALE_SECONDS" -eq 60
' _ "$STARTED"
check "default TICKET_STALE_SECONDS scales with POLL_SECONDS*6 when > 60" bash -c '
  unset FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS
  export FRONT_OFFICE_CI_LOCK_POLL_SECONDS=15 FRONT_OFFICE_CI_LOCK_STALE_SECONDS=3600
  source "$1"
  test "$TICKET_STALE_SECONDS" -eq 90
' _ "$STARTED"
check "default TICKET_STALE_SECONDS clamps to STALE_SECONDS when STALE < 60" bash -c '
  unset FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS
  export FRONT_OFFICE_CI_LOCK_POLL_SECONDS=10 FRONT_OFFICE_CI_LOCK_STALE_SECONDS=25
  source "$1"
  test "$TICKET_STALE_SECONDS" -eq 25
' _ "$STARTED"

# ---------------------------------------------------------------------------
echo "# test 8: unlabelled lock clears within UNLABELLED_GRACE_SECONDS and write_owner cleans temp"
reset_lock
mkdir "$LOCK"
FRONT_OFFICE_CI_LOCK_UNLABELLED_GRACE_SECONDS=2 as_job_bg runner-e web "$STARTED" "$WORK/unlabelled-e.log"
E_PID=$BG_PID
sleep 0.4 2>/dev/null || true
check "fresh unlabelled lock is not removed before grace period" kill -0 "$E_PID"
wait "$E_PID"
check "waiter clears unlabelled lock after UNLABELLED_GRACE_SECONDS" test $? -eq 0
check "unlabelled stale takeover is logged with grace threshold" grep -q "Removed stale lock held by 'unknown (owner file not written yet)'" "$WORK/unlabelled-e.log"
check "unlabelled takeover reports grace threshold 2s" grep -q "stale threshold 2s" "$WORK/unlabelled-e.log"
check "lock is now owned by waiter E" test "$(owner_of_lock)" = "$(id_of runner-e web)"
check "no stale grave directory remains after unlabelled takeover" test "$(stale_count)" -eq 0
as_job runner-e web "$COMPLETED" > /dev/null 2>&1

# write_owner must clean up owner.tmp.* on mv failure and return non-zero.
reset_lock
mkdir "$LOCK"
bash -c '
  source "$1"
  mv() { return 1; }
  write_owner
' _ "$STARTED" > /dev/null 2>&1
check "write_owner returns non-zero on mv failure" test $? -ne 0
check "write_owner leaves no stray owner.tmp.* files inside lock dir" sh -c '
  for f in "$1"/owner.tmp.*; do
    [ -e "$f" ] && exit 1
  done
  exit 0
' _ "$LOCK"
reset_lock
bash -c '
  source "$1"
  write_owner
' _ "$STARTED" > /dev/null 2>&1
check "write_owner returns non-zero when lock dir is missing" test $? -ne 0

# ---------------------------------------------------------------------------
echo "# test 9: double-takeover post-rename owner mismatch aborts and restores lock"
reset_lock
mkdir "$LOCK"
old=$(( $(date -u +%s) - 7200 ))
printf 'owner=%s\nstarted_epoch=%s\n' "stale-runner|example/repo|1|1|web" "$old" > "$LOCK/owner"
bash -c '
  source "$1"
  describe_holder() {
    printf "owner=%s\nstarted_epoch=%s\n" "winner-runner|example/repo|2|1|r" "$(now)" > "$OWNER_FILE"
    printf "%s" "stale-runner|example/repo|1|1|web"
  }
  take_over_stale "stale-runner|example/repo|1|1|web" 7200 3600
' _ "$STARTED" > "$WORK/double-labelled.log" 2>&1
check "post-rename owner mismatch (labelled) exits 0" test $? -eq 0
check "post-rename mismatch logs abort and restore warning" grep -q "stale-lock takeover aborted" "$WORK/double-labelled.log"
check "winner lock is restored in place after mismatch" test "$(owner_of_lock)" = "winner-runner|example/repo|2|1|r"
check "no stale grave directory remains after restore (labelled)" test "$(stale_count)" -eq 0

# Unlabelled expected, but owner file was written before mv executed.
reset_lock
mkdir "$LOCK"
bash -c '
  source "$1"
  describe_holder() {
    printf "owner=%s\nstarted_epoch=%s\n" "fast-holder|example/repo|3|1|web" "$(now)" > "$OWNER_FILE"
    printf "%s" "unknown (owner file not written yet)"
  }
  take_over_stale "unknown (owner file not written yet)" 65 60
' _ "$STARTED" > "$WORK/double-unlabelled.log" 2>&1
check "post-rename owner mismatch (unlabelled) exits 0" test $? -eq 0
check "post-rename unlabelled mismatch logs abort warning" grep -q "stale-lock takeover aborted" "$WORK/double-unlabelled.log"
check "newly written holder lock is preserved in place" test "$(owner_of_lock)" = "fast-holder|example/repo|3|1|web"
check "no stale grave directory remains after restore (unlabelled)" test "$(stale_count)" -eq 0

# ---------------------------------------------------------------------------
# Multi-slot admission. Fake /proc files so the tests control memory and load.
MEMINFO="$WORK/meminfo"
LOADAVG="$WORK/loadavg"
set_mem_mb() { printf 'MemTotal:       16000000 kB\nMemFree:         1000000 kB\nMemAvailable:   %s kB\n' "$(( $1 * 1024 ))" > "$MEMINFO"; }
set_load() { printf '%s 0.50 0.40 1/200 12345\n' "$1" > "$LOADAVG"; }
slots_env() {
  export FRONT_OFFICE_CI_LOCK_MAX_SLOTS=3 FRONT_OFFICE_CI_LOCK_JOB_PEAK_MB=2048 \
    FRONT_OFFICE_CI_LOCK_RESERVE_MB=512 FRONT_OFFICE_CI_LOCK_RAMP_SECONDS=600 \
    FRONT_OFFICE_CI_LOCK_MAX_LOAD_PCT=85 FRONT_OFFICE_CI_LOCK_CPUS=4 \
    FRONT_OFFICE_CI_LOCK_MEMINFO_FILE="$MEMINFO" FRONT_OFFICE_CI_LOCK_LOADAVG_FILE="$LOADAVG"
}
wait_exit() { # wait_exit <pid> <seconds>: 0 if it exited 0 in time
  local tries=0
  while kill -0 "$1" 2>/dev/null && [ "$tries" -lt "$(( $2 * 10 ))" ]; do
    sleep 0.1 2>/dev/null || sleep 1; tries=$((tries + 1))
  done
  kill -0 "$1" 2>/dev/null && return 1
  wait "$1"
}

echo "# test 10: plenty of memory fills every slot, then the next job waits for a free slot"
reset_lock
slots_env
set_mem_mb 16000
set_load 0.50
as_job runner-a web "$STARTED" > "$WORK/s-a.log" 2>&1
check "job A takes slot 1 with exit 0" test $? -eq 0
as_job runner-b web "$STARTED" > "$WORK/s-b.log" 2>&1
check "job B takes slot 2 at once with exit 0" test $? -eq 0
as_job runner-c web "$STARTED" > "$WORK/s-c.log" 2>&1
check "job C takes slot 3 at once with exit 0" test $? -eq 0
check "slot 1 belongs to A" test "$(owner_of_slot 1)" = "$(id_of runner-a web)"
check "slot 2 belongs to B" test "$(owner_of_slot 2)" = "$(id_of runner-b web)"
check "slot 3 belongs to C" test "$(owner_of_slot 3)" = "$(id_of runner-c web)"
check "B's log names its slot and the memory it saw" grep -q "in slot 2/3; 1 other job(s) running, 16000 MB available" "$WORK/s-b.log"
check "owner file records the slot number" grep -q '^slot=3$' "$LOCK.slot3/owner"
as_job_bg runner-d web "$STARTED" "$WORK/s-d.log"
D_PID=$BG_PID
sleep 2
check "job D waits while all 3 slots are busy" kill -0 "$D_PID"
check "D logs that all slots are busy" grep -q "All 3 host CI slots are busy" "$WORK/s-d.log"
as_job runner-b web "$COMPLETED" > "$WORK/s-b-done.log" 2>&1
check "B's completed hook releases slot 2 only" sh -c "test ! -d '$LOCK.slot2' && test -d '$LOCK' && test -d '$LOCK.slot3'"
check "B's release names the slot" grep -q "Released host CI lock slot 2" "$WORK/s-b-done.log"
wait_exit "$D_PID" 10
check "job D takes the freed slot with exit 0" test $? -eq 0
check "slot 2 now belongs to D" test "$(owner_of_slot 2)" = "$(id_of runner-d web)"
for j in a c d; do as_job "runner-$j" web "$COMPLETED" > /dev/null 2>&1; done
check "every slot is released after all jobs complete" sh -c "! ls -d '$LOCK' '$LOCK'.slot* >/dev/null 2>&1"

echo "# test 11: memory check holds a job back until memory frees up"
reset_lock
slots_env
set_mem_mb 4000
as_job runner-a web "$STARTED" > /dev/null 2>&1
as_job_bg runner-b web "$STARTED" "$WORK/m-b.log"
B_PID=$BG_PID
sleep 2
check "B waits: 4000 MB < peak 2048 + reserve 512 + 1 ramping job x 2048" kill -0 "$B_PID"
check "B logs the memory reason" grep -q "holding back (memory: 4000 MB available, need 4608 MB" "$WORK/m-b.log"
set_mem_mb 5000
wait_exit "$B_PID" 10
check "B starts in slot 2 once 5000 MB is available" test $? -eq 0
check "slot 2 belongs to B" test "$(owner_of_slot 2)" = "$(id_of runner-b web)"
as_job runner-a web "$COMPLETED" > /dev/null 2>&1
as_job runner-b web "$COMPLETED" > /dev/null 2>&1

echo "# test 12: a job past the ramp-up time is not counted at its full peak again"
reset_lock
slots_env
set_mem_mb 3000
mkdir "$LOCK"
printf 'owner=%s\nstarted_epoch=%s\n' "old-runner|example/repo|5|1|web" "$(( $(date -u +%s) - 700 ))" > "$LOCK/owner"
as_job runner-b web "$STARTED" > "$WORK/r-b.log" 2>&1
check "B starts next to a 700s-old job with 3000 MB free (needs 2560)" test $? -eq 0
check "slot 2 belongs to B" test "$(owner_of_slot 2)" = "$(id_of runner-b web)"
as_job_bg runner-c web "$STARTED" "$WORK/r-c.log"
C_PID=$BG_PID
sleep 2
check "C waits because B is still ramping up (needs 4608)" kill -0 "$C_PID"
stop_job "$C_PID"
check "old job's slot 1 is left alone" test "$(owner_of_slot 1)" = "old-runner|example/repo|5|1|web"
as_job runner-b web "$COMPLETED" > /dev/null 2>&1

echo "# test 13: CPU check holds a job back while load is high"
reset_lock
slots_env
set_mem_mb 16000
set_load 3.90
as_job runner-a web "$STARTED" > /dev/null 2>&1
as_job_bg runner-b web "$STARTED" "$WORK/c-b.log"
B_PID=$BG_PID
sleep 2
check "B waits while load is 97% of 4 CPUs" kill -0 "$B_PID"
check "B logs the CPU reason" grep -q "holding back (CPU: load average is 97% of 4 CPUs, limit 85%)" "$WORK/c-b.log"
set_load 1.00
wait_exit "$B_PID" 10
check "B starts once load drops to 25%" test $? -eq 0
as_job runner-a web "$COMPLETED" > /dev/null 2>&1
as_job runner-b web "$COMPLETED" > /dev/null 2>&1
set_load 0.50

echo "# test 14: unreadable meminfo allows only the first job"
reset_lock
slots_env
export FRONT_OFFICE_CI_LOCK_MEMINFO_FILE="$WORK/no-such-meminfo"
as_job runner-a web "$STARTED" > /dev/null 2>&1
check "the first job still starts without meminfo" test $? -eq 0
as_job_bg runner-b web "$STARTED" "$WORK/u-b.log"
B_PID=$BG_PID
sleep 2
check "a second job waits when memory cannot be read" kill -0 "$B_PID"
check "it logs that meminfo is unreadable" grep -q "cannot read MemAvailable" "$WORK/u-b.log"
as_job runner-a web "$COMPLETED" > /dev/null 2>&1
wait_exit "$B_PID" 10
check "it takes slot 1 once that frees up" test "$(owner_of_slot 1)" = "$(id_of runner-b web)"
as_job runner-b web "$COMPLETED" > /dev/null 2>&1

echo "# test 15: stale slot 2 is taken over; completed hook ignores graves and others' slots"
reset_lock
slots_env
set_mem_mb 16000
as_job runner-a web "$STARTED" > /dev/null 2>&1
mkdir "$LOCK.slot2" "$LOCK.slot3"
printf 'owner=%s\nstarted_epoch=%s\n' "crashed-runner|example/repo|1|1|web" "$(( $(date -u +%s) - 7200 ))" > "$LOCK.slot2/owner"
printf 'owner=%s\nstarted_epoch=%s\n' "busy-runner|example/repo|3|1|web" "$(date -u +%s)" > "$LOCK.slot3/owner"
as_job runner-b web "$STARTED" > "$WORK/st-b.log" 2>&1
check "B exits 0 after taking over stale slot 2" test $? -eq 0
check "takeover of slot 2 is logged" grep -q "Removed stale lock held by 'crashed-runner|example/repo|1|1|web'" "$WORK/st-b.log"
check "slot 2 belongs to B" test "$(owner_of_slot 2)" = "$(id_of runner-b web)"
mkdir "$LOCK.slot2.stale.999.1"
as_job runner-z web "$COMPLETED" > "$WORK/st-z.log" 2>&1
check "a job holding no slot leaves every slot in place" sh -c "test -d '$LOCK' && test -d '$LOCK.slot2' && test -d '$LOCK.slot3'"
check "it logs that it is leaving them" grep -q "leaving it in place" "$WORK/st-z.log"
as_job runner-b web "$COMPLETED" > /dev/null 2>&1
check "B releases only slot 2" sh -c "test ! -d '$LOCK.slot2' && test -d '$LOCK.slot3' && test -d '$LOCK.slot2.stale.999.1'"
rm -rf "$LOCK.slot2.stale.999.1"

echo "# test 16: invalid slot settings fail fast"
reset_lock
FRONT_OFFICE_CI_LOCK_MAX_SLOTS=0 as_job runner-a web "$STARTED" > /dev/null 2>&1
check "MAX_SLOTS=0 exits non-zero" test $? -ne 0
FRONT_OFFICE_CI_LOCK_JOB_PEAK_MB=4g as_job runner-a web "$STARTED" > /dev/null 2>&1
check "a non-numeric JOB_PEAK_MB exits non-zero" test $? -ne 0
unset FRONT_OFFICE_CI_LOCK_MAX_SLOTS FRONT_OFFICE_CI_LOCK_JOB_PEAK_MB FRONT_OFFICE_CI_LOCK_RESERVE_MB \
  FRONT_OFFICE_CI_LOCK_RAMP_SECONDS FRONT_OFFICE_CI_LOCK_MAX_LOAD_PCT FRONT_OFFICE_CI_LOCK_CPUS \
  FRONT_OFFICE_CI_LOCK_MEMINFO_FILE FRONT_OFFICE_CI_LOCK_LOADAVG_FILE

# ---------------------------------------------------------------------------
# Light jobs (front-office#441). The tests list "example/repo:changes" as the
# only light job; test 19 also checks the built-in list.
LIGHT="${LOCK}.light"
export FRONT_OFFICE_CI_LIGHT_JOBS="example/repo:changes"
light_count() {
  local count=0 f
  for f in "$LIGHT"/*.light; do [ -f "$f" ] && count=$((count + 1)); done
  printf '%s\n' "$count"
}
reset_all() { reset_lock; rm -rf "$LIGHT"; }
# as_job_repo <repo> <runner> <job> <script>
as_job_repo() {
  local repo="$1" runner="$2" job="$3" script="$4"
  ( exec env RUNNER_NAME="$runner" GITHUB_REPOSITORY="$repo" GITHUB_RUN_ID="100" \
    GITHUB_RUN_ATTEMPT="1" GITHUB_JOB="$job" bash "$script" )
}

echo "# test 17: light job takes no slot and does not wait for a held lock"
reset_all
as_job runner-a web "$STARTED" > /dev/null 2>&1
check "heavy job A holds the lock" test "$(owner_of_lock)" = "$(id_of runner-a web)"
as_job_bg runner-l changes "$STARTED" "$WORK/l-start.log"
L_PID=$BG_PID
wait_exit "$L_PID" 3
check "light job's started hook exits 0 within 3s while A holds the lock" test $? -eq 0
check "light job logs that it skipped the lock" grep -q "not taking the host CI lock" "$WORK/l-start.log"
check "lock is still owned by A" test "$(owner_of_lock)" = "$(id_of runner-a web)"
check "light job left no queue ticket" test "$(ticket_count)" -eq 0
check "light job created no slot directory" sh -c "! ls -d '$LOCK'.slot* >/dev/null 2>&1"
check "light job recorded a marker for job-completed.sh" test "$(light_count)" -eq 1
check "the marker names the light job" grep -q "^owner=$(id_of runner-l changes)\$" "$LIGHT"/*.light
as_job runner-a web "$COMPLETED" > /dev/null 2>&1
as_job runner-l changes "$COMPLETED" > /dev/null 2>&1
reset_all
as_job runner-l changes "$STARTED" > /dev/null 2>&1
check "light job on an idle host does not create the lock either" test ! -d "$LOCK"
as_job runner-l changes "$COMPLETED" > /dev/null 2>&1
export FRONT_OFFICE_CI_LOCK_MAX_SLOTS=3 FRONT_OFFICE_CI_LOCK_MEMINFO_FILE="$MEMINFO" \
  FRONT_OFFICE_CI_LOCK_LOADAVG_FILE="$LOADAVG" FRONT_OFFICE_CI_LOCK_CPUS=4
set_mem_mb 16000
reset_all
as_job runner-l changes "$STARTED" > /dev/null 2>&1
check "with 3 slots, a light job takes none of them" sh -c "! ls -d '$LOCK' '$LOCK'.slot* >/dev/null 2>&1"
as_job runner-l changes "$COMPLETED" > /dev/null 2>&1
unset FRONT_OFFICE_CI_LOCK_MAX_SLOTS FRONT_OFFICE_CI_LOCK_MEMINFO_FILE FRONT_OFFICE_CI_LOCK_LOADAVG_FILE \
  FRONT_OFFICE_CI_LOCK_CPUS

echo "# test 18: a light job's completion cannot release a slot held by another job"
reset_all
as_job runner-a web "$STARTED" > /dev/null 2>&1
as_job runner-l changes "$STARTED" > /dev/null 2>&1
as_job runner-l changes "$COMPLETED" > "$WORK/l-done.log" 2>&1
check "light job's completed hook exits 0" test $? -eq 0
check "A's lock is left in place" test "$(owner_of_lock)" = "$(id_of runner-a web)"
check "light job logs that it has nothing to release" grep -q "took no host CI lock slot; nothing to release" "$WORK/l-done.log"
check "light job removed its own marker" test "$(light_count)" -eq 0
# Same light job again while two slots are held by other jobs: still nothing
# is released.
mkdir "$LOCK.slot2"
printf 'owner=%s\nstarted_epoch=%s\n' "other-runner|example/repo|7|1|r" "$(date -u +%s)" > "$LOCK.slot2/owner"
as_job runner-l changes "$STARTED" > /dev/null 2>&1
as_job runner-l changes "$COMPLETED" > /dev/null 2>&1
check "with two slots held by others, both stay after a light completion" \
  sh -c "test -d '$LOCK' && test -d '$LOCK.slot2'"
# A light job whose marker was lost (e.g. the marker directory was not
# writable) falls through to the ownership check and still releases nothing.
as_job runner-l changes "$STARTED" > /dev/null 2>&1
rm -rf "$LIGHT"
as_job runner-l changes "$COMPLETED" > "$WORK/l-done2.log" 2>&1
check "without its marker, the light job still leaves A's lock alone" test "$(owner_of_lock)" = "$(id_of runner-a web)"
check "and leaves the other slot alone" test "$(owner_of_slot 2)" = "other-runner|example/repo|7|1|r"
check "and logs that the lock is not its own" grep -q "leaving it in place" "$WORK/l-done2.log"
# A marker left by a different job (same file name after sanitising) is ignored.
mkdir -p "$LIGHT"
printf 'owner=%s\n' "someone-else" > "$LIGHT/$(printf '%s' "$(id_of runner-a web)" | tr -c 'A-Za-z0-9._-' '_').light"
as_job runner-a web "$COMPLETED" > "$WORK/a-done-light.log" 2>&1
check "a marker naming another owner does not stop A releasing its own lock" test ! -d "$LOCK"
rm -rf "$LOCK.slot2" "$LIGHT"

echo "# test 19: normal jobs behave as before"
reset_all
as_job runner-a web "$STARTED" > /dev/null 2>&1
as_job_bg runner-b r "$STARTED" "$WORK/n-b.log"
B_PID=$BG_PID
sleep 2
check "a job not on the light list still waits for the lock" kill -0 "$B_PID"
check "it left no light marker" test "$(light_count)" -eq 0
check "it does not log the light bypass" sh -c "! grep -q 'Light job' '$WORK/n-b.log'"
as_job runner-a web "$COMPLETED" > /dev/null 2>&1
wait_exit "$B_PID" 10
check "it takes the lock once A releases it" test "$(owner_of_lock)" = "$(id_of runner-b r)"
as_job runner-b r "$COMPLETED" > "$WORK/n-b-done.log" 2>&1
check "its completed hook releases its lock as before" test ! -d "$LOCK"
check "and logs the release" grep -q "Released host CI lock" "$WORK/n-b-done.log"
# The same job id in a repo that is not listed is not light.
as_job runner-a web "$STARTED" > /dev/null 2>&1
( exec env RUNNER_NAME=runner-o GITHUB_REPOSITORY="other/repo" GITHUB_RUN_ID=100 GITHUB_RUN_ATTEMPT=1 \
  GITHUB_JOB=changes bash "$STARTED" ) > "$WORK/n-o.log" 2>&1 &
O_PID=$!
sleep 2
check "job id 'changes' in an unlisted repo still waits" kill -0 "$O_PID"
stop_job "$O_PID"
# An empty list turns the bypass off.
FRONT_OFFICE_CI_LIGHT_JOBS="" as_job_bg runner-l changes "$STARTED" "$WORK/n-off.log"
OFF_PID=$BG_PID
sleep 2
check "FRONT_OFFICE_CI_LIGHT_JOBS='' makes a listed job wait again" kill -0 "$OFF_PID"
stop_job "$OFF_PID"
as_job runner-a web "$COMPLETED" > /dev/null 2>&1
# The built-in list: each sport's quick-checks job is light (repo matched
# case-insensitively); its web and r jobs are not.
saved_light="$FRONT_OFFICE_CI_LIGHT_JOBS"
unset FRONT_OFFICE_CI_LIGHT_JOBS
reset_all
as_job runner-a web "$STARTED" > /dev/null 2>&1
for repo in kailot-harris/NBA_analytics kailot-harris/nfl_analytics kailot-harris/WNBA_analytics kailot-harris/MLB-Analytics; do
  as_job_repo "$repo" runner-q changes "$STARTED" > /dev/null 2>&1 &
  Q_PID=$!
  wait_exit "$Q_PID" 3
  check "built-in list: $repo:changes skips the lock" test $? -eq 0
  as_job_repo "$repo" runner-q changes "$COMPLETED" > /dev/null 2>&1
done
as_job_repo kailot-harris/NBA_analytics runner-q test-git-noninteractive "$STARTED" > /dev/null 2>&1 &
Q_PID=$!
wait_exit "$Q_PID" 3
check "built-in list: test-git-noninteractive skips the lock" test $? -eq 0
for heavy in web r; do
  as_job_repo kailot-harris/NBA_analytics runner-h "$heavy" "$STARTED" > /dev/null 2>&1 &
  H_PID=$!
  sleep 2
  check "built-in list: NBA '$heavy' is not light and waits" kill -0 "$H_PID"
  stop_job "$H_PID"
done
check "the held lock still belongs to A" test "$(owner_of_lock)" = "$(id_of runner-a web)"
as_job runner-a web "$COMPLETED" > /dev/null 2>&1
export FRONT_OFFICE_CI_LIGHT_JOBS="$saved_light"
reset_all

# ---------------------------------------------------------------------------
echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
