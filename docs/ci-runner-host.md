# CI runner host runbook

How to build, run and maintain the self-hosted GitHub Actions runner host for
the four private sport repos (MLB-Analytics, NBA_analytics, NFL_analytics,
WNBA_analytics). Part of the plan in #151; host setup is #153, the job lock
is #152, cutover and measurements are #154.

> **Rule: never register a self-hosted runner on this repository.**
> front-office is public, so a pull request from anyone could run code on the
> host. Runners are registered only on the four private sport repos. This
> repo holds the runbook and the lock hooks because it holds the shared
> operations tooling, nothing more.

Placeholders used below: `<user>` is the Linux user that owns the runners,
`<host>` is a short name for the machine, `<sport>` is one of `mlb`, `nba`,
`nfl`, `wnba`. Do not commit real machine names, user names, IP addresses or
registration tokens to this file.

## Overview

- A Windows desktop that is almost always on runs Ubuntu under WSL2, capped
  at 10 GB of memory.
- Inside Ubuntu, eight runner services run as `<user>`: one per sport repo,
  because a personal account cannot share one runner between repositories,
  plus a second one for each sport (see §6).
- Job hooks from `tools/ci-runner/` allow one CI job at a time across all
  runners, or more when `FRONT_OFFICE_CI_LOCK_MAX_SLOTS` is set and
  memory and CPU allow (see §7).
- Each sport repo picks its runner from the repository variable `CI_RUNNER`.
  Set to `self-hosted`, CI runs here; cleared, CI runs on GitHub-hosted
  runners.

| Item | Location |
| --- | --- |
| Runner installs | `~/runners/<sport>/actions-runner/` (second runner: `<sport>-2`) |
| Deployment clone of this repo (stays on `main`) | `~/runners/front-office/` |
| Installed lock hooks | `/opt/actions-runner/hooks/` |
| Lock directory (exists only while a job runs) | `/var/lock/front-office-ci.lock` |
| Lock queue directory (tickets while jobs wait) | `/var/lock/front-office-ci.lock.queue` |
| Runner logs | `~/runners/<sport>/actions-runner/_diag/` |
| Memory cap | `%UserProfile%\.wslconfig` on Windows |

## 1. WSL2 and Ubuntu

From an administrator PowerShell:

```powershell
wsl --install -d Ubuntu
```

Reboot, open Ubuntu, and create the Linux user (`<user>`).

## 2. Memory cap

Create `.wslconfig` in the Windows user profile folder:

```ini
[wsl2]
memory=10GB
swap=4GB
```

Then run `wsl --shutdown` from PowerShell and reopen Ubuntu. Check:

```sh
free -h
```

`Mem: total` should show about 9.7Gi and `Swap: total` 4.0Gi.

This host has 15.9 GB of memory and 8 CPUs. Windows needs about 6 GB for the
native R pipelines, so 10 GB is the most to give WSL2 here; a higher cap would
squeeze Windows.

**Raising the cap for more parallel jobs.** WSL2's default is half the
Windows machine's memory; `memory=` sets it explicitly. Leave Windows at least
6-8 GB. Check the machine's total first, in PowerShell:

```powershell
[math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1GB,1)
```

For example, on a 32 GB machine:

```ini
[wsl2]
memory=16GB
processors=8
swap=8GB
```

`processors=` is optional (default: all logical CPUs). `wsl --shutdown`
stops all runner services and cancels any running job, so do it only
when no job is running or queued (`ls /var/lock/front-office-ci.lock*` shows
nothing). Afterwards check `free -h`, then check that all services are
back (§8 starts WSL again at boot; after a manual shutdown, open Ubuntu or run
the keep-alive task). Then set `FRONT_OFFICE_CI_LOCK_MAX_SLOTS` and
`FRONT_OFFICE_CI_LOCK_JOB_PEAK_MB` in §7 to match: roughly
`(memory - 1.4 GB idle - 1 GB reserve) / 2.5 GB` `web` jobs fit at once.

## 3. systemd

The runners are installed as systemd services, so systemd must be on.
`/etc/wsl.conf` should contain:

```ini
[boot]
systemd=true
```

This is the default on current Ubuntu images. Check with `ps -p 1 -o comm=`,
which should print `systemd`. If you edit the file, run `wsl --shutdown` and
reopen.

## 4. One-time packages

Install these once, so CI steps do not have to install them on every run:

```sh
sudo apt-get update
sudo apt-get install -y build-essential git curl r-base libmagick++-dev
# Node.js: install the version the sport repos' CI uses.
npx playwright install-deps chromium   # NFL and NBA browser tests
```

`libmagick++-dev` is needed by the NBA R tests. Add other R system libraries
here if an R job fails on a missing header.

### Waiting for the apt lock

With two runners per repo and three lock slots (§7), two `web` jobs can run
`npx playwright install --with-deps chromium` at the same moment. Both call
`apt-get`, and the second one used to fail at once with `Could not get lock
/var/lib/dpkg/lock-frontend`. To make apt wait for the lock instead, create
`/etc/apt/apt.conf.d/90-ci-lock-wait` as root, containing exactly:

```
DPkg::Lock::Timeout "300";
```

Check with `apt-config dump | grep -i Lock::Timeout`, which should print
`DPkg::Lock::Timeout "300";`. apt reads the file on every call, so no runner
restart is needed.

## 5. sudo decision

Some CI steps call `sudo` (`apt-get install`, `playwright install
--with-deps`). Either the runner user can run `sudo` without a password, or
`sudo` stays locked and those steps skip when the package is already present.

The choice made for this host, and how it is configured, is recorded in the
owner's private host notes, not in this public repository. If it changes,
update those notes and, where needed, the `sudo` steps in each sport repo's CI.

## 6. Register the four runners

Repeat for each sport repo:

1. In the sport repo on GitHub: Settings → Actions → Runners → New
   self-hosted runner → Linux, x64. Keep the page open for the token.
2. In Ubuntu, download and unpack the runner into its own folder, using the
   download commands from that page:

   ```sh
   mkdir -p ~/runners/<sport>/actions-runner && cd ~/runners/<sport>/actions-runner
   # curl -o actions-runner-linux-x64-<version>.tar.gz -L <url from the page>
   tar xzf ./actions-runner-linux-x64-<version>.tar.gz
   ```

3. Configure it with the one-time token from the page. Name it
   `<host>-<sport>` and keep the default `self-hosted` label:

   ```sh
   ./config.sh --url https://github.com/kailot-harris/<SportRepo> \
     --token <token> --name <host>-<sport> --unattended
   ```

4. Install and start it as a service:

   ```sh
   sudo ./svc.sh install <user>
   sudo ./svc.sh start
   ```

Registration tokens expire after about an hour and are single use, so there is
nothing to store. The runner should show as **Idle** in the repo's runner list.

### Adding a second runner to a repo

A runner runs one job at a time, so one pull request's jobs run in series even
when the lock has free slots (§7). A second runner in the same repo lets those
jobs, or two pull requests, share the free slots. All four sports have a
second runner, eight in total. The lock still caps the whole host at 3 jobs
at once, so extra runners cannot overload it.

Do this while CI is idle. Each runner keeps its own `_work` folder, about
3-5 GB.

1. Follow steps 1-3 above with the folder `~/runners/<sport>-2/actions-runner`
   and the name `<host>-<sport>-2`. Use the same `<user>` and the default
   labels, so `CI_RUNNER=self-hosted` matches and the lock paths work.
2. Before starting the service, copy the hook and slot settings (§7) and the
   saved `PATH` from the first runner. `config.sh` saves the `PATH` of the
   shell it ran in, which can differ from the first runner's:

   ```sh
   grep -E '^(ACTIONS_RUNNER_HOOK_|FRONT_OFFICE_CI_LOCK_)' \
     ~/runners/<sport>/actions-runner/.env >> ~/runners/<sport>-2/actions-runner/.env
   cp ~/runners/<sport>/actions-runner/.path ~/runners/<sport>-2/actions-runner/.path
   ```

3. Install and start the service (step 4 above), then add `<sport>-2` to the
   restart loops in §7 and [Everyday commands](#everyday-commands).

To check, re-run one pull request's CI: two of its jobs should be in progress
at the same time on different runners, and the second job's `[ci-lock]` step
should report slot 2. Not yet proven on this host (2026-12-12): no browser job
has run on the second WNBA runner, and R tests have not run on either new
runner (second MLB, second WNBA). If the log often says a free slot is being held back for
memory, the extra runner adds nothing; raise the memory cap (§2) or remove it.

## 7. Job lock hooks

The hooks in `tools/ci-runner/` (see its README) let only one job run at a
time across all runners by default ([light jobs](#light-jobs-skip-the-lock)
skip the lock), using FIFO queueing
(`/var/lock/front-office-ci.lock.queue` by default, with heartbeat-based stale
ticket eviction), a short grace timeout for unlabelled locks
(`FRONT_OFFICE_CI_LOCK_UNLABELLED_GRACE_SECONDS`, default `60` s), and
post-rename owner verification inside `take_over_stale` so concurrent stale
takeovers cannot delete a freshly acquired lock. Run their tests on the host,
then install them from the deployment clone:

```sh
git clone https://github.com/kailot-harris/front-office.git ~/runners/front-office
bash ~/runners/front-office/tools/ci-runner/tests/run_tests.sh   # must end "failed: 0"
sudo install -d /opt/actions-runner/hooks
sudo install -m 0755 \
  ~/runners/front-office/tools/ci-runner/job-started.sh \
  ~/runners/front-office/tools/ci-runner/job-completed.sh \
  /opt/actions-runner/hooks/
```

Add these two lines to `.env` in every runner folder:

```sh
ACTIONS_RUNNER_HOOK_JOB_STARTED=/opt/actions-runner/hooks/job-started.sh
ACTIONS_RUNNER_HOOK_JOB_COMPLETED=/opt/actions-runner/hooks/job-completed.sh
```

To let more than one job run at once, also add the slot settings from
`tools/ci-runner/README.md` ("Running more than one job at a time") to the
same `.env` files, for example:

```sh
FRONT_OFFICE_CI_LOCK_MAX_SLOTS=3
FRONT_OFFICE_CI_LOCK_JOB_PEAK_MB=2560
```

Restart the services (see [Everyday commands](#everyday-commands)). They
all run as `<user>`, so the default lock and queue paths under `/var/lock`
work, stale-lock takeover works, and stale-ticket cleanup works.

The next job on any runner should show a `[ci-lock]` hook step in its log.

**Updating the hooks:** pulling `main` in `~/runners/front-office` does not
change the installed copies under `/opt/actions-runner/hooks/`. After any hook
change is merged, pull `main`, run the test suite, re-install both scripts to
`/opt/actions-runner/hooks/`, verify the installed copies match with `cmp`, and
restart all runner services:

```sh
git -C ~/runners/front-office pull
bash ~/runners/front-office/tools/ci-runner/tests/run_tests.sh   # must end "failed: 0"
sudo install -m 0755 \
  ~/runners/front-office/tools/ci-runner/job-started.sh \
  ~/runners/front-office/tools/ci-runner/job-completed.sh \
  /opt/actions-runner/hooks/
cmp ~/runners/front-office/tools/ci-runner/job-started.sh /opt/actions-runner/hooks/job-started.sh
cmp ~/runners/front-office/tools/ci-runner/job-completed.sh /opt/actions-runner/hooks/job-completed.sh
for s in mlb mlb-2 nba nba-2 nfl nfl-2 wnba wnba-2; do
  sudo systemctl restart "$(cat ~/runners/$s/actions-runner/.service)"
done
```

Do it while the runners are idle. Keep the deployment clone on `main`; do
feature work in a separate worktree or clone.

Time spent waiting for the lock counts against each job's `timeout-minutes`.
The FIFO queue, environment overrides, unlabelled grace period, post-rename
takeover invariant, worst-case wait, and stale-lock timeouts are explained in
`tools/ci-runner/README.md`.

### Light jobs skip the lock

Jobs that need about a minute start at once instead of waiting behind the long
test suites (front-office#441). The hooks give them no lock slot and no queue
ticket. In each sport repo these are the `changes` job ("Quick checks") and
`test-git-noninteractive`. The `web` and `r` jobs always take a slot.

The list is built into `job-started.sh` (`LIGHT_JOBS_DEFAULT`), so no `.env`
change is needed. `FRONT_OFFICE_CI_LIGHT_JOBS` overrides it, and setting it to
empty turns the bypass off. The README section "Light jobs skip the lock" says
which jobs may be light and how to add or remove one.

To check that it is working, open the log of a "Quick checks" job:

- Working: `[ci-lock] Light job '<owner>/<repo>:changes' (front-office#441):
  not taking the host CI lock; starting now`.
- Not working: `Requesting host CI lock`. The usual cause is old scripts in
  `/opt/actions-runner/hooks/`; follow "Updating the hooks" above.

The bypass was merged before it was installed on the host. It took effect
there on 2026-12-30, when both scripts were re-installed and all eight runners
restarted.

Why it exists: on 2026-12-08, when every job took a slot, an MLB `changes` job
of about 10 s held its runner for about 16 minutes while it waited, and a WNBA
`fabrication-guard` job for about 17 minutes. Comments in the sport repos'
`ci.yml` cite this section by its old title, "Tiny jobs wait on the lock too".

## 8. Start with the machine

WSL2 does not start at boot, and it stops a distribution that has nothing
attached to it. A Task Scheduler entry starts Ubuntu at boot and keeps it
running.

The task must run as the Windows account that owns the Ubuntu distribution:
the account whose normal (non-administrator) PowerShell lists Ubuntu in
`wsl -l -v`. An administrator PowerShell may be running as a *different*
account (for example when the elevation prompt asks for another account's
password), so name the owner explicitly rather than using `$env:USERNAME`.

A task that runs while nobody is logged on uses a batch logon, which needs the
**Log on as a batch job** right (`SeBatchLogonRight`). Windows gives it to
administrators but not to standard users, and registering the task does not
grant it. Without it the task fails at boot with Task Scheduler events 101 and
104 and error `0x80070569` ("The user has not been granted the requested logon
type"). If the owning account is a standard user, grant the right first, from
an administrator PowerShell (`secpol.msc` → Local Policies → User Rights
Assignment does the same on editions that have it):

```powershell
$owner = "$env:COMPUTERNAME\<wsl-owner>"
$sid = (New-Object System.Security.Principal.NTAccount($owner)).Translate([System.Security.Principal.SecurityIdentifier]).Value
$inf = "$env:TEMP\batch-right.inf"; $db = "$env:TEMP\batch-right.sdb"
secedit /export /cfg $inf /areas USER_RIGHTS | Out-Null
$lines = [string[]](Get-Content $inf)
$i = [array]::FindIndex($lines, [Predicate[string]]{ param($l) $l -like 'SeBatchLogonRight*' })
if ($i -ge 0) { if ($lines[$i] -notlike "*$sid*") { $lines[$i] += ",*$sid" } }
else { $j = [array]::IndexOf($lines, '[Privilege Rights]'); $lines = $lines[0..$j] + "SeBatchLogonRight = *$sid" + $lines[($j+1)..($lines.Count-1)] }
$lines | Set-Content $inf -Encoding Unicode
secedit /configure /db $db /cfg $inf /areas USER_RIGHTS
Remove-Item $inf, $db
```

Check: `secedit /export /cfg $env:TEMP\r.inf /areas USER_RIGHTS; Select-String SeBatchLogonRight $env:TEMP\r.inf`
should list the account's SID (`*S-1-5-21-…`).

Turn on Task Scheduler history so a failed boot run can be diagnosed later:
`wevtutil sl Microsoft-Windows-TaskScheduler/Operational /e:true`.

From an administrator PowerShell, create the task **WSL Ubuntu keep-alive**,
replacing `<wsl-owner>` with that account's user name:

```powershell
Unregister-ScheduledTask -TaskName "WSL Ubuntu keep-alive" -Confirm:$false -ErrorAction SilentlyContinue
$cred = Get-Credential -UserName "$env:COMPUTERNAME\<wsl-owner>" -Message "Windows password of the account that owns the WSL distribution"
$action = New-ScheduledTaskAction -Execute "$env:WINDIR\System32\wsl.exe" -Argument '-d Ubuntu --exec /bin/sh -c "exec sleep infinity"'
$trigger = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName "WSL Ubuntu keep-alive" -Action $action -Trigger $trigger -Settings $settings -User $cred.UserName -Password $cred.GetNetworkCredential().Password
```

The WSL distribution belongs to one Windows user, so the task runs as that
user, and stores that user's password so it can run before anyone logs in.
With a Microsoft account, enter the account password, not the PIN. If the
distribution has a different name, change `-d Ubuntu` (`wsl -l -v` lists
names). If the Windows password changes, re-run the script to update the
stored one, or the task fails at the next boot.

The task stores a password, so only an administrator can read it; check it
from an administrator PowerShell, not from inside Ubuntu.

### How to check

1. **Manual run.** `wsl` commands act on the account that runs them, so run
   `wsl` in a normal PowerShell of the owning account, and `schtasks` in an
   administrator PowerShell:

   ```powershell
   wsl --shutdown                                # owner's normal PowerShell
   schtasks /run /tn "WSL Ubuntu keep-alive"     # administrator PowerShell
   wsl -l -v                                     # owner's normal PowerShell
   ```

   Ubuntu should show **Running**, and still show it two minutes later. The
   task's Last Run Result in Task Scheduler should be "The task is currently
   running" (0x41301).
2. **Closing a terminal.** Open and close an Ubuntu window. All runners
   stay **Idle** on GitHub.
3. **Cold reboot, no login.** Reboot and leave the machine at the login
   screen. From another device, open each sport repo's Settings → Actions →
   Runners. All runners should show **Idle** within about 5 minutes, and
   still be Idle 15 minutes later.
4. **Started at boot, not at login.** After logging in, compare
   `(Get-CimInstance Win32_OperatingSystem).LastBootUpTime` in PowerShell with
   `uptime -s` in Ubuntu. Ubuntu's start time should be within a minute or two
   of the Windows boot, well before the login.

If the runners are **Offline** after the reboot, check the task's History tab.
The usual causes are a wrong or outdated stored password, or the task running
as a different Windows user from the one that owns the distribution.

Windows Update restarts are ordinary reboots with nobody logged in; after the
first one, confirm the runners came back to Idle.

## 9. Power settings

Turn off sleep and hibernation on the Windows host so queued jobs can run.
From an administrator PowerShell:

```powershell
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /hibernate off
```

Turning the display off is fine. `powercfg /hibernate off` also turns off Fast
Startup, so a shutdown fully stops Windows and the next start runs the
at-startup task normally.

### How to check

1. **Settings.** `powercfg /a` should say "Hibernation has not been enabled",
   and `powercfg /query SCHEME_CURRENT SUB_SLEEP STANDBYIDLE` should show
   `Current AC Power Setting Index: 0x00000000` (never).
2. **No sleep overnight.** Leave the machine idle overnight, then:

   ```powershell
   Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-Kernel-Power'; Id=42; StartTime=(Get-Date).AddDays(-1)} -ErrorAction SilentlyContinue
   ```

   No output means the machine did not sleep (event 42 is logged on every
   sleep). The runners should still be Idle on GitHub.

## Everyday commands

Run from the runner's folder, `~/runners/<sport>/actions-runner`:

```sh
sudo ./svc.sh status
sudo ./svc.sh stop
sudo ./svc.sh start
```

Each runner folder has a `.service` file holding its systemd unit name, so all
eight can be handled at once:

```sh
for s in mlb mlb-2 nba nba-2 nfl nfl-2 wnba wnba-2; do
  sudo systemctl restart "$(cat ~/runners/$s/actions-runner/.service)"
done
```

Is a job running right now? `pgrep -f Runner.Worker` lists running jobs; `ls
/var/lock/front-office-ci.lock` exists only while a job holds the lock, and
its `owner` file says which job.

## Updating the runner software

Runners update themselves by default when GitHub releases a new version. No
regular action is needed.

If a runner shows **Offline** after an update:

1. Check the service: `sudo ./svc.sh status` in that runner's folder.
2. If it is stopped, `sudo ./svc.sh start`.
3. If it will not stay up, read the newest `Runner_*.log` in `_diag/`. As a
   last resort, remove the runner (below) and register it again with the
   current release.

## Removing a runner

1. In the sport repo: Settings → Actions → Runners → the runner → Remove.
   Copy the removal command's token.
2. In the runner's folder:

   ```sh
   sudo ./svc.sh stop
   sudo ./svc.sh uninstall
   ./config.sh remove --token <removal token>
   ```

3. Delete the folder if it will not be reused.

## Pausing CI

To stop new CI jobs on the host (for example during host maintenance), disable
only the `ci.yml` workflow in the four sport repos:

```sh
for r in MLB-Analytics NBA_analytics NFL_analytics WNBA_analytics; do
  gh workflow disable ci.yml -R kailot-harris/$r
done
```

Never disable the refresh, archive, game-end, sync or deploy workflows to pause
CI: they keep the published data and site current and have nothing to do with
the host's CI load. Do not disable workflows in bulk or for a whole account.

Check during a pause: in each sport repo,
`gh workflow list --all -R kailot-harris/<repo>` should show only CI as
`disabled_manually`; every other workflow should be `active`.

To end the pause:

```sh
for r in MLB-Analytics NBA_analytics NFL_analytics WNBA_analytics; do
  gh workflow enable ci.yml -R kailot-harris/$r
done
```

Pushes made during the pause get no CI run. Re-run them, or push again, after
re-enabling.

## Fallback to hosted runners

If the host is off or broken, clear the `CI_RUNNER` repository variable in the
affected sport repo (Settings → Secrets and variables → Actions → Variables).
CI goes back to GitHub-hosted runners on the next run, which bills Actions
minutes (blocked while the private-repo billing limit is active; see
`kailot-harris/NFL_analytics#95`). Set `CI_RUNNER` back to `self-hosted` when
the host is healthy.

Jobs queued while the host is off wait up to about 24 hours, then fail. Once
the host is back (or after clearing `CI_RUNNER`), re-run failed or cancelled
jobs with:

```sh
gh run rerun <run-id> -R kailot-harris/<SportRepo> --failed
```

### Host VPN note

A VPN running on the Windows host disconnects all four WSL2 self-hosted
runners from GitHub Actions at once (observed on 2026-11-30, ~18:25Z–18:41Z).
If all four runners go **Offline** together while the host is powered on, check
for an active VPN on the host, disconnect it, restart the four runner services
if needed, and re-run interrupted jobs with `gh run rerun <run-id> --failed`.

## Game-end watch timer

front-office#349. A systemd timer on this host dispatches front-office's
`game-end-watch.yml` every 15 minutes, **17:00-11:59 UTC** (1 pm-8 am ET),
and alerts a desktop-only Discord webhook when the dispatch fails or the
watch has not succeeded recently. GitHub's own `*/15` schedule on the workflow
stays as a backup; GitHub often starts scheduled runs late or skips them.

It only dispatches a workflow that runs on GitHub-hosted runners. Never
register a runner against front-office.

Files, in `ops/game-end-timer/`:

| File | Installed to |
|---|---|
| `heartbeat.sh` (dispatch, then heartbeat) | `/usr/local/lib/fo-game-end-timer/heartbeat.sh` |
| `fo-game-end-timer.service` (oneshot, runs as the CI user) | `/etc/systemd/system/` |
| `fo-game-end-timer.timer` (`OnCalendar=*-*-* 00..11,17..23:00/15:00 UTC`) | `/etc/systemd/system/` |
| `install.sh` | not installed; run once from a checkout |

The calendar is in UTC, so daylight saving time does not move it.
`Persistent=false`: a tick missed while the machine was off is not run late.

### What each tick does

1. Outside 17:00-11:59 UTC: exit, send nothing.
2. `gh workflow run game-end-watch.yml -R kailot-harris/front-office`. The
   watcher decides whether there is work; a tick with no due games finishes in
   about 20 s and deploys nothing.
3. If the dispatch worked, look up the newest **successful** Game-end watch
   run of any event type. Older than 2 hours (or none) is a failure.
4. Alert once per failure kind per 2 hours. When a later tick is clean, send
   one "recovered" message naming the kinds that cleared.

Failure kinds: `dispatch-auth` (401), `dispatch-forbidden` (403),
`dispatch-workflow-disabled`, `dispatch-not-found`, `dispatch-network`,
`gh-logged-out` (no token, or gh asks for a login), `dispatch-failed` (other),
the same set prefixed `run-list-` when the run lookup fails, and
`no-successful-run-2h`. A message holds only the time, the kind and a link
(the workflow page, or the last successful run). It never includes the token
or gh's error text; that goes to the journal.

Alert state lives in `~/.local/state/fo-game-end-timer/` (one `active-<kind>`
file per open failure, holding the time of its last alert). If Discord itself
is down, the kind stays open and the alert goes out on the next tick that can
reach Discord.

### Token and webhook (the owner creates both)

- **Token:** a fine-grained personal access token for
  **kailot-harris/front-office only**, with **Actions: read and write** and no
  other permission. Do not reuse `SUBTREE_TOKEN`.
- **Webhook:** a new Discord webhook used only by this desktop. Do not reuse or
  copy the laptop's publish webhook, so either can be revoked alone.

As the CI user:

```sh
mkdir -p ~/.config/fo-game-end-timer
install -m 600 /dev/null ~/.config/fo-game-end-timer/env
nano ~/.config/fo-game-end-timer/env
```

```sh
GH_TOKEN=github_pat_...
DISCORD_WEBHOOK_URL=https://discord.com/api/webhooks/...
```

The script refuses to run (exit 2, nothing dispatched) if the file is missing
or its mode is not 600 or 400. Keep the file out of every git checkout.

### Install and enable

From a checkout of this repo on the host:

```sh
sudo ops/game-end-timer/install.sh "$USER"   # copies files, daemon-reload, does not enable
/usr/local/lib/fo-game-end-timer/heartbeat.sh --test-alert   # one Discord message
sudo systemctl start fo-game-end-timer.service                 # one tick now (inside the window)
journalctl -u fo-game-end-timer -n 20
sudo systemctl enable --now fo-game-end-timer.timer
systemctl list-timers fo-game-end-timer.timer
```

`install.sh` runs `systemd-analyze verify` on both units and prints the next
four tick times. Re-run it after changing any file in `ops/game-end-timer/`.

### How to check

- `systemctl list-timers fo-game-end-timer.timer` shows the next tick.
- `journalctl -u fo-game-end-timer --since today` shows each tick: "dispatched
  game-end-watch.yml", then "last successful run Ns ago".
- `gh run list -R kailot-harris/front-office --workflow game-end-watch.yml --event workflow_dispatch`
  shows a run about every 15 minutes inside the window.
- Test the alert path end to end: revoke the token (or put a wrong one in the
  env file). The next tick sends exactly one `dispatch-auth` alert and later
  ticks stay quiet. Restore the token: the next tick sends one "recovered".
- Tests (no GitHub or Discord calls): `bash ops/game-end-timer/tests/run_tests.sh`.

### Pause, rotate, remove

- **Pause:** `sudo systemctl stop fo-game-end-timer.timer` (until the next
  boot), or `sudo systemctl disable --now fo-game-end-timer.timer` (until
  re-enabled). GitHub's schedule keeps the watch running meanwhile. Never
  disable the `game-end-watch.yml` workflow to pause the timer.
- **Rotate the token:** create the new token, replace `GH_TOKEN` in the env
  file, then `sudo systemctl start fo-game-end-timer.service` and check the
  journal. Revoke the old token afterwards. No restart is needed: each tick
  reads the file.
- **Remove:** `sudo systemctl disable --now fo-game-end-timer.timer`, then
  delete the two units and `/usr/local/lib/fo-game-end-timer/`, and run
  `sudo systemctl daemon-reload`.

### Expected behaviour that is not a failure

- **Overlapping ticks.** The workflow's `concurrency: game-end-watch`
  (`cancel-in-progress: false`) queues one run and drops extras, so the timer
  and GitHub's schedule can both fire safely.
- **A tick during the deploy gap** sees the live digest still pending and asks
  for another refresh. No change means no commit.
- **Staggered finals** cancel earlier deploys; "cancelled" is not a failure and
  never triggers an alert by itself: only 2 hours with no successful run does.
- **Overtime** triggers an early refresh and then a later one.
- **Postponed games** stop being retried 6 hours after their expected end
  (`RETRY_CAP_MS` in `tools/game_end_watch.mjs`).
- **Off-season** ticks do nothing and still succeed.
- **MLB** is not watched by `game_end_watch.mjs`; it needs its own design
  before its season.

## Measurements

Measured from green `main` CI runs on `self-hosted` (and the 2026-11-15
NBA/NFL overlap run below). `web` / `r` times are wall-clock job durations from
GitHub Actions; MLB and WNBA peak memory still require sampling on the runner
host.

| Repo | `web` time | `r` time | Peak memory, `web` / `r` |
| --- | --- | --- | --- |
| MLB | 4m 13s | 2m 36s | pending host measurement |
| WNBA | 11m 53s | 8m 05s | pending host measurement |
| NBA | 12m 43s (3m 12s lock-held) | 3m 19s (45s lock-held) | 2.8 GiB / 2.0 GiB |
| NFL | 14m 39s (5m 17s lock-held) | 2m 42s (15s lock-held) | 3.4 GiB / 1.9 GiB |

How the NBA and NFL rows were measured (2026-11-15, manual CI runs on `main`,
both repos started at the same moment):

- `free -m` sampled every 2 s, together with the owner of the job lock, so
  each sample belongs to the job holding the lock.
- **Peak memory** is Ubuntu's total `used` memory while that job held the
  lock. It includes about 1.4 GiB used with the runners idle, so the job's own
  share is roughly 1.4–2.0 GiB for `web` and about 0.6 GiB for `r`.
- No swap was used. The highest `used` memory was 3.4 GiB, during the NFL
  `web` job, well under the 8 GB cap and the 6 GB per-job threshold in #154.
  `available` memory never dropped below 4.4 GiB.
- **Times** are how long each job held the lock (to within the 2 s sampling).
  GitHub's job duration is longer for a job that waited, because the wait for
  the lock is counted inside the job.

Overlap: with both repos started together, the four jobs ran one at a time in
lock order (NFL `r`, NBA `r`, NFL `web`, NBA `web`). NBA `web` waited about
5.5 minutes for the lock, and both runs passed.
