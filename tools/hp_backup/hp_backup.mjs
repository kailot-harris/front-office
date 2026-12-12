#!/usr/bin/env node
/**
 * Nightly HP-laptop backup job (front-office#399, sections 1-3).
 *
 * For each configured repo (primary checkout plus every worktree it lists):
 *   1. finds work that exists only on this machine:
 *        - local branches with commits no remote ref contains
 *        - every stash entry
 *        - uncommitted changes in every worktree (tracked changes plus
 *          untracked files up to 5 MB), snapshotted without touching the
 *          worktree, the index or the stash list
 *      and pushes it to the repo's own remote under refs/backup/hp-laptop/*;
 *   2. prunes backup refs whose content is already on the remote;
 *   3. copies the paths listed in the repo's backup-manifest.txt to Google
 *      Drive with `rclone copy --backup-dir <dated folder>`, pruning dated
 *      folders older than 30 days;
 *   4. writes a markdown report, plus latest-status.json for the Claude app
 *      alert (tools/hp_backup/claude_alert_prompt.md).
 *
 * ORPHANS: a backup ref whose local source is gone (dropped stash, cleaned
 * worktree, deleted branch) and whose content is not on the remote is kept
 * for orphan_expire_days (default 90) from the first night it was seen
 * orphaned, then pruned. The clock is kept in hp-backup-state.json and only
 * advances on --push runs.
 *
 * NEVER SYNCED to Drive: .subagent-runs/, .Renviron and .env files, even if a
 * manifest lists them or a folder that contains them.
 *
 * SAFETY (each point has a test in tools/test_hp_backup.mjs):
 *   - Reads local state only. Every git call goes through runGit(), which
 *     adds --no-optional-locks and refuses any subcommand outside an
 *     allow-list (no checkout/reset/clean/add/stash push/commit/fetch...).
 *     Snapshots use `git stash create` and `update-index`/`write-tree`
 *     against a TEMPORARY copy of the index (GIT_INDEX_FILE under the OS temp
 *     dir), so the real index file is never opened for writing.
 *   - Writes only refs/backup/hp-laptop/*. Every push refspec is checked by
 *     assertBackupRefspec(); force is per refspec (`+sha:ref`), never --force.
 *   - Public repos get NOTHING pushed (front-office#399, 2026-12-12: a nightly
 *     run pushed WIP snapshots with untracked internal files to the public
 *     aggregator). A repo is treated as public unless its config entry says
 *     `"public": false`; its at-risk items are still listed, as not pushed.
 *   - Fails closed per repo: any error while collecting or snapshotting means
 *     nothing is pushed for that repo; the push itself is --atomic.
 *   - Dry run by default. Real pushes, remote prunes and the real Drive copy
 *     need --push.
 *   - Refuses to start inside the slot A window (08:45-10:30 local) or while
 *     a refresh-slot scheduled task is running.
 *   - Never creates rclone configuration or tokens: it only runs
 *     `rclone version`, `listremotes`, `copy`, `lsf` and `purge` (purge only on
 *     dated version folders), and skips the sync if rclone or the remote is
 *     missing.
 *
 * Usage:
 *   node tools/hp_backup/hp_backup.mjs [--config <file>] [--push]
 *        [--repo <name>]... [--report-dir <dir>] [--skip-drive]
 *        [--drive-remote <name>] [--drive-folder <path>] [--json]
 *
 * Exit codes: 0 ok, 1 a repo failed or the Drive sync failed, 2 refused to
 * start (time window or a refresh task is running), 3 usage/config error.
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const BACKUP_PREFIX = 'refs/backup/hp-laptop/';
export const DEFAULT_LARGE_FILE_BYTES = 5 * 1024 * 1024;
export const DEFAULT_SLOT_A_WINDOW = { start: '08:45', end: '10:30' };
export const DEFAULT_KEEP_DAYS = 30;
export const MANIFEST_NAME = 'backup-manifest.txt';
export const DEFAULT_ORPHAN_EXPIRE_DAYS = 90;
export const ORPHAN_WARN_DAYS = 14;
export const STATUS_FILE = 'latest-status.json';
export const STATE_FILE = 'hp-backup-state.json';
// Never synced to Drive, whatever a manifest says (owner decision 2026-12-10:
// subagent run logs may hold sensitive output; env files hold secrets).
export const NEVER_SYNC = [/^\.subagent-runs$/i, /^\.renviron$/i, /^\.env(\..*)?$/i];
export const isNeverSync = (relPath) => relPath.replace(/\\/g, '/').split('/').some((c) => NEVER_SYNC.some((re) => re.test(c)));

const HERE = path.dirname(fileURLToPath(import.meta.url));
export const DEFAULT_CONFIG_PATH = path.join(HERE, 'config.example.json');

// Identity for the snapshot commits only (stash create / commit-tree), so a
// machine without user.name configured still produces a snapshot.
const SNAPSHOT_IDENTITY = {
  GIT_AUTHOR_NAME: 'hp-backup',
  GIT_AUTHOR_EMAIL: 'hp-backup@localhost',
  GIT_COMMITTER_NAME: 'hp-backup',
  GIT_COMMITTER_EMAIL: 'hp-backup@localhost',
};

// ---------------------------------------------------------------------------
// Ref and refspec guards
// ---------------------------------------------------------------------------

export function isValidBackupRef(ref) {
  if (typeof ref !== 'string' || !ref.startsWith(BACKUP_PREFIX)) return false;
  if (ref.length === BACKUP_PREFIX.length) return false;
  if (/[\x00-\x20\x7f~^:?*[\\]/.test(ref)) return false;
  if (ref.includes('..') || ref.includes('@{') || ref.includes('//')) return false;
  if (ref.endsWith('/') || ref.endsWith('.')) return false;
  for (const c of ref.split('/')) {
    if (c === '' || c.startsWith('.') || c.endsWith('.lock')) return false;
  }
  return true;
}

export function assertBackupRef(ref) {
  if (!isValidBackupRef(ref)) {
    throw new Error(`refusing to write ref outside ${BACKUP_PREFIX}* (or invalid): ${ref}`);
  }
  return ref;
}

/** `+<sha>:<backup ref>` (update) or `:<backup ref>` (delete); anything else throws. */
export function assertBackupRefspec(spec) {
  let m = /^\+([0-9a-f]{40}):(.+)$/.exec(spec);
  if (m) { assertBackupRef(m[2]); return spec; }
  m = /^:(.+)$/.exec(spec);
  if (m) { assertBackupRef(m[1]); return spec; }
  throw new Error(`refusing push refspec that is not a backup-ref update or delete: ${spec}`);
}

export const updateRefspec = (sha, ref) => assertBackupRefspec(`+${sha}:${ref}`);
export const deleteRefspec = (ref) => assertBackupRefspec(`:${ref}`);

// ---------------------------------------------------------------------------
// Safe git runner
// ---------------------------------------------------------------------------

const READ_ONLY_GIT = new Set([
  'rev-parse', 'for-each-ref', 'status', 'ls-remote', 'rev-list', 'cat-file', 'log', 'show-ref',
]);
// Need GIT_INDEX_FILE pointing at a temporary index under the OS temp dir.
const TEMP_INDEX_GIT = new Set(['update-index', 'write-tree']);
const PUSH_FLAGS = new Set(['--atomic', '--porcelain']);

function isTempPath(p) {
  if (!p) return false;
  const rel = path.relative(path.resolve(os.tmpdir()), path.resolve(p));
  return rel !== '' && !rel.startsWith('..') && !path.isAbsolute(rel);
}

/** Throws unless `git <args>` is one of the operations this job is allowed to run. */
export function assertSafeGit(args, env = {}) {
  const [cmd, ...rest] = args;
  if (READ_ONLY_GIT.has(cmd)) return;
  if (cmd === 'worktree' && rest[0] === 'list') return;
  if (cmd === 'commit-tree') return; // writes an object only, never a ref
  if (cmd === 'stash' && rest[0] === 'create') {
    if (!isTempPath(env.GIT_INDEX_FILE)) throw new Error('git stash create must run on a temporary index');
    return;
  }
  if (TEMP_INDEX_GIT.has(cmd)) {
    if (!isTempPath(env.GIT_INDEX_FILE)) throw new Error(`git ${cmd} must run on a temporary index`);
    return;
  }
  if (cmd === 'push') {
    let i = 0;
    while (i < rest.length && rest[i].startsWith('-')) {
      if (!PUSH_FLAGS.has(rest[i])) throw new Error(`refusing git push flag ${rest[i]}`);
      i++;
    }
    const specs = rest.slice(i + 1); // rest[i] is the remote name
    if (i >= rest.length || specs.length === 0) throw new Error('git push needs a remote and refspecs');
    specs.forEach(assertBackupRefspec);
    return;
  }
  throw new Error(`refusing git ${cmd}: not on the backup job's allow-list`);
}

export function runGit(cwd, args, { env = {}, input, allowFail = false, hooks } = {}) {
  assertSafeGit(args, env);
  hooks?.onGit?.({ cwd, args: [...args], env: { ...env } });
  const res = spawnSync('git', ['--no-optional-locks', ...args], {
    cwd,
    env: { ...process.env, GIT_OPTIONAL_LOCKS: '0', GIT_TERMINAL_PROMPT: '0', ...env },
    input,
    encoding: 'utf8',
    maxBuffer: 512 * 1024 * 1024,
    windowsHide: true,
  });
  if (res.error) throw res.error;
  if (res.status !== 0 && !allowFail) {
    throw new Error(`git ${args.slice(0, 3).join(' ')} failed in ${cwd}: ${(res.stderr || '').trim()}`);
  }
  return res;
}

// ---------------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------------

export function slugify(s, max = 60) {
  let out = String(s).toLowerCase()
    .replace(/[^a-z0-9._-]+/g, '-')
    .replace(/\.{2,}/g, '.')
    .replace(/^[-.]+|[-.]+$/g, '')
    .slice(0, max)
    .replace(/[-.]+$/g, '')
    .replace(/\.lock$/, '-lock');
  return out || 'x';
}

function hhmmToMinutes(s) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(s);
  if (!m) throw new Error(`bad time ${s}`);
  return Number(m[1]) * 60 + Number(m[2]);
}

/** True when local time `now` is inside [start, end). */
export function inWindow(now, win = DEFAULT_SLOT_A_WINDOW) {
  const t = now.getHours() * 60 + now.getMinutes();
  return t >= hhmmToMinutes(win.start) && t < hhmmToMinutes(win.end);
}

export function localDate(now) {
  const p = (n) => String(n).padStart(2, '0');
  return `${now.getFullYear()}-${p(now.getMonth() + 1)}-${p(now.getDate())}`;
}

function fmtBytes(n) {
  return n >= 1024 * 1024 ? `${(n / 1024 / 1024).toFixed(1)} MB` : `${Math.ceil(n / 1024)} KB`;
}

// ---------------------------------------------------------------------------
// Manifest
// ---------------------------------------------------------------------------

export function parseManifest(text) {
  const patterns = [];
  const warnings = [];
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    let p = line.replace(/\\/g, '/').replace(/^\.\//, '');
    if (path.isAbsolute(p) || /^[a-zA-Z]:/.test(p) || p.split('/').includes('..')) {
      warnings.push(`ignored manifest line outside the repo: ${line}`);
      continue;
    }
    if (isNeverSync(p)) {
      warnings.push(`ignored manifest line that is never synced (subagent runs, env files): ${line}`);
      continue;
    }
    patterns.push(p);
  }
  return { patterns, warnings };
}

export function globToRegExp(pattern) {
  const p = pattern.replace(/\/+$/, '');
  let re = '';
  for (let i = 0; i < p.length; i++) {
    const c = p[i];
    if (c === '*' && p[i + 1] === '*') {
      if (p[i + 2] === '/') { re += '(?:.*/)?'; i += 2; } else { re += '.*'; i += 1; }
    } else if (c === '*') re += '[^/]*';
    else if (c === '?') re += '[^/]';
    else re += c.replace(/[.+^${}()|[\]\\]/g, '\\$&');
  }
  // A plain path, or a glob naming a directory, also covers everything below it.
  return new RegExp(`^${re}(?:/.*)?$`, process.platform === 'win32' ? 'i' : '');
}

export function matchesManifest(relPath, patterns) {
  const p = relPath.replace(/\\/g, '/');
  return patterns.some((pat) => globToRegExp(pat).test(p));
}

/** Files under repoDir matched by the manifest patterns (repo-relative, '/'-separated). */
export function expandManifest(repoDir, patterns) {
  const out = new Set();
  for (const pat of patterns) {
    const re = globToRegExp(pat);
    const parts = pat.replace(/\/+$/, '').split('/');
    const firstGlob = parts.findIndex((c) => /[*?]/.test(c));
    const baseParts = firstGlob === -1 ? parts : parts.slice(0, firstGlob);
    const base = baseParts.join('/');
    const abs = path.join(repoDir, base);
    let st;
    try { st = fs.lstatSync(abs); } catch { continue; }
    if (isNeverSync(base)) continue;
    if (st.isFile()) { if (re.test(base)) out.add(base); continue; }
    if (!st.isDirectory()) continue;
    const stack = [base];
    while (stack.length) {
      const rel = stack.pop();
      let entries;
      try { entries = fs.readdirSync(path.join(repoDir, rel), { withFileTypes: true }); } catch { continue; }
      for (const e of entries) {
        if (e.name === '.git') continue;
        const r = rel ? `${rel}/${e.name}` : e.name;
        if (isNeverSync(r)) continue; // never synced, even under a listed folder
        if (e.isSymbolicLink()) continue; // never follow links or junctions
        if (e.isDirectory()) stack.push(r);
        else if (e.isFile() && re.test(r)) out.add(r);
      }
    }
  }
  return [...out].sort();
}

function readManifest(repoDir) {
  const f = path.join(repoDir, MANIFEST_NAME);
  if (!fs.existsSync(f)) return null;
  return parseManifest(fs.readFileSync(f, 'utf8'));
}

// ---------------------------------------------------------------------------
// Collecting local-only work
// ---------------------------------------------------------------------------

export function parseWorktreeList(text) {
  const out = [];
  let cur = null;
  for (const line of text.split(/\r?\n/)) {
    if (line.startsWith('worktree ')) { cur = { path: line.slice(9), branch: null }; out.push(cur); }
    else if (!cur) continue;
    else if (line.startsWith('HEAD ')) cur.head = line.slice(5);
    else if (line.startsWith('branch ')) cur.branch = line.slice(7).replace(/^refs\/heads\//, '');
    else if (line === 'detached') cur.detached = true;
    else if (line === 'bare') cur.bare = true;
    else if (line.startsWith('prunable')) cur.prunable = line.slice(9) || true;
  }
  return out;
}

/** Parse `git status --porcelain=v1 -z`. */
export function parseStatusZ(text) {
  const recs = text.split('\0');
  const tracked = [];
  const untracked = [];
  for (let i = 0; i < recs.length; i++) {
    const r = recs[i];
    if (r.length < 4) continue;
    const xy = r.slice(0, 2);
    const p = r.slice(3);
    if (xy === '??') untracked.push(p);
    else if (xy === '!!') continue;
    else {
      tracked.push(p);
      if (xy[0] === 'R' || xy[0] === 'C') i++; // skip the original path
    }
  }
  return { tracked, untracked };
}

function wipName(wtPath, root) {
  const rel = path.relative(root, wtPath);
  const parts = (rel && !rel.startsWith('..') && !path.isAbsolute(rel) ? rel : wtPath)
    .split(/[\\/]+/).filter(Boolean).map((c) => slugify(c, 50));
  return `wip/${parts.join('__')}`;
}

/**
 * Snapshot one worktree's uncommitted changes as a stash-shaped commit
 * (parents: HEAD, index commit[, untracked commit]) without touching it.
 */
function snapshotWorktree(wt, smallUntracked, opts) {
  const { hooks, label } = opts;
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'hp-backup-'));
  try {
    const head = runGit(wt, ['rev-parse', '--verify', 'HEAD'], { hooks }).stdout.trim();
    const realIndex = runGit(wt, ['rev-parse', '--path-format=absolute', '--git-path', 'index'], { hooks }).stdout.trim();
    const tmpIndex = path.join(tmp, 'index');
    if (fs.existsSync(realIndex)) fs.copyFileSync(realIndex, tmpIndex); // read-only use of the real index
    const env = { ...SNAPSHOT_IDENTITY, GIT_INDEX_FILE: tmpIndex };
    const w = runGit(wt, ['stash', 'create', `hp-backup ${label}`], { env, hooks }).stdout.trim();

    let u = null;
    if (smallUntracked.length) {
      const uenv = { ...SNAPSHOT_IDENTITY, GIT_INDEX_FILE: path.join(tmp, 'untracked-index') };
      runGit(wt, ['update-index', '--add', '-z', '--stdin'], { env: uenv, input: smallUntracked.join('\0') + '\0', hooks });
      const utree = runGit(wt, ['write-tree'], { env: uenv, hooks }).stdout.trim();
      u = runGit(wt, ['commit-tree', utree, '-m', `untracked files: ${label}`], { env: SNAPSHOT_IDENTITY, hooks }).stdout.trim();
    }
    if (w && !u) return w;
    let wtree, icommit;
    if (w) {
      wtree = `${w}^{tree}`;
      icommit = runGit(wt, ['rev-parse', '--verify', `${w}^2`], { hooks }).stdout.trim();
    } else {
      wtree = `${head}^{tree}`;
      icommit = runGit(wt, ['commit-tree', wtree, '-p', head, '-m', `index on ${label}`], { env: SNAPSHOT_IDENTITY, hooks }).stdout.trim();
    }
    const args = ['commit-tree', wtree, '-p', head, '-p', icommit];
    if (u) args.push('-p', u);
    args.push('-m', `WIP on ${label} (hp-backup)`);
    return runGit(wt, args, { env: SNAPSHOT_IDENTITY, hooks }).stdout.trim();
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

/** True unless the repo's config entry explicitly says `public: false`. */
export function isPublicRepo(repo) {
  return repo.public !== false;
}

/**
 * Collect everything for one repo and work out the push/prune plan.
 * Throws on any error; the caller turns that into a fail-closed result.
 */
export function collectRepo(repo, opts) {
  const { hooks, largeBytes = DEFAULT_LARGE_FILE_BYTES, root, wipExclude = [] } = opts;
  const excludeRes = wipExclude.map((g) => globToRegExp(g));
  const dir = repo.dir;
  const remote = repo.remote || 'origin';
  if (!fs.existsSync(dir)) throw new Error(`repo folder not found: ${dir}`);
  runGit(dir, ['rev-parse', '--git-dir'], { hooks });

  // What the remote has, read without fetching (nothing local is written).
  const lsr = runGit(dir, ['ls-remote', remote], { hooks }).stdout;
  const remoteBackup = new Map();
  const remoteShas = new Set();
  for (const line of lsr.split(/\r?\n/)) {
    const [sha, ref] = line.split('\t');
    if (!sha || !ref) continue;
    if (ref.startsWith(BACKUP_PREFIX)) remoteBackup.set(ref, sha);
    else remoteShas.add(sha);
  }
  const present = new Set();
  if (remoteShas.size) {
    const out = runGit(dir, ['cat-file', '--batch-check=%(objectname) %(objecttype)'], {
      input: [...remoteShas].join('\n') + '\n', hooks,
    }).stdout;
    for (const l of out.split(/\r?\n/)) {
      const [sha, type] = l.split(' ');
      if (type === 'commit' || type === 'tag') present.add(sha);
    }
  }
  const negInput = [...present].map((s) => `^${s}`).join('\n') + '\n';
  const notOnRemote = (sha) => {
    if (remoteShas.has(sha)) return 0;
    return Number(runGit(dir, ['rev-list', '--count', sha, '--stdin'], { input: negInput, hooks }).stdout.trim());
  };

  const desired = new Map(); // ref -> sha
  const items = []; // at-risk items, for the report
  const notes = [];

  // 1. Branches.
  const heads = runGit(dir, ['for-each-ref', '--format=%(refname:short)%09%(objectname)', 'refs/heads'], { hooks }).stdout;
  for (const line of heads.split(/\r?\n/)) {
    const [name, sha] = line.split('\t');
    if (!name || !sha) continue;
    const ahead = notOnRemote(sha);
    if (ahead > 0) {
      const ref = assertBackupRef(`${BACKUP_PREFIX}branches/${name}`);
      desired.set(ref, sha);
      items.push({ kind: 'branch', name, sha, detail: `${ahead} commit(s) not on ${remote}`, ref });
    }
  }

  // 2. Stashes (shared by all worktrees of the repo).
  const hasStash = runGit(dir, ['rev-parse', '--verify', '--quiet', 'refs/stash'], { allowFail: true, hooks }).status === 0;
  if (hasStash) {
    const out = runGit(dir, ['log', '-g', '--format=%H%x09%gs', 'refs/stash'], { hooks }).stdout;
    out.split(/\r?\n/).filter(Boolean).forEach((line, n) => {
      const [sha, ...msg] = line.split('\t');
      const subject = msg.join('\t');
      // Named by commit, not by position: a new stash on top shifts every
      // stash@{n}, and position-based names made each nightly run re-push
      // every stash under a new name and prune the old one.
      const ref = assertBackupRef(`${BACKUP_PREFIX}stash/${sha.slice(0, 12)}-${slugify(subject, 50)}`);
      desired.set(ref, sha);
      items.push({ kind: 'stash', name: `stash@{${n}}`, sha, detail: subject, ref });
    });
  }

  // 3. Uncommitted changes in every worktree.
  const large = [];
  const wtList = parseWorktreeList(runGit(dir, ['worktree', 'list', '--porcelain'], { hooks }).stdout);
  const usedWip = new Set();
  for (const wt of wtList) {
    if (wt.bare) continue;
    if (wt.prunable || !fs.existsSync(wt.path)) {
      notes.push(`worktree ${wt.path} is missing on disk (prunable); skipped`);
      continue;
    }
    const st = parseStatusZ(runGit(wt.path, ['status', '--porcelain=v1', '-z', '--untracked-files=all'], { hooks }).stdout);
    const small = [];
    let excluded = 0;
    for (const p of st.untracked) {
      if (excludeRes.some((re) => re.test(p))) { excluded++; continue; }
      if (p.endsWith('/')) { notes.push(`${wt.path}: untracked nested repository ${p} left out`); continue; }
      let size = 0;
      try { size = fs.lstatSync(path.join(wt.path, p)).size; } catch { /* vanished */ continue; }
      if (size > largeBytes) large.push({ worktree: wt.path, path: p, size });
      else small.push(p);
    }
    if (excluded) notes.push(`${wt.path}: ${excluded} untracked file(s) left out by wip_exclude`);
    if (!st.tracked.length && !small.length) continue;
    const label = `${wt.branch || 'detached'} @ ${wt.path}`;
    const sha = snapshotWorktree(wt.path, small, { hooks, label });
    let name = wipName(wt.path, root || path.dirname(dir));
    let k = 2;
    while (usedWip.has(name)) name = `${wipName(wt.path, root || path.dirname(dir))}-${k++}`;
    usedWip.add(name);
    const ref = assertBackupRef(`${BACKUP_PREFIX}${name}`);
    desired.set(ref, sha);
    items.push({
      kind: 'wip', name: wt.path, sha, ref,
      detail: `${st.tracked.length} tracked change(s), ${small.length} untracked file(s)`,
    });
  }

  // Public repos: push nothing. Backup refs are readable by anyone, and a
  // stash or WIP snapshot carries untracked files (handoff notes, PR drafts)
  // that never went through review. Anything but an explicit `public: false`
  // counts as public, so a new or mistyped repo entry fails closed.
  if (isPublicRepo(repo)) {
    for (const it of items) it.held = 'public repo, not pushed';
    desired.clear();
    notes.push('public repo: nothing is pushed to its remote (set "public": false in the config only for a private repo); the items above stay only on this machine and in the Drive manifest sync');
  }

  // 4. Plan: push what changed, prune stale refs whose content is safe elsewhere.
  const toPush = [];
  const unchanged = [];
  for (const [ref, sha] of desired) {
    if (remoteBackup.get(ref) === sha) unchanged.push(ref);
    else toPush.push({ ref, sha });
  }
  const desiredShas = new Set(desired.values());
  const toDelete = [];
  const orphans = [];
  for (const [ref, sha] of remoteBackup) {
    if (desired.has(ref)) continue;
    let reason = null;
    if (remoteShas.has(sha)) reason = 'content is on a remote branch, tag or PR';
    else if (desiredShas.has(sha)) reason = 'same commit is backed up under a new name';
    else {
      const known = runGit(dir, ['cat-file', '-t', sha], { allowFail: true, hooks });
      if (known.status === 0 && notOnRemote(sha) === 0) reason = 'content is on a remote branch, tag or PR';
    }
    if (reason) toDelete.push({ ref: assertBackupRef(ref), sha, reason });
    else orphans.push({ ref, sha });
  }

  return { name: repo.name, dir, remote, items, toPush, unchanged, toDelete, orphans, large, notes, worktrees: wtList.length };
}

export function pushRepo(plan, { push, hooks }) {
  const specs = [
    ...plan.toPush.map(({ sha, ref }) => updateRefspec(sha, ref)),
    ...plan.toDelete.map(({ ref }) => deleteRefspec(ref)),
  ];
  if (!specs.length) return { pushed: false, specs };
  if (!push) return { pushed: false, dryRun: true, specs };
  runGit(plan.dir, ['push', '--atomic', '--porcelain', plan.remote, ...specs], { hooks });
  return { pushed: true, specs };
}

// ---------------------------------------------------------------------------
// Drive sync (rclone)
// ---------------------------------------------------------------------------

const RCLONE_ALLOWED = new Set(['version', 'listremotes', 'copy', 'lsf', 'purge']);

export function assertSafeRclone(args, drive) {
  const cmd = args[0];
  if (!RCLONE_ALLOWED.has(cmd)) throw new Error(`refusing rclone ${cmd}`);
  if (cmd === 'purge') {
    const target = args[1] || '';
    const base = `${drive.remote}:${drive.folder}/`;
    if (!target.startsWith(base) || !/\/versions\/\d{4}-\d{2}-\d{2}$/.test(target)) {
      throw new Error(`refusing rclone purge outside a dated versions folder: ${target}`);
    }
  }
}

function runRclone(drive, args, hooks) {
  assertSafeRclone(args, drive);
  const cmd = Array.isArray(drive.rclone) ? drive.rclone : [drive.rclone || 'rclone'];
  hooks?.onRclone?.([...args]);
  return spawnSync(cmd[0], [...cmd.slice(1), ...args], { encoding: 'utf8', windowsHide: true, maxBuffer: 64 * 1024 * 1024 });
}

/** Returns { status: 'skipped'|'ok'|'failed', reason?, repos: {name: {...}} } */
export function driveSync(repos, drive, { push, now, hooks, keepDays = DEFAULT_KEEP_DAYS }) {
  const result = { status: 'ok', repos: {} };
  if (!drive || drive.skip) return { status: 'skipped', reason: 'Drive sync disabled (--skip-drive)', repos: {} };
  const v = runRclone(drive, ['version'], hooks);
  if (v.error || v.status !== 0) {
    return { status: 'skipped', reason: `rclone is not installed or not runnable (${v.error?.code || `exit ${v.status}`}); install it and run \`rclone config\` yourself`, repos: {} };
  }
  if (!drive.remote) return { status: 'skipped', reason: 'no Drive remote set (drive.remote / --drive-remote)', repos: {} };
  const lr = runRclone(drive, ['listremotes'], hooks);
  const remotes = lr.status === 0 ? lr.stdout.split(/\r?\n/).map((s) => s.trim()).filter(Boolean) : [];
  if (!remotes.includes(`${drive.remote}:`)) {
    return { status: 'skipped', reason: `rclone remote "${drive.remote}:" is not configured; the owner sets it up with \`rclone config\` (this job never does)`, repos: {} };
  }
  const date = localDate(now);
  const cutoff = new Date(now.getTime() - keepDays * 86400000);
  const cutoffStr = localDate(cutoff);
  for (const repo of repos) {
    const r = { status: 'ok', files: 0, pruned: [] };
    result.repos[repo.name] = r;
    try {
      const man = readManifest(repo.dir);
      if (!man) { r.status = 'skipped'; r.reason = `no ${MANIFEST_NAME}`; continue; }
      const files = expandManifest(repo.dir, man.patterns);
      r.files = files.length;
      r.warnings = man.warnings;
      const dest = `${drive.remote}:${drive.folder}/${repo.name}`;
      if (files.length) {
        const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'hp-backup-rclone-'));
        try {
          const list = path.join(tmp, 'files.txt');
          fs.writeFileSync(list, files.join('\n') + '\n');
          const args = ['copy', repo.dir, `${dest}/current`, '--files-from-raw', list,
            '--backup-dir', `${dest}/versions/${date}`];
          if (!push) args.push('--dry-run');
          const c = runRclone(drive, args, hooks);
          if (c.status !== 0) throw new Error(`rclone copy failed: ${(c.stderr || '').trim().slice(0, 400)}`);
        } finally {
          fs.rmSync(tmp, { recursive: true, force: true });
        }
      } else {
        r.reason = 'manifest matched no files';
      }
      const ls = runRclone(drive, ['lsf', '--dirs-only', `${dest}/versions`], hooks);
      if (ls.status === 0) {
        for (const d of ls.stdout.split(/\r?\n/).map((s) => s.replace(/\/$/, '').trim())) {
          if (/^\d{4}-\d{2}-\d{2}$/.test(d) && d < cutoffStr) {
            r.pruned.push(d);
            if (push) {
              const p = runRclone(drive, ['purge', `${dest}/versions/${d}`], hooks);
              if (p.status !== 0) throw new Error(`rclone purge ${d} failed`);
            }
          }
        }
      }
    } catch (e) {
      r.status = 'failed';
      r.reason = e.message;
      result.status = 'failed';
    }
  }
  return result;
}

// ---------------------------------------------------------------------------
// Start-up guard
// ---------------------------------------------------------------------------

export function defaultRunningTasks(names) {
  if (process.platform !== 'win32' || !names.length) return [];
  const list = names.map((n) => `'${n.replace(/'/g, "''")}'`).join(',');
  const ps = `$n=@(${list}); Get-ScheduledTask | Where-Object { $n -contains $_.TaskName -and $_.State -eq 'Running' } | ForEach-Object { $_.TaskName }`;
  const res = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', ps], { encoding: 'utf8', windowsHide: true });
  if (res.error || res.status !== 0) throw new Error(`could not query scheduled tasks: ${res.error?.message || res.stderr}`);
  return res.stdout.split(/\r?\n/).map((s) => s.trim()).filter(Boolean);
}

export function checkStartAllowed(now, cfg, runningTasks = defaultRunningTasks) {
  const win = cfg.slot_a_window || DEFAULT_SLOT_A_WINDOW;
  if (inWindow(now, win)) return { ok: false, reason: `inside the slot A window (${win.start}-${win.end} local)` };
  let running;
  try { running = runningTasks(cfg.refresh_tasks || []); } catch (e) { return { ok: false, reason: e.message }; }
  if (running.length) return { ok: false, reason: `refresh task(s) running: ${running.join(', ')}` };
  return { ok: true };
}

// ---------------------------------------------------------------------------
// Report
// ---------------------------------------------------------------------------

export function renderReport(res) {
  const L = [];
  const mode = res.push ? 'PUSH' : 'DRY RUN (nothing pushed, nothing deleted, Drive copy run with --dry-run)';
  L.push(`# HP-laptop backup report ${res.date}`, '', `- Started: ${res.started}`, `- Mode: ${mode}`);
  if (res.refused) { L.push(`- **Refused to start:** ${res.refused}`, ''); return L.join('\n'); }
  const failed = res.repos.filter((r) => r.error);
  const atRisk = res.repos.reduce((n, r) => n + (r.error || !r.pushed ? (r.items?.length || 0) : 0), 0);
  const largeUnlisted = res.repos.reduce((n, r) => n + (r.large || []).filter((f) => !f.onManifest).length, 0);
  L.push(`- Repos: ${res.repos.length}, failed: ${failed.length}`,
    `- Still at risk (not backed up by this run): ${atRisk} item(s)`,
    `- Large untracked files not on a manifest: ${largeUnlisted}`,
    `- Drive sync: ${res.drive.status}${res.drive.reason ? ` (${res.drive.reason})` : ''}`, '');
  for (const r of res.repos) {
    L.push(`## ${r.name}`, '', `Folder: \`${r.dir}\``, '');
    if (r.error) {
      L.push(`**FAILED, nothing pushed for this repo (fail closed):** ${r.error}`, '');
    } else {
      const verb = r.pushed ? 'pushed' : (res.push ? 'nothing to push' : 'would push');
      L.push(`Backup push: ${r.pushed ? 'ok' : verb}. Worktrees scanned: ${r.worktrees}.`, '');
      L.push(`### At-risk items (${r.items.length})`, '');
      if (!r.items.length) L.push('None.');
      for (const it of r.items) {
        const state = it.held ? `**${it.held}**` : (r.unchanged.includes(it.ref) ? 'already backed up' : (r.pushed ? 'pushed' : 'would push'));
        L.push(`- ${it.kind} \`${it.name}\`: ${it.detail} -> \`${it.ref}\` (${it.sha.slice(0, 10)}, ${state})`);
      }
      L.push('', `### ${r.pushed ? 'Pushed' : 'Would push'} (${r.toPush.length})`, '');
      for (const p of r.toPush) L.push(`- \`${p.ref}\` = ${p.sha.slice(0, 10)}`);
      if (!r.toPush.length) L.push('None.');
      L.push('', `### ${r.pushed ? 'Pruned' : 'Would prune'} (${r.toDelete.length})`, '');
      for (const d of r.toDelete) L.push(`- \`${d.ref}\`: ${d.reason}`);
      if (!r.toDelete.length) L.push('None.');
      if (r.orphans.length) {
        L.push('', `### Kept backup refs with no local source (${r.orphans.length})`, '');
        for (const o of r.orphans) {
          L.push(`- \`${o.ref}\` = ${o.sha.slice(0, 10)}, no local source since ${o.first_seen}; ` +
            `${o.days_left <= ORPHAN_WARN_DAYS ? '**' : ''}pruned in ${o.days_left} day(s)${o.days_left <= ORPHAN_WARN_DAYS ? '**' : ''}`);
        }
      }
      L.push('', `### Large untracked files (> ${res.largeMb} MB), left out of the WIP snapshot (${r.large.length})`, '');
      if (!r.large.length) L.push('None.');
      for (const f of r.large) {
        L.push(`- \`${f.worktree}/${f.path}\` (${fmtBytes(f.size)})${f.onManifest ? ' - on the manifest' : ' - **not on a manifest**'}`);
      }
      if (r.notes.length) { L.push('', '### Notes', ''); for (const n of r.notes) L.push(`- ${n}`); }
    }
    const d = res.drive.repos?.[r.name];
    L.push('', '### Drive sync', '');
    if (!d) L.push(`${res.drive.status}${res.drive.reason ? `: ${res.drive.reason}` : ''}`);
    else {
      L.push(`${d.status}${d.reason ? `: ${d.reason}` : ''}; manifest files: ${d.files}` +
        `${d.pruned.length ? `; ${res.push ? 'pruned' : 'would prune'} versions ${d.pruned.join(', ')}` : ''}`);
      for (const w of d.warnings || []) L.push(`- ${w}`);
    }
    L.push('');
  }
  return L.join('\n');
}

// ---------------------------------------------------------------------------
// Orchestration
// ---------------------------------------------------------------------------

export function loadConfig(file) {
  const cfg = JSON.parse(fs.readFileSync(file, 'utf8'));
  const root = cfg.root || path.dirname(file);
  cfg.root = root;
  cfg.repos = (cfg.repos || []).map((r) => ({ ...r, dir: path.resolve(root, r.dir) }));
  return cfg;
}

/**
 * Run the job. `deps` lets tests inject the clock, the running-task probe and
 * hooks that observe every git/rclone call.
 */
/**
 * Orphans are backup refs on the remote whose local source is gone and whose
 * content is not on any remote branch, tag or PR. Each one is dated from the
 * first night it was seen orphaned (kept in the state file). After
 * expireDays it is pruned like any stale ref; until then it is kept and
 * listed, with a warning in its last ORPHAN_WARN_DAYS days.
 */
export function applyOrphanExpiry(r, prev, next, now, expireDays) {
  const today = localDate(now);
  const kept = [];
  for (const o of r.orphans) {
    const key = `${r.name} ${o.ref}`;
    const first = prev[key]?.sha === o.sha ? prev[key].first_seen : today;
    const age = Math.floor((Date.parse(today) - Date.parse(first)) / 86400000);
    o.first_seen = first;
    o.age_days = age;
    o.days_left = expireDays - age;
    if (age >= expireDays) {
      r.toDelete.push({ ref: assertBackupRef(o.ref), sha: o.sha, reason: `no local source for ${age} days (expiry ${expireDays} days)` });
    } else {
      next[key] = { sha: o.sha, first_seen: first };
      kept.push(o);
    }
  }
  r.orphans = kept;
}

export function runBackup(cfg, opts = {}, deps = {}) {
  const now = deps.now || new Date();
  const hooks = deps.hooks || {};
  const push = !!opts.push;
  const largeMb = cfg.large_file_mb || 5;
  const res = { date: localDate(now), started: now.toISOString(), push, largeMb, repos: [], drive: { status: 'skipped', repos: {} } };

  const gate = checkStartAllowed(now, cfg, deps.runningTasks || defaultRunningTasks);
  if (!gate.ok) { res.refused = gate.reason; return res; }

  const repos = opts.only?.length ? cfg.repos.filter((r) => opts.only.includes(r.name)) : cfg.repos;
  const expireDays = cfg.orphan_expire_days || DEFAULT_ORPHAN_EXPIRE_DAYS;
  const prevOrphans = (deps.state || {}).orphans || {};
  const nextOrphans = {};
  res.state = { orphans: nextOrphans };
  for (const repo of repos) {
    let r;
    try {
      r = collectRepo(repo, { hooks, largeBytes: largeMb * 1024 * 1024, root: cfg.root, wipExclude: cfg.wip_exclude || [] });
      applyOrphanExpiry(r, prevOrphans, nextOrphans, now, expireDays);
      const man = readManifest(repo.dir);
      for (const f of r.large) f.onManifest = !!man && matchesManifest(f.path, man.patterns);
      const p = pushRepo(r, { push, hooks });
      r.pushed = p.pushed;
    } catch (e) {
      r = { name: repo.name, dir: repo.dir, error: e.message, items: [], large: [] };
    }
    res.repos.push(r);
  }
  res.drive = driveSync(repos, { ...(cfg.drive || {}), skip: opts.skipDrive }, {
    push, now, hooks, keepDays: cfg.drive?.keep_days || DEFAULT_KEEP_DAYS,
  });
  return res;
}

export function writeReport(res, reportDir) {
  fs.mkdirSync(reportDir, { recursive: true });
  const file = path.join(reportDir, `hp-backup-${res.date}${res.push ? '' : '-dryrun'}.md`);
  fs.writeFileSync(file, renderReport(res) + '\n');
  return file;
}

/** Small machine-readable summary, read by the Claude app alert task. */
export function buildStatus(res, reportFile) {
  const repos = res.repos.map((r) => ({
    name: r.name,
    error: r.error || null,
    at_risk_not_backed_up: r.error || !r.pushed ? (r.items?.length || 0) : 0,
    pushed: r.pushed ? (r.toPush?.length || 0) : 0,
    pruned: r.pushed ? (r.toDelete?.length || 0) : 0,
    orphans: (r.orphans || []).length,
    orphans_expiring_soon: (r.orphans || []).filter((o) => o.days_left <= ORPHAN_WARN_DAYS).length,
    large_untracked_not_on_manifest: (r.large || []).filter((f) => !f.onManifest).length,
  }));
  const sum = (k) => repos.reduce((n, r) => n + r[k], 0);
  return {
    schema: 'hp-backup-status/1',
    finished: new Date().toISOString(),
    started: res.started,
    mode: res.push ? 'push' : 'dry-run',
    exit_code: exitCode(res),
    refused: res.refused || null,
    failed_repos: repos.filter((r) => r.error).map((r) => r.name),
    at_risk_not_backed_up: sum('at_risk_not_backed_up'),
    orphans_expiring_soon: sum('orphans_expiring_soon'),
    large_untracked_not_on_manifest: sum('large_untracked_not_on_manifest'),
    drive: { status: res.drive.status, reason: res.drive.reason || null },
    report: reportFile,
    repos,
  };
}

export function writeStatus(res, reportDir, reportFile) {
  fs.mkdirSync(reportDir, { recursive: true });
  const file = path.join(reportDir, STATUS_FILE);
  fs.writeFileSync(file, JSON.stringify(buildStatus(res, reportFile), null, 2) + '\n');
  return file;
}

export function readState(reportDir) {
  try { return JSON.parse(fs.readFileSync(path.join(reportDir, STATE_FILE), 'utf8')); } catch { return {}; }
}

/** The orphan clock only advances on real (--push) runs, so dry runs never start or move it. */
export function writeState(res, reportDir) {
  if (!res.push || res.refused || !res.state) return null;
  const file = path.join(reportDir, STATE_FILE);
  fs.writeFileSync(file, JSON.stringify(res.state, null, 2) + '\n');
  return file;
}

export function exitCode(res) {
  if (res.refused) return 2;
  if (res.repos.some((r) => r.error) || res.drive.status === 'failed') return 1;
  return 0;
}

function parseArgs(argv) {
  const o = { only: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const val = () => { if (i + 1 >= argv.length) throw new Error(`${a} needs a value`); return argv[++i]; };
    if (a === '--push') o.push = true;
    else if (a === '--config') o.config = val();
    else if (a === '--repo') o.only.push(val());
    else if (a === '--report-dir') o.reportDir = val();
    else if (a === '--skip-drive') o.skipDrive = true;
    else if (a === '--drive-remote') o.driveRemote = val();
    else if (a === '--drive-folder') o.driveFolder = val();
    else if (a === '--json') o.json = true;
    else if (a === '-h' || a === '--help') o.help = true;
    else throw new Error(`unknown argument ${a}`);
  }
  return o;
}

export function cli(argv) {
  let o;
  try { o = parseArgs(argv); } catch (e) { console.error(e.message); return 3; }
  if (o.help) { console.log(fs.readFileSync(fileURLToPath(import.meta.url), 'utf8').split('*/')[0]); return 0; }
  const cfgPath = o.config || process.env.FO_HP_BACKUP_CONFIG || DEFAULT_CONFIG_PATH;
  let cfg;
  try { cfg = loadConfig(cfgPath); } catch (e) { console.error(`config ${cfgPath}: ${e.message}`); return 3; }
  cfg.drive = { ...(cfg.drive || {}) };
  if (o.driveRemote !== undefined) cfg.drive.remote = o.driveRemote;
  if (o.driveFolder !== undefined) cfg.drive.folder = o.driveFolder;
  const reportDir = o.reportDir || cfg.report_dir || path.join(cfg.root, 'backup-reports');
  const res = runBackup(cfg, o, { state: readState(reportDir) });
  const file = writeReport(res, reportDir);
  writeStatus(res, reportDir, file);
  writeState(res, reportDir);
  if (o.json) console.log(JSON.stringify(res, null, 2));
  else {
    console.log(`report: ${file}`);
    if (res.refused) console.log(`refused: ${res.refused}`);
    for (const r of res.repos) {
      console.log(r.error
        ? `${r.name}: FAILED (nothing pushed): ${r.error}`
        : `${r.name}: ${r.items.length} at-risk item(s); ${o.push ? 'pushed' : 'would push'} ${r.toPush.length}, ${o.push ? 'pruned' : 'would prune'} ${r.toDelete.length}, large untracked ${r.large.length}`);
    }
    console.log(`drive: ${res.drive.status}${res.drive.reason ? ` (${res.drive.reason})` : ''}`);
  }
  return exitCode(res);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = cli(process.argv.slice(2));
}
