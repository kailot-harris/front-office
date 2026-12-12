# HP-laptop nightly backup (front-office#399)

`hp_backup.mjs` backs up front-office work that exists only on HP-laptop:

1. **Git work** in all five repos (primary checkouts and every worktree) goes to
   each repo's own `origin`, under `refs/backup/hp-laptop/*`:
   - `branches/<branch>`: local branches with commits that no remote branch,
     tag or PR head contains
   - `stash/<commit>-<slug>`: every stash entry, named by the first 12 characters of
     its commit so the name doesn't change when newer stashes push it down the list
   - `wip/<worktree>`: uncommitted changes in each worktree, including
     untracked files up to 5 MB. Bigger untracked files are left out and listed
     in the report.
2. **Data outside git:** the files listed in each repo's `backup-manifest.txt`
   are copied to Google Drive with `rclone copy --backup-dir <dated folder>`.
   Dated version folders older than 30 days are pruned.
3. **Report:** a markdown file per night in `report_dir`, by default
   `front-office/backup-reports/hp-backup-<date>.md`. A dry run writes
   `-dryrun.md`.

## Safety

- It only reads local state. Every git call goes through an allow-list and
  uses `--no-optional-locks`. Snapshots use `git stash create` and
  `update-index`/`write-tree` on a temporary copy of the index. It never runs
  `checkout`, `reset`, `clean`, `add`, `stash push`, `commit` or `fetch`. The
  worktrees, the index files and the stash list stay byte-for-byte the same.
  The snapshots do add unreferenced commit and blob objects to `.git/objects`,
  which `git gc` removes later.
- It writes only `refs/backup/hp-laptop/*`. It pushes with `--atomic` and
  per-refspec force (`+<sha>:refs/backup/hp-laptop/...`). Any other refspec
  throws before git runs.
- Pruning deletes a backup ref only when it is under that prefix and either its
  commit is reachable from a remote branch, tag or PR head, or the same commit
  is being backed up under a new name. Backup refs with no local source left
  (for example, a dropped stash) are kept and listed in the report.
- It fails closed per repo. Any error in a repo means nothing is pushed for
  that repo, and the report says why. The other repos carry on.
- It refuses to start between 08:45 and 10:30 local (slot A), or while any task
  in `refresh_tasks` is running. If that check itself fails, it refuses too.
- It never creates rclone config or tokens. It runs only `rclone version`,
  `listremotes`, `copy`, `lsf`, and `purge` on dated version folders. If rclone
  is missing or the remote isn't configured, the sync is skipped and the report
  says so.
- No workflow fires on these refs. Every workflow `on.push` in the five repos
  is limited to `branches: [main]`, and the rest use `pull_request`,
  `schedule` or `workflow_dispatch`. Re-check this if a workflow gains a bare
  `push:` or a `create:` trigger.

## Run it by hand

```powershell
# Dry run (the default). Lists everything it would push and changes nothing.
node tools\hp_backup\hp_backup.mjs

# One repo, report somewhere else
node tools\hp_backup\hp_backup.mjs --repo NFL_analytics --report-dir $env:TEMP\hpb

# Real run: push backup refs, prune, copy to Drive
node tools\hp_backup\hp_backup.mjs --push
```

Other flags: `--config <file>` (default `config.example.json`, or
`FO_HP_BACKUP_CONFIG`), `--skip-drive`, `--drive-remote <name>`,
`--drive-folder <path>`, `--json`.

Exit codes:

| Code | Meaning |
|---|---|
| 0 | ok |
| 1 | a repo or the Drive sync failed (see the report) |
| 2 | refused to start |
| 3 | bad arguments or config |

## Drive setup (owner only)

Install rclone and run `rclone config` yourself to add a Google Drive remote.
The name must match `drive.remote` in the config (default `gdrive`). Files go
to `<remote>:<folder>/<repo>/current`, and replaced or changed versions go to
`<remote>:<folder>/<repo>/versions/<YYYY-MM-DD>`.

## Schedule it

`register_backup_task.ps1` registers the task **Front Office HP Backup**,
which runs daily at **03:15 local**, logged on (Interactive), with
StartWhenAvailable.

```powershell
powershell -NoProfile -File tools\hp_backup\register_backup_task.ps1 -DryRun   # show, apply nothing
powershell -NoProfile -File tools\hp_backup\register_backup_task.ps1           # nightly DRY RUN (report only)
powershell -NoProfile -File tools\hp_backup\register_backup_task.ps1 -Push     # nightly real backups (--push)
powershell -NoProfile -File tools\hp_backup\register_backup_task.ps1 -Unregister
```

Start without `-Push`. Read a few nightly reports, then register again with
`-Push`.

## Orphaned backups

A backup ref whose local source is gone (a dropped stash, a cleaned-up
worktree, a deleted branch) and whose content is not on any remote branch,
tag or PR is an **orphan**. It is kept for `orphan_expire_days` (default 90)
from the first night it was seen orphaned, then pruned. The report lists each
orphan with its days left, in bold in the last 14 days. The dates live in
`backup-reports/hp-backup-state.json` and only advance on `--push` runs, so a
lost state file restarts every clock rather than deleting anything early.

## Never synced to Drive

`.subagent-runs/` (subagent logs may hold sensitive output), `.Renviron` and
`.env*` files are never copied to Drive, even if a manifest lists them or a
folder that contains them (owner decision 2026-12-10).

## Left out of WIP snapshots

Untracked files matching `wip_exclude` are not snapshotted; the report notes
how many were left out per worktree. The example config excludes
`**/node_modules/**` and copied web apps under `tmp/*-web/**` (rebuildable
from git). Small scratch files elsewhere under `tmp/` are still backed up.

## Alert in the Claude app

Each run writes `backup-reports/latest-status.json`. The Claude desktop app
scheduled task **HP backup alert** reads it at 04:00 and sends a notification
only when the run was missed, refused or failed, the Drive sync failed, a
`--push` run left items unbacked, large untracked files are not on a
manifest, or orphans are within 14 days of deletion. Its prompt is
`claude_alert_prompt.md`. It stays silent until the backup task is
registered.

## Tests

```
node --test tools/test_hp_backup.mjs
```

The tests use throwaway repos with a local bare remote. They never touch the
real checkouts or GitHub.
