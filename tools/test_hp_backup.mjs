#!/usr/bin/env node
/**
 * Tests for tools/hp_backup/hp_backup.mjs (front-office#399).
 *
 * Every git test builds throwaway repos under the OS temp dir with a LOCAL
 * bare remote; nothing touches a real checkout or GitHub.
 *
 * Usage:
 *   node --test tools/test_hp_backup.mjs
 */

import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  BACKUP_PREFIX, assertBackupRef, assertBackupRefspec, assertSafeGit, assertSafeRclone,
  checkStartAllowed, driveSync, expandManifest, inWindow, matchesManifest, parseManifest,
  parseStatusZ, renderReport, runBackup, slugify, writeReport, isPublicRepo,
  buildStatus, writeStatus, writeState, readState, isNeverSync, STATUS_FILE,
} from './hp_backup/hp_backup.mjs';

const NIGHT = new Date(2026, 11, 10, 3, 15); // 03:15 local
const noTasks = () => [];

function sh(cwd, ...args) {
  const r = spawnSync('git', args, {
    cwd, encoding: 'utf8',
    env: { ...process.env, GIT_AUTHOR_NAME: 't', GIT_AUTHOR_EMAIL: 't@t', GIT_COMMITTER_NAME: 't', GIT_COMMITTER_EMAIL: 't@t' },
  });
  if (r.status !== 0) throw new Error(`git ${args.join(' ')}: ${r.stderr}`);
  return r.stdout.trim();
}

const created = [];
after(() => { for (const d of created) fs.rmSync(d, { recursive: true, force: true }); });

function tmpdir(label) {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), `hpb-test-${label}-`));
  created.push(d);
  return d;
}

/** A repo with a bare remote, main pushed, plus some local-only work. */
function makeFixture(label = 'repo') {
  const root = tmpdir(label);
  const remote = path.join(root, 'remote.git');
  const work = path.join(root, 'work');
  sh(root, 'init', '--bare', '-b', 'main', remote);
  sh(root, 'init', '-b', 'main', work);
  sh(work, 'config', 'core.autocrlf', 'false');
  fs.writeFileSync(path.join(work, 'a.txt'), 'one\n');
  fs.writeFileSync(path.join(work, '.gitignore'), 'ignored/\n');
  sh(work, 'add', '.');
  sh(work, 'commit', '-m', 'init');
  sh(work, 'remote', 'add', 'origin', remote);
  sh(work, 'push', '-q', 'origin', 'main', 'main:refs/heads/shared', 'refs/heads/main:refs/tags/v1');
  return { root, remote, work };
}

function addLocalWork(fx) {
  const { work, root } = fx;
  // Unpushed commit on a branch.
  sh(work, 'checkout', '-q', '-b', 'feature/x');
  fs.writeFileSync(path.join(work, 'b.txt'), 'feature\n');
  sh(work, 'add', 'b.txt');
  sh(work, 'commit', '-m', 'local only');
  sh(work, 'checkout', '-q', 'main');
  // A stash.
  fs.writeFileSync(path.join(work, 'a.txt'), 'stashed change\n');
  sh(work, 'stash', 'push', '-m', 'wt-cleanup-20261210 demo');
  // Dirty primary worktree: tracked change, staged change, small and large untracked.
  fs.writeFileSync(path.join(work, 'a.txt'), 'dirty tracked\n');
  fs.writeFileSync(path.join(work, 'staged.txt'), 'staged\n');
  sh(work, 'add', 'staged.txt');
  fs.writeFileSync(path.join(work, 'small_untracked.txt'), 'small\n');
  fs.writeFileSync(path.join(work, 'big.bin'), Buffer.alloc(6 * 1024 * 1024, 1));
  fs.mkdirSync(path.join(work, 'ignored'));
  fs.writeFileSync(path.join(work, 'ignored', 'x.txt'), 'ignored\n');
  // Linked worktree with its own uncommitted change.
  const wt2 = path.join(root, 'wt2');
  sh(work, 'worktree', 'add', '-q', '-b', 'side', wt2, 'main');
  fs.writeFileSync(path.join(wt2, 'a.txt'), 'side dirty\n');
  return { wt2 };
}

function remoteRefs(remote) {
  const out = sh(remote, 'for-each-ref', '--format=%(refname) %(objectname)');
  return new Map(out.split('\n').filter(Boolean).map((l) => l.split(' ')));
}

function nonBackup(refs) {
  return [...refs].filter(([r]) => !r.startsWith(BACKUP_PREFIX)).sort();
}

function localState(dir) {
  const idx = path.join(sh(dir, 'rev-parse', '--path-format=absolute', '--git-dir'), 'index');
  return {
    index: fs.existsSync(idx) ? crypto.createHash('sha256').update(fs.readFileSync(idx)).digest('hex') : null,
    status: sh(dir, 'status', '--porcelain=v1', '--untracked-files=all'),
    stash: sh(dir, 'stash', 'list', '--format=%H %gs'),
    worktrees: sh(dir, 'worktree', 'list', '--porcelain'),
    refs: sh(dir, 'for-each-ref'),
  };
}

function cfgFor(fx, extra = {}) {
  return {
    root: fx.root,
    repos: [{ name: 'demo', dir: fx.work, remote: 'origin', public: false }],
    refresh_tasks: [],
    drive: { rclone: path.join(fx.root, 'no-such-rclone.exe'), remote: 'gdrive', folder: 'f' },
    ...extra,
  };
}

// ---------------------------------------------------------------------------

test('guards: only refs/backup/hp-laptop/* refspecs pass', () => {
  assert.equal(assertBackupRef(`${BACKUP_PREFIX}stash/0-x`), `${BACKUP_PREFIX}stash/0-x`);
  for (const bad of ['refs/heads/main', 'refs/tags/v1', 'refs/backup/other/x', `${BACKUP_PREFIX}`,
    `${BACKUP_PREFIX}../heads/main`, `${BACKUP_PREFIX}.hidden`, `${BACKUP_PREFIX}a b`, 'main']) {
    assert.throws(() => assertBackupRef(bad), /refusing/, bad);
  }
  const sha = 'a'.repeat(40);
  assertBackupRefspec(`+${sha}:${BACKUP_PREFIX}wip/x`);
  assertBackupRefspec(`:${BACKUP_PREFIX}wip/x`);
  for (const bad of [`+${sha}:refs/heads/main`, `${sha}:refs/heads/main`, ':refs/heads/main',
    'main', 'refs/heads/*:refs/heads/*', `+${sha}:refs/tags/t`]) {
    assert.throws(() => assertBackupRefspec(bad), /refusing/, bad);
  }
});

test('guards: git allow-list refuses commands that change local state', () => {
  const tmpIdx = path.join(os.tmpdir(), 'x', 'index');
  for (const args of [['checkout', 'main'], ['reset', '--hard'], ['clean', '-fd'], ['add', '-A'],
    ['stash', 'push'], ['stash', 'drop'], ['stash', 'pop'], ['commit', '-m', 'x'], ['fetch'],
    ['update-ref', 'refs/heads/x', 'HEAD'], ['worktree', 'remove', 'x'], ['branch', '-D', 'x'], ['tag', 't'],
    ['push', '--force', 'origin', `:${BACKUP_PREFIX}x`], ['push', '--mirror', 'origin'],
    ['push', 'origin', 'main'], ['push', 'origin', `+${'a'.repeat(40)}:refs/heads/main`]]) {
    assert.throws(() => assertSafeGit(args, { GIT_INDEX_FILE: tmpIdx }), /refusing|must|needs/, args.join(' '));
  }
  // stash create / update-index / write-tree need a temporary index.
  assert.throws(() => assertSafeGit(['stash', 'create'], {}), /temporary index/);
  assert.throws(() => assertSafeGit(['update-index', '--add'], { GIT_INDEX_FILE: 'C:/repo/.git/index' }), /temporary index/);
  assert.throws(() => assertSafeGit(['write-tree'], {}), /temporary index/);
  assertSafeGit(['stash', 'create'], { GIT_INDEX_FILE: tmpIdx });
  assertSafeGit(['push', '--atomic', '--porcelain', 'origin', `:${BACKUP_PREFIX}x`]);
});

test('time window and running refresh task block the start', () => {
  assert.equal(inWindow(new Date(2026, 11, 10, 8, 44)), false);
  assert.equal(inWindow(new Date(2026, 11, 10, 8, 45)), true);
  assert.equal(inWindow(new Date(2026, 11, 10, 10, 29)), true);
  assert.equal(inWindow(new Date(2026, 11, 10, 10, 30)), false);
  const cfg = { refresh_tasks: ['Front Office Refresh Slot C'] };
  assert.equal(checkStartAllowed(new Date(2026, 11, 10, 9, 0), cfg, noTasks).ok, false);
  assert.equal(checkStartAllowed(NIGHT, cfg, noTasks).ok, true);
  const busy = checkStartAllowed(NIGHT, cfg, (names) => names);
  assert.equal(busy.ok, false);
  assert.match(busy.reason, /Slot C/);
  const broken = checkStartAllowed(NIGHT, cfg, () => { throw new Error('no powershell'); });
  assert.equal(broken.ok, false, 'fails closed when the task probe fails');

  const fx = makeFixture('window');
  const before = remoteRefs(fx.remote);
  const res = runBackup(cfgFor(fx), { push: true }, { now: new Date(2026, 11, 10, 9, 15), runningTasks: noTasks });
  assert.match(res.refused, /slot A/);
  assert.equal(res.repos.length, 0);
  assert.deepEqual(remoteRefs(fx.remote), before);
});

test('public repo: nothing is pushed, items are reported as held (front-office#399)', () => {
  assert.equal(isPublicRepo({ public: false }), false);
  for (const v of [true, undefined, 'false', 0, null]) assert.equal(isPublicRepo({ public: v }), true, String(v));
  for (const pub of [true, undefined]) {
    const fx = makeFixture(`public-${pub}`);
    addLocalWork(fx);
    const before = remoteRefs(fx.remote);
    const cfg = cfgFor(fx);
    if (pub === undefined) delete cfg.repos[0].public; else cfg.repos[0].public = pub;
    const res = runBackup(cfg, { push: true }, { now: NIGHT, runningTasks: noTasks });
    const r = res.repos[0];
    assert.equal(r.error, undefined, r.error);
    assert.equal(r.pushed, false);
    assert.equal(r.toPush.length, 0);
    assert.deepEqual(r.items.map((i) => i.kind).sort(), ['branch', 'stash', 'wip', 'wip']);
    assert.ok(r.items.every((i) => i.held));
    assert.deepEqual(remoteRefs(fx.remote), before, 'public remote unchanged');
    const report = renderReport(res);
    assert.match(report, /public repo, not pushed/);
    assert.match(report, /Still at risk \(not backed up by this run\): 4 item/);
  }
});

test('public repo: existing backup refs are not refreshed with new WIP', () => {
  const fx = makeFixture('public-existing');
  addLocalWork(fx);
  const cfg = cfgFor(fx);
  runBackup(cfg, { push: true }, { now: NIGHT, runningTasks: noTasks }); // pushed while marked private
  fs.writeFileSync(path.join(fx.work, 'HANDOFF.md'), 'internal notes\n');
  const before = remoteRefs(fx.remote);
  cfg.repos[0].public = true;
  const res = runBackup(cfg, { push: true }, { now: NIGHT, runningTasks: noTasks });
  const after = remoteRefs(fx.remote);
  for (const [ref, sha] of after) if (ref.startsWith(BACKUP_PREFIX)) assert.equal(before.get(ref), sha, `${ref} not rewritten`);
  assert.ok(![...after.keys()].some((k) => !before.has(k)), 'no new ref');
  assert.equal(res.repos[0].toPush.length, 0);
});

test('dry run lists everything and writes nothing', () => {
  const fx = makeFixture('dry');
  addLocalWork(fx);
  const before = remoteRefs(fx.remote);
  const local = localState(fx.work);
  const res = runBackup(cfgFor(fx), {}, { now: NIGHT, runningTasks: noTasks });
  const r = res.repos[0];
  assert.equal(r.error, undefined, r.error);
  assert.equal(r.pushed, false);
  const kinds = r.items.map((i) => i.kind).sort();
  assert.deepEqual(kinds, ['branch', 'stash', 'wip', 'wip']);
  assert.ok(r.toPush.length === 4);
  assert.deepEqual(remoteRefs(fx.remote), before, 'remote unchanged');
  assert.deepEqual(localState(fx.work), local, 'local state unchanged');
  assert.match(renderReport(res), /would push/);
});

test('push backs up branch, stash and WIP; worktree, index and stash list unchanged', () => {
  const fx = makeFixture('push');
  const { wt2 } = addLocalWork(fx);
  const before = remoteRefs(fx.remote);
  const local = localState(fx.work);
  const local2 = localState(wt2);
  const gitCalls = [];
  const res = runBackup(cfgFor(fx), { push: true }, {
    now: NIGHT, runningTasks: noTasks, hooks: { onGit: (c) => gitCalls.push(c) },
  });
  const r = res.repos[0];
  assert.equal(r.error, undefined, r.error);
  assert.equal(r.pushed, true);

  const after = remoteRefs(fx.remote);
  assert.deepEqual(nonBackup(after), nonBackup(before), 'no ref outside the backup prefix written');
  assert.equal(after.get(`${BACKUP_PREFIX}branches/feature/x`), sh(fx.work, 'rev-parse', 'feature/x'));
  const stashSha = sh(fx.work, 'rev-parse', 'stash@{0}');
  const stashRef = [...after.keys()].find((k) => k.startsWith(`${BACKUP_PREFIX}stash/${stashSha.slice(0, 12)}-`));
  assert.ok(stashRef, 'stash ref pushed');
  assert.match(stashRef, /wt-cleanup-20261210-demo/);
  assert.equal(after.get(stashRef), sh(fx.work, 'rev-parse', 'stash@{0}'));
  const wips = [...after.keys()].filter((k) => k.startsWith(`${BACKUP_PREFIX}wip/`));
  assert.equal(wips.length, 2, wips.join(','));

  // The primary WIP snapshot has the tracked + staged change and the small
  // untracked file (in the third parent), but not the 6 MB file.
  const primaryWip = wips.find((k) => k.endsWith('/work'));
  const sha = after.get(primaryWip);
  assert.equal(sh(fx.remote, 'show', `${sha}:a.txt`), 'dirty tracked');
  assert.equal(sh(fx.remote, 'show', `${sha}:staged.txt`), 'staged');
  assert.equal(sh(fx.remote, 'show', `${sha}^3:small_untracked.txt`), 'small');
  assert.throws(() => sh(fx.remote, 'show', `${sha}^3:big.bin`));
  assert.throws(() => sh(fx.remote, 'show', `${sha}^3:ignored/x.txt`));
  assert.equal(after.get(wips.find((k) => k.endsWith('/wt2'))) !== undefined, true);

  // Large file reported.
  assert.deepEqual(r.large.map((f) => f.path), ['big.bin']);
  assert.match(renderReport(res), /big\.bin.*not on a manifest/);

  // Nothing local changed: index bytes, status, stash list, worktrees, refs.
  assert.deepEqual(localState(fx.work), local);
  assert.deepEqual(localState(wt2), local2);

  // Every git call used the allow-list; index writers only ever saw a temp index.
  for (const c of gitCalls) {
    assert.ok(!['checkout', 'reset', 'clean', 'add', 'commit', 'fetch'].includes(c.args[0]), c.args.join(' '));
    if (['stash', 'update-index', 'write-tree'].includes(c.args[0])) {
      assert.ok(c.env.GIT_INDEX_FILE.startsWith(os.tmpdir()), c.env.GIT_INDEX_FILE);
      if (c.args[0] === 'stash') assert.equal(c.args[1], 'create');
    }
  }

  // Second run: nothing new to push (branch and stash unchanged).
  const res2 = runBackup(cfgFor(fx), { push: true }, { now: NIGHT, runningTasks: noTasks });
  const r2 = res2.repos[0];
  assert.ok(r2.unchanged.some((x) => x.includes('/branches/')));
  assert.ok(r2.unchanged.some((x) => x.includes('/stash/')));
  assert.ok(!r2.toPush.some((p) => p.ref.includes('/branches/') || p.ref.includes('/stash/')));

  // Third run after a new stash lands on top (as slot refreshes do): the old
  // stash moves to stash@{1} but keeps its backup name, so only the new stash
  // is pushed and nothing is pruned.
  fs.writeFileSync(path.join(fx.work, 'newer.txt'), 'newer stash\n');
  sh(fx.work, 'stash', 'push', '-u', '-m', 'slot-refresh-demo', '--', 'newer.txt');
  const res3 = runBackup(cfgFor(fx), { push: true }, { now: NIGHT, runningTasks: noTasks });
  const r3 = res3.repos[0];
  assert.equal(r3.error, undefined, r3.error);
  const pushedStash = r3.toPush.filter((p) => p.ref.includes('/stash/'));
  assert.equal(pushedStash.length, 1, pushedStash.map((p) => p.ref).join(','));
  assert.equal(pushedStash[0].sha, sh(fx.work, 'rev-parse', 'stash@{0}'));
  assert.ok(r3.unchanged.includes(stashRef), 'older stash keeps its backup name');
  assert.deepEqual(r3.toDelete.filter((d) => d.ref.includes('/stash/')), []);
  assert.equal(remoteRefs(fx.remote).get(stashRef), stashSha);
});

test('prune: stale backup refs with content on the remote are deleted, only under the prefix', () => {
  const fx = makeFixture('prune');
  const mainSha = sh(fx.work, 'rev-parse', 'main');
  // An orphan commit whose content is nowhere else on the remote.
  const orphan = sh(fx.work, 'commit-tree', `${mainSha}^{tree}`, '-p', mainSha, '-m', 'orphan');
  sh(fx.work, 'push', '-q', 'origin',
    `${mainSha}:${BACKUP_PREFIX}branches/merged`,
    `${orphan}:${BACKUP_PREFIX}stash/9-old`,
    `${mainSha}:refs/backup/other-machine/keep`);
  // A branch that was backed up, then pushed for real.
  sh(fx.work, 'checkout', '-q', '-b', 'later-pushed');
  fs.writeFileSync(path.join(fx.work, 'c.txt'), 'c\n');
  sh(fx.work, 'add', 'c.txt');
  sh(fx.work, 'commit', '-m', 'c');
  sh(fx.work, 'checkout', '-q', 'main');
  const lp = sh(fx.work, 'rev-parse', 'later-pushed');
  sh(fx.work, 'push', '-q', 'origin', `${lp}:${BACKUP_PREFIX}branches/later-pushed`, 'later-pushed');

  const before = remoteRefs(fx.remote);
  const res = runBackup(cfgFor(fx), { push: true }, { now: NIGHT, runningTasks: noTasks });
  const r = res.repos[0];
  assert.equal(r.error, undefined, r.error);
  const after = remoteRefs(fx.remote);
  assert.equal(after.has(`${BACKUP_PREFIX}branches/merged`), false, 'merged content pruned');
  assert.equal(after.has(`${BACKUP_PREFIX}branches/later-pushed`), false, 'pushed content pruned');
  assert.equal(after.get(`${BACKUP_PREFIX}stash/9-old`), orphan, 'orphan with unique content kept');
  assert.equal(after.get('refs/backup/other-machine/keep'), mainSha, 'other prefixes untouched');
  assert.deepEqual(nonBackup(after), nonBackup(before));
  assert.ok(r.orphans.some((o) => o.ref.endsWith('stash/9-old')));
  for (const d of r.toDelete) assert.ok(d.ref.startsWith(BACKUP_PREFIX));
});

test('fail closed per repo: an error in one repo pushes nothing for it, other repos proceed', () => {
  const bad = makeFixture('bad');
  addLocalWork(bad);
  // An unborn worktree with an untracked file cannot be snapshotted -> error.
  const orphanWt = path.join(bad.root, 'orphan-wt');
  sh(bad.work, 'worktree', 'add', '-q', '--orphan', '-b', 'empty', orphanWt);
  fs.writeFileSync(path.join(orphanWt, 'new.txt'), 'x\n');
  const good = makeFixture('good');
  addLocalWork(good);
  const badBefore = remoteRefs(bad.remote);
  const cfg = {
    root: os.tmpdir(),
    repos: [
      { name: 'bad', dir: bad.work, remote: 'origin', public: false },
      { name: 'missing', dir: path.join(bad.root, 'nope'), remote: 'origin' },
      { name: 'good', dir: good.work, remote: 'origin', public: false },
    ],
    refresh_tasks: [],
    drive: { rclone: 'no-such-rclone-binary-xyz' },
  };
  const res = runBackup(cfg, { push: true }, { now: NIGHT, runningTasks: noTasks });
  const [rb, rm, rg] = res.repos;
  assert.match(rb.error || "", /HEAD/, "bad repo fails on the unborn worktree");
  assert.ok(rm.error, 'missing repo reports an error');
  assert.equal(rg.error, undefined);
  assert.deepEqual(remoteRefs(bad.remote), badBefore, 'nothing pushed for the failed repo, not even the branch');
  assert.ok([...remoteRefs(good.remote).keys()].some((k) => k.startsWith(BACKUP_PREFIX)));
  const report = renderReport(res);
  assert.match(report, /## bad[\s\S]*FAILED, nothing pushed/);
  const dir = tmpdir('report');
  const file = writeReport(res, dir);
  assert.ok(fs.readFileSync(file, 'utf8').includes('FAILED'));
});

// ---------------------------------------------------------------------------
// Manifest and Drive sync

test('manifest parsing and glob matching', () => {
  const { patterns, warnings } = parseManifest('# c\n\ncache/history.rds\ndocs/internal/\ncache/raw/**/*.json\n../x\nC:/abs\n');
  assert.deepEqual(patterns, ['cache/history.rds', 'docs/internal/', 'cache/raw/**/*.json']);
  assert.equal(warnings.length, 2);
  assert.ok(matchesManifest('cache/history.rds', patterns));
  assert.ok(matchesManifest('docs/internal/a/b.md', patterns));
  assert.ok(matchesManifest('cache/raw/2026/x.json', patterns));
  assert.ok(matchesManifest('cache/raw/x.json', patterns));
  assert.ok(!matchesManifest('cache/raw/x.rds', patterns));
  assert.ok(!matchesManifest('cache/history.rds.bak', patterns));
  const dir = tmpdir('manifest');
  fs.mkdirSync(path.join(dir, 'cache/raw/2026'), { recursive: true });
  fs.mkdirSync(path.join(dir, 'docs/internal'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'cache/history.rds'), 'x');
  fs.writeFileSync(path.join(dir, 'cache/other.rds'), 'x');
  fs.writeFileSync(path.join(dir, 'cache/raw/2026/a.json'), 'x');
  fs.writeFileSync(path.join(dir, 'docs/internal/n.md'), 'x');
  assert.deepEqual(expandManifest(dir, patterns), ['cache/history.rds', 'cache/raw/2026/a.json', 'docs/internal/n.md']);
});

function fakeRclone(dir, { remotes = '', lsf = '' } = {}) {
  const log = path.join(dir, 'rclone-calls.jsonl');
  const script = path.join(dir, 'fake_rclone.mjs');
  fs.writeFileSync(script, `
import fs from 'node:fs';
const args = process.argv.slice(2);
fs.appendFileSync(${JSON.stringify(log)}, JSON.stringify(args) + '\\n');
if (args[0] === 'version') console.log('rclone v1.68.0');
else if (args[0] === 'listremotes') process.stdout.write(${JSON.stringify(remotes)});
else if (args[0] === 'lsf') process.stdout.write(${JSON.stringify(lsf)});
`);
  return { cmd: [process.execPath, script], calls: () => fs.existsSync(log)
    ? fs.readFileSync(log, 'utf8').trim().split('\n').map((l) => JSON.parse(l)) : [] };
}

function listFiles(dir) {
  const out = [];
  const walk = (d) => { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name); e.isDirectory() ? walk(p) : out.push(p); } };
  walk(dir);
  return out.sort();
}

test('drive: rclone missing -> skipped and reported, nothing written', () => {
  const home = tmpdir('home');
  const repo = tmpdir('mrepo');
  fs.writeFileSync(path.join(repo, 'backup-manifest.txt'), 'data.csv\n');
  fs.writeFileSync(path.join(repo, 'data.csv'), 'x');
  const res = driveSync([{ name: 'r', dir: repo }], { rclone: path.join(home, 'missing-rclone.exe'), remote: 'gdrive', folder: 'f' }, { push: true, now: NIGHT });
  assert.equal(res.status, 'skipped');
  assert.match(res.reason, /not installed/);
  assert.deepEqual(listFiles(home), [], 'no rclone config or token written');
});

test('drive: remote not configured -> skipped, only version/listremotes called, never config', () => {
  const dir = tmpdir('rc');
  const fake = fakeRclone(dir, { remotes: 'other:\n' });
  const repo = tmpdir('mrepo');
  fs.writeFileSync(path.join(repo, 'backup-manifest.txt'), 'data.csv\n');
  const res = driveSync([{ name: 'r', dir: repo }], { rclone: fake.cmd, remote: 'gdrive', folder: 'f' }, { push: true, now: NIGHT });
  assert.equal(res.status, 'skipped');
  assert.match(res.reason, /not configured/);
  assert.deepEqual(fake.calls().map((a) => a[0]), ['version', 'listremotes']);
  assert.deepEqual(fs.readdirSync(dir).sort(), ['fake_rclone.mjs', 'rclone-calls.jsonl']);
  assert.throws(() => assertSafeRclone(['config', 'create', 'gdrive', 'drive'], { remote: 'gdrive', folder: 'f' }), /refusing/);
  assert.throws(() => assertSafeRclone(['authorize', 'drive'], { remote: 'gdrive', folder: 'f' }), /refusing/);
  assert.throws(() => assertSafeRclone(['purge', 'gdrive:f'], { remote: 'gdrive', folder: 'f' }), /refusing/);
  assert.throws(() => assertSafeRclone(['sync', 'a', 'b'], { remote: 'gdrive', folder: 'f' }), /refusing/);
});

test('drive: configured -> copy with dated --backup-dir; dry run uses --dry-run; prune > 30 days only with --push', () => {
  const dir = tmpdir('rc');
  const fake = fakeRclone(dir, { remotes: 'gdrive:\n', lsf: '2026-11-01/\n2026-11-15/\n2026-12-09/\nnotes/\n' });
  const repo = tmpdir('mrepo');
  fs.writeFileSync(path.join(repo, 'backup-manifest.txt'), '# c\ndata.csv\n');
  fs.writeFileSync(path.join(repo, 'data.csv'), 'x');
  const drive = { rclone: fake.cmd, remote: 'gdrive', folder: 'fo/hp' };
  const dry = driveSync([{ name: 'r', dir: repo }], drive, { push: false, now: NIGHT });
  assert.equal(dry.status, 'ok');
  assert.deepEqual(dry.repos.r.pruned, ['2026-11-01']);
  let calls = fake.calls();
  const copy = calls.find((a) => a[0] === 'copy');
  assert.ok(copy.includes('--dry-run'));
  assert.equal(copy[copy.indexOf('--backup-dir') + 1], 'gdrive:fo/hp/r/versions/2026-12-10');
  assert.equal(copy[2], 'gdrive:fo/hp/r/current');
  assert.ok(!calls.some((a) => a[0] === 'purge'), 'dry run purges nothing');

  driveSync([{ name: 'r', dir: repo }], drive, { push: true, now: NIGHT });
  calls = fake.calls();
  const purges = calls.filter((a) => a[0] === 'purge');
  assert.deepEqual(purges, [['purge', 'gdrive:fo/hp/r/versions/2026-11-01']]);
  assert.ok(!calls.some((a) => a[0] === 'config'));
});

test('status parsing and slugs', () => {
  const st = parseStatusZ(' M a.txt\0R  new.txt\0old.txt\0?? u.txt\0?? sub/\0');
  assert.deepEqual(st.tracked, ['a.txt', 'new.txt']);
  assert.deepEqual(st.untracked, ['u.txt', 'sub/']);
  assert.equal(slugify('On main: wt-cleanup-20261210 NBA #12 (stale)'), 'on-main-wt-cleanup-20261210-nba-12-stale');
  assert.equal(slugify('...'), 'x');
  assert.equal(slugify('a.lock'), 'a-lock');
});

// ---------------------------------------------------------------------------
// Owner decisions 2026-12-10: orphan expiry, never-sync list, wip_exclude,
// status file for the Claude app alert.

function orphanFixture() {
  const fx = makeFixture('orphan');
  const mainSha = sh(fx.work, 'rev-parse', 'main');
  const orphan = sh(fx.work, 'commit-tree', `${mainSha}^{tree}`, '-p', mainSha, '-m', 'orphan');
  sh(fx.work, 'push', '-q', 'origin', `${orphan}:${BACKUP_PREFIX}stash/9-old`);
  return { fx, orphan };
}
const day = (n) => new Date(2026, 11, 10 + n, 3, 15);

test('orphans: kept and dated from first sight, pruned only after orphan_expire_days', () => {
  const { fx, orphan } = orphanFixture();
  const ref = `${BACKUP_PREFIX}stash/9-old`;
  const cfg = cfgFor(fx, { orphan_expire_days: 90 });
  // Night 0: first seen, kept.
  let res = runBackup(cfg, { push: true }, { now: day(0), runningTasks: noTasks, state: {} });
  let o = res.repos[0].orphans.find((x) => x.ref === ref);
  assert.equal(o.first_seen, '2026-12-10');
  assert.equal(o.days_left, 90);
  assert.equal(remoteRefs(fx.remote).get(ref), orphan);
  // Night 89: still kept, carried state keeps the original date, flagged as expiring soon.
  res = runBackup(cfg, { push: true }, { now: day(89), runningTasks: noTasks, state: res.state });
  o = res.repos[0].orphans.find((x) => x.ref === ref);
  assert.equal(o.first_seen, '2026-12-10');
  assert.equal(o.days_left, 1);
  assert.equal(buildStatus(res, 'r.md').orphans_expiring_soon, 1);
  assert.equal(remoteRefs(fx.remote).get(ref), orphan);
  // Night 90: pruned, and only that ref.
  const before = remoteRefs(fx.remote);
  res = runBackup(cfg, { push: true }, { now: day(90), runningTasks: noTasks, state: res.state });
  const after = remoteRefs(fx.remote);
  assert.equal(after.has(ref), false, 'expired orphan pruned');
  assert.deepEqual(nonBackup(after), nonBackup(before));
  assert.ok(res.repos[0].toDelete.some((d) => d.ref === ref && /no local source for 90 days/.test(d.reason)));
  assert.equal(Object.keys(res.state.orphans).length, 0);
});

test('orphans: without carried state (first run, or after dry runs) the clock restarts, nothing is pruned', () => {
  const { fx, orphan } = orphanFixture();
  const res = runBackup(cfgFor(fx), { push: true }, { now: day(400), runningTasks: noTasks, state: {} });
  assert.equal(remoteRefs(fx.remote).get(`${BACKUP_PREFIX}stash/9-old`), orphan);
  assert.equal(res.repos[0].orphans[0].days_left, 90);
});

test('orphans: state is written only by real --push runs', () => {
  const { fx } = orphanFixture();
  const dir = tmpdir('state');
  const dry = runBackup(cfgFor(fx), {}, { now: day(0), runningTasks: noTasks, state: {} });
  assert.equal(writeState(dry, dir), null);
  assert.deepEqual(readState(dir), {});
  const real = runBackup(cfgFor(fx), { push: true }, { now: day(0), runningTasks: noTasks, state: {} });
  assert.ok(writeState(real, dir));
  assert.equal(Object.keys(readState(dir).orphans).length, 1);
});

test('never synced: .subagent-runs and env files are refused in manifests and skipped under listed folders', () => {
  const { patterns, warnings } = parseManifest('.subagent-runs/\n.subagent-runs/x/result.json\n.Renviron\n.env.local\ndocs/\n');
  assert.deepEqual(patterns, ['docs/']);
  assert.equal(warnings.length, 4);
  assert.ok(isNeverSync('a/.subagent-runs/b.txt'));
  assert.ok(isNeverSync('.ENV'));
  assert.ok(!isNeverSync('docs/environment.md'));
  const dir = tmpdir('neversync');
  fs.mkdirSync(path.join(dir, 'docs/.subagent-runs'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'docs/a.md'), 'x');
  fs.writeFileSync(path.join(dir, 'docs/.subagent-runs/out.txt'), 'secret');
  fs.writeFileSync(path.join(dir, 'docs/.env'), 'TOKEN=x');
  assert.deepEqual(expandManifest(dir, ['docs/', '**/*.txt']), ['docs/a.md']);
});

test('wip_exclude: untracked files under excluded globs are left out of the WIP snapshot', () => {
  const fx = makeFixture('wipex');
  fs.mkdirSync(path.join(fx.work, 'tmp/nba-web/app'), { recursive: true });
  fs.writeFileSync(path.join(fx.work, 'tmp/nba-web/app/page.tsx'), 'x');
  fs.writeFileSync(path.join(fx.work, 'keep.txt'), 'k');
  const before = localState(fx.work);
  const res = runBackup(cfgFor(fx, { wip_exclude: ['tmp/**'] }), { push: true }, { now: NIGHT, runningTasks: noTasks });
  const r = res.repos[0];
  assert.equal(r.error, undefined, r.error);
  const wip = r.items.find((i) => i.kind === 'wip');
  assert.match(wip.detail, /1 untracked file/);
  assert.ok(r.notes.some((n) => /1 untracked file\(s\) left out by wip_exclude/.test(n)));
  const files = sh(fx.remote, 'ls-tree', '-r', '--name-only', `${wip.sha}^3`);
  assert.deepEqual(files.split('\n'), ['keep.txt']);
  assert.deepEqual(localState(fx.work), before);
});

test('status file: summarises failures, risk and Drive for the alert', () => {
  const fx = makeFixture('status');
  addLocalWork(fx);
  const dir = tmpdir('statusdir');
  const dry = runBackup(cfgFor(fx), {}, { now: NIGHT, runningTasks: noTasks });
  const f = writeStatus(dry, dir, 'report.md');
  const st = JSON.parse(fs.readFileSync(f, 'utf8'));
  assert.equal(path.basename(f), STATUS_FILE);
  assert.equal(st.mode, 'dry-run');
  assert.ok(st.at_risk_not_backed_up > 0, 'dry run leaves items at risk');
  assert.equal(st.large_untracked_not_on_manifest, 1);
  assert.equal(st.drive.status, 'skipped');
  const real = runBackup(cfgFor(fx), { push: true }, { now: NIGHT, runningTasks: noTasks });
  const st2 = buildStatus(real, 'report.md');
  assert.equal(st2.at_risk_not_backed_up, 0);
  assert.equal(st2.exit_code, 0);
  assert.deepEqual(st2.failed_repos, []);
  const refused = runBackup(cfgFor(fx), { push: true }, { now: new Date(2026, 11, 10, 9, 15), runningTasks: noTasks });
  const st3 = buildStatus(refused, 'report.md');
  assert.equal(st3.exit_code, 2);
  assert.match(st3.refused, /slot A/);
});
