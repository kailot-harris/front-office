# CI runner host lock

Two GitHub Actions runner job hooks that control how many CI jobs run at once
on the self-hosted runner host, across all four sport-repo runner services
(MLB, NBA, NFL, WNBA). By default only **one job runs at a time**. Set
`FRONT_OFFICE_CI_LOCK_MAX_SLOTS` above 1 to let more jobs run side by side
when the host has the memory and CPU for them (see
[Running more than one job at a time](#running-more-than-one-job-at-a-time)).
Workflow `concurrency` groups cannot do this because they do not span
repositories. (Issues #152 and #157, part of the plan in #151.)

| Script | Runner hook | What it does |
| --- | --- | --- |
| `job-started.sh` | `ACTIONS_RUNNER_HOOK_JOB_STARTED` | Enqueues in FIFO order and takes the host-wide lock, waiting until it is free. [Light jobs](#light-jobs-skip-the-lock) skip it. |
| `job-completed.sh` | `ACTIONS_RUNNER_HOOK_JOB_COMPLETED` | Releases the lock, but only if this job owns it. |

> **Never register a self-hosted runner against this repository.** This repo
> is public, so outside pull requests could run code on the host. The scripts
> live here only because this repo holds the shared operations tooling; the
> runners are registered against the sport repos.

## How it works

- The lock is a directory, created with `mkdir` (atomic), at
  `/var/lock/front-office-ci.lock` by default, followed by atomic `write_owner`
  (writes a temporary file and renames it to `owner`, cleaning up the temp file
  on any error so no stray `owner.tmp.*` files remain inside the lock). Using
  `mkdir` rather than `mv temp_dir "$LOCK_DIR"` is deliberate: POSIX `mv`
  nests a directory inside an existing target directory instead of failing
  atomically.
- Inside the lock, an `owner` file records the runner name, repository, run id,
  run attempt, job name, and start time. The owner identity comes from the
  runner-provided environment: `RUNNER_NAME`, `GITHUB_REPOSITORY`,
  `GITHUB_RUN_ID`, `GITHUB_RUN_ATTEMPT` and `GITHUB_JOB`. Unset values fall back
  to placeholders such as `unknown-runner`.
- **FIFO queue (`<lock>.queue`):** On entry (unless this job already holds the
  lock), `job-started.sh` registers a lexicographically sortable ticket in
  `FRONT_OFFICE_CI_LOCK_QUEUE_DIR` (`/var/lock/front-office-ci.lock.queue` by
  default), named `<ns_epoch>-<zero_padded_pid>-<unique>.ticket` (falling back
  to `%s000000000` if `date +%N` is unavailable). Each ticket stores `owner`,
  `created_epoch`, and `heartbeat_epoch`.
  - A `trap` on `EXIT`, `INT`, and `TERM` removes only this job's own ticket on
    exit or cancellation.
  - Every poll iteration refreshes `heartbeat_epoch` and purges stale tickets
    whose heartbeat age reaches `FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS`
    (recovering if a waiting process is killed with `SIGKILL` or a host crash).
  - Only the job holding the oldest live ticket in the queue attempts `mkdir` or
    stale-lock takeover. Because newcomers also enqueue first, a job arriving
    right after a lock release cannot jump ahead of an earlier waiter that is
    still sleeping between poll ticks. Once `mkdir` succeeds, the job deletes
    its ticket immediately.
- If the lock is held (or an earlier ticket is ahead in the queue),
  `job-started.sh` polls (every 10 s by default) and logs who holds the lock,
  how long they have held it, its queue position when waiting behind another
  ticket, and how long this job has waited.
- When it gets the lock it logs the total wait, e.g.
  `[ci-lock] Acquired host CI lock after waiting 412s (6m 52s).` The runner
  shows hook output as its own step in the job log.
- **Stale-lock recovery and post-rename verification invariant:**
  - A labelled lock older than 60 minutes (`FRONT_OFFICE_CI_LOCK_STALE_SECONDS`,
    default `3600` — the longest CI `timeout-minutes`, 45, plus a margin) is
    assumed to belong to a runner that crashed mid-job.
  - **Unlabelled-lock grace period:** if `$LOCK_DIR` exists with no `owner` file
    (for example, a runner crashed between `mkdir` and `write_owner`), its age
    is measured from the lock directory's mtime and treated as stale once it
    reaches `FRONT_OFFICE_CI_LOCK_UNLABELLED_GRACE_SECONDS` (default `60`),
    recovering within a minute rather than waiting 3600 s while still giving a
    live holder plenty of time to finish writing `owner`.
  - **Closing the double-takeover race (`take_over_stale`):** Before moving a
    stale lock aside, the head waiter re-checks `describe_holder` and atomically
    renames `$LOCK_DIR` to `$grave`. Between that pre-check and `mv`, another
    waiter (or recovering process) could finish taking over and create a fresh
    `$LOCK_DIR` under a new owner, causing `mv` to move the *healthy new lock*
    to `$grave`. To make takeover safe, `take_over_stale` **must inspect
    `$grave/owner` immediately after `mv`**: it proceeds with `rm -rf "$grave"`
    only when the owner matches the expected `$holder` (or `[ ! -f "$grave/owner" ]`
    when `$holder` was `"unknown (owner file not written yet)"`). On any mismatch,
    it restores `$grave` back to `$LOCK_DIR` (if `$LOCK_DIR` does not already
    exist), logs a warning, and returns `0` **without** deleting `$grave`.
- `job-completed.sh` removes the lock only when the `owner` file matches the
  current job. If the lock is gone or belongs to another job, it logs that and
  leaves it alone.
- A hook that exits non-zero fails the job, so neither script does that for an
  ordinary wait, an aborted stale takeover, a lock that is already gone, or a
  lock owned by another job. The only non-zero exit is from `job-started.sh`
  when the lock parent directory or queue directory is missing or not writable,
  or when an invalid timing override is supplied.

## Light jobs skip the lock

Jobs that need about a minute should not queue behind 10-17 minute test
suites (front-office#441). A **light job** starts at once: `job-started.sh`
takes no slot and no queue ticket, and leaves a marker file in
`FRONT_OFFICE_CI_LOCK_LIGHT_DIR` (`<lock>.light` by default) naming the job.
`job-completed.sh` finds that marker, removes it and exits **without looking
at any slot**, so a light job can never release a slot. If the marker is
missing (for example the directory was not writable), the completed hook
falls back to its normal rule, which releases only a slot this job owns; a
light job owns none, so it still releases nothing.

**How a job is marked light.** The hook matches `GITHUB_REPOSITORY:GITHUB_JOB`
(the job id, not its display name; case-insensitive) against
`FRONT_OFFICE_CI_LIGHT_JOBS`, a space-separated list. Its default, in
`LIGHT_JOBS_DEFAULT` in `job-started.sh`, is each sport repo's `changes`
("Quick checks": changed areas, fabrication guard, ledger / WPA /
standard-scores checks) and `test-git-noninteractive`. Each sport workflow
also marks those jobs with a job-level `env: FRONT_OFFICE_CI_LIGHT: "1"`, so
the marker is visible where the job is defined. The hook cannot read that
`env:` itself: the runner starts the hook with its own environment plus the
`GITHUB_*` and `RUNNER_*` variables only, not the job's `env:`
(`src/Runner.Worker/JobHookProvider.cs` in `actions/runner` passes an empty
environment). Keep the workflow marker and the hook's list in step: add or
remove a job in both places.

**Which jobs may be light.** Only jobs that finish in about a minute and run
none of these: Playwright, `next build`, `npm ci` of the web app, or the R
pipeline. Those are memory and CPU heavy, and the lock exists to keep them
apart. A light job that grows heavy must come off the list first. The `web`
("Web suite") and `r` ("R pipeline tests") jobs are never light. Setting
`FRONT_OFFICE_CI_LIGHT_JOBS=` (empty) in the runner `.env` turns the bypass
off; every job then takes the lock as before.

## Wiring up the four runner services

Copy the two scripts to a location every runner service account can read and
execute, for example `/opt/actions-runner/hooks/`, and make them executable:

```sh
sudo install -m 0755 job-started.sh job-completed.sh /opt/actions-runner/hooks/
```

When upgrading an existing host after merging hook changes, re-install both
scripts to `/opt/actions-runner/hooks/` and restart all four runner services
while idle (see `docs/ci-runner-host.md` §7).

**Installing the light-job bypass (#441).** It takes effect only once the new
scripts are on the host. While no CI job is running, re-install both scripts
and restart the four runner services:

```sh
sudo install -m 0755 tools/ci-runner/job-started.sh tools/ci-runner/job-completed.sh /opt/actions-runner/hooks/
# then restart each of the four runner services (see docs/ci-runner-host.md §7)
```

No `.env` change is needed; the default list covers the four sport repos.
Install while idle: a job whose started hook ran the old script holds a slot
and needs the completed hook to release it, which the new script still does.
The light-job marker directory (`<lock>.light`) is created on first use in the
lock's parent directory, so the runner accounts need the same write access
there as for the lock itself.

Then add the same two lines to the `.env` file in **each** runner's install
directory (for example `/opt/actions-runner/<runner-dir>/.env`) and restart
that runner service:

```sh
ACTIONS_RUNNER_HOOK_JOB_STARTED=/opt/actions-runner/hooks/job-started.sh
ACTIONS_RUNNER_HOOK_JOB_COMPLETED=/opt/actions-runner/hooks/job-completed.sh
```

All four services must point at the same scripts and use the same lock and
queue paths. The runner service accounts must be able to create and remove
directories and ticket files in both the lock's parent directory (`/var/lock` by
default) and `FRONT_OFFICE_CI_LOCK_QUEUE_DIR` (`/var/lock/front-office-ci.lock.queue`
by default); if they cannot, set `FRONT_OFFICE_CI_LOCK_DIR` (and, if needed,
`FRONT_OFFICE_CI_LOCK_QUEUE_DIR`) to paths they can write.

On many Linux hosts `/var/lock` is a sticky directory (mode `1777`), where only
the account that created an entry can remove it. That is fine if all four
runner services run as the same account. If they run as different accounts,
stale-lock takeover or stale-ticket cleanup of another account's entry will fail
(the hook logs a warning and keeps waiting), so either run them as one account
or point `FRONT_OFFICE_CI_LOCK_DIR` (and `FRONT_OFFICE_CI_LOCK_QUEUE_DIR`) at a
directory owned by a shared group without the sticky bit (for example mode `2770`).

## Environment overrides

Set these in each runner's `.env` file (identically on all four) or in the
environment of the tests:

| Variable | Default | Meaning |
| --- | --- | --- |
| `FRONT_OFFICE_CI_LOCK_DIR` | `/var/lock/front-office-ci.lock` | Lock directory. |
| `FRONT_OFFICE_CI_LOCK_QUEUE_DIR` | `${FRONT_OFFICE_CI_LOCK_DIR}.queue` (`/var/lock/front-office-ci.lock.queue`) | Directory holding FIFO queue tickets. |
| `FRONT_OFFICE_CI_LOCK_POLL_SECONDS` | `10` | Seconds between attempts while waiting. |
| `FRONT_OFFICE_CI_LOCK_STALE_SECONDS` | `3600` | Age after which a labelled lock is treated as stale and taken over. |
| `FRONT_OFFICE_CI_LOCK_UNLABELLED_GRACE_SECONDS` | `60` | Age (by lock directory mtime) after which an unlabelled lock (no `owner` file) is treated as stale. |
| `FRONT_OFFICE_CI_LOCK_TICKET_STALE_SECONDS` | `max(60, POLL_SECONDS * 6)`, clamped `<= STALE_SECONDS` | Heartbeat age after which an inactive waiter's queue ticket is purged (e.g. after `SIGKILL`). |
| `FRONT_OFFICE_CI_LIGHT_JOBS` | `LIGHT_JOBS_DEFAULT` in `job-started.sh` | Space-separated `owner/repo:job_id` entries that skip the lock (see [Light jobs skip the lock](#light-jobs-skip-the-lock)). Empty turns the bypass off. |
| `FRONT_OFFICE_CI_LOCK_LIGHT_DIR` | `${FRONT_OFFICE_CI_LOCK_DIR}.light` | Where light jobs leave the marker the completed hook reads. |
| `FRONT_OFFICE_CI_LOCK_MAX_SLOTS` | `1` | Most jobs at once. `1` behaves exactly like the one-job lock. |
| `FRONT_OFFICE_CI_LOCK_JOB_PEAK_MB` | `4096` | Memory one job may grow to, in MB. |
| `FRONT_OFFICE_CI_LOCK_RESERVE_MB` | `1024` | Memory always left free, in MB. |
| `FRONT_OFFICE_CI_LOCK_RAMP_SECONDS` | `600` | A running job younger than this is counted at its full peak, because it has not grown yet. |
| `FRONT_OFFICE_CI_LOCK_MAX_LOAD_PCT` | `85` | 1-minute load average, as a % of CPUs, above which no extra job starts. `0` turns the CPU check off. |
| `FRONT_OFFICE_CI_LOCK_CPUS` | output of `nproc` | CPU count used for the load check. |
| `FRONT_OFFICE_CI_LOCK_MEMINFO_FILE` / `_LOADAVG_FILE` | `/proc/meminfo` / `/proc/loadavg` | Where memory and load are read. Only the tests change these. |

If any workflow's `timeout-minutes` is raised above 45, raise
`FRONT_OFFICE_CI_LOCK_STALE_SECONDS` so it stays above the longest timeout
plus a margin; otherwise a slow but healthy job could have its lock taken.

## Running more than one job at a time

With `FRONT_OFFICE_CI_LOCK_MAX_SLOTS=N` (N > 1) there are N lock directories:
slot 1 is the lock directory itself and slot k is `<lock>.slotk`. Each has
the same `owner` file (plus a `slot=` line), the same stale-lock takeover and
the same release rule as the one-job lock. The FIFO queue is shared, so jobs
still start in arrival order: only the job at the head of the queue may take
a slot, and a job held back by the checks below blocks the jobs behind it.

The head of the queue takes a free slot when:

1. **No job is running.** The first job always starts, whatever the memory
   or load.
2. Otherwise, **memory:** `MemAvailable` (from `/proc/meminfo`) is at least
   `JOB_PEAK_MB + RESERVE_MB + JOB_PEAK_MB x (running jobs younger than
   RAMP_SECONDS)`. A job that has just started has not used its memory yet,
   so it is counted at its full peak until it is `RAMP_SECONDS` old; after
   that its real use is already in `MemAvailable`. If `/proc/meminfo` cannot
   be read, no second job starts.
3. And **CPU:** the 1-minute load average is no more than `MAX_LOAD_PCT` % of
   the CPU count (skipped when `MAX_LOAD_PCT=0`).

When a job is held back it logs why, e.g.
`Slot 2/3 is free, but holding back (memory: 3900 MB available, need 6144 MB ...)`.

**Limits of the memory check.** It cannot see how much more a running job
will need later. A job older than `RAMP_SECONDS` that still has its biggest
step ahead (for example Playwright at the end of a long `web` job) can push
the host past the estimate. Keep `JOB_PEAK_MB` at or above the largest
measured per-job use, keep a swap file as a safety net, and keep
`RAMP_SECONDS` at least as long as a typical `web` job.

**Suggested settings** from the measurements in
`docs/ci-runner-host.md` (a `web` job's own use is 1.4-2.0 GiB, an `r` job
about 0.6 GiB, with about 1.4 GiB used when idle):

```sh
FRONT_OFFICE_CI_LOCK_MAX_SLOTS=3
FRONT_OFFICE_CI_LOCK_JOB_PEAK_MB=2560
FRONT_OFFICE_CI_LOCK_RESERVE_MB=1024
```

Add them to `.env` in **all four** runner folders, next to the hook lines,
and restart the four services while idle. With the 8 GB WSL cap this lets two
`web` jobs or several `r` jobs run together; a third job waits for memory.
Raising the WSL cap (see `docs/ci-runner-host.md` §2) lets more run.

Changing `MAX_SLOTS` while jobs are running is safe in both directions only
when every runner uses the new value: lower it while idle. The completed hook
releases whichever slot the job owns, whatever `MAX_SLOTS` is.

## Wait time counts against `timeout-minutes`

The job-started hook runs inside the job, so **time spent waiting for the lock
counts against the job's `timeout-minutes`**. A job that waits too long is
cancelled by its own timeout before its steps start.

**Worst case (four queued jobs):** if four jobs are queued at once, the fourth
can wait for three full jobs to finish before its own run starts. With the
45-minute maximum timeout that is up to 3 x 45 = **135 minutes of waiting**,
followed by its own run. FIFO queueing ensures the earliest waiter runs next
rather than being starved by newly arriving jobs. Still, either give
`timeout-minutes` enough headroom to cover the queue (wait plus the job's own
run time), or accept that a job at the back of a full queue may time out and
need a re-run.

## Tests

Plain bash, no `bats` needed. They use a temporary directory and short
intervals, never `/var/lock`, and run under Linux and Git Bash on Windows:

```sh
bash tools/ci-runner/tests/run_tests.sh
```

Covered: a second simulated job waits until the first releases the lock (and
logs its wait time), stale-lock takeover, a fresh lock is not taken over (and
`SIGTERM` removes the stopped waiter's ticket), the completed hook leaves
another job's lock alone, the completed hook with no lock, fallback identity
when runner variables are unset, strict FIFO queueing across multiple waiters
(including preventing newcomers from jumping ahead while an earlier waiter
sleeps), stale-ticket eviction after `SIGKILL` past `TICKET_STALE_SECONDS`
(plus default threshold scaling/clamping), unlabelled lock recovery within
`UNLABELLED_GRACE_SECONDS` (plus `write_owner` temp-file cleanup on error), and
double-takeover post-rename owner mismatch detection and lock restoration,
multi-slot admission, and light jobs (tests 17-19: a light job takes no slot
and does not wait; a light job's completion cannot release a slot held by
another job, with or without its marker; normal jobs, unlisted repos and an
empty list behave as before; the built-in list covers each sport's quick
checks but not `web` or `r`). Every
hook call that should succeed is checked for exit status 0.
