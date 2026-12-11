#!/usr/bin/env node
/**
 * One-command test pipeline for the WNBA Analytics web app.
 *
 * Runs every layer in cheapest-first order, then reconciles the failures
 * against tests/known-issues.json so the suite works as a merge gate while
 * documented defects are still open:
 *
 *   [typecheck | lint | vitest (node) | vitest (components)] -> build -> playwright
 *
 * The bracketed stages share no output files, so they run at the same time
 * (front-office#306); their output is printed stage by stage once each ends.
 *
 *   a failure listed in known-issues.json  -> KNOWN     (does not fail the run)
 *   a failure that is not listed           -> REGRESSION (fails the run)
 *   a listed test that now passes          -> FIXED     (prompts you to delete it)
 *
 * Usage:
 *   node scripts/run-test-suite.mjs                 # everything
 *   node scripts/run-test-suite.mjs --fast          # skip build + e2e
 *   node scripts/run-test-suite.mjs --only=e2e      # one stage
 *   node scripts/run-test-suite.mjs --only=contracts,components  # specific stages
 *   node scripts/run-test-suite.mjs --strict        # ignore the baseline; any failure fails
 *   node scripts/run-test-suite.mjs --update-baseline
 *
 * Writes a markdown summary to test-results/SUMMARY.md.
 */
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';

const ROOT = path.resolve(import.meta.dirname, '..');
const RESULTS_DIR = path.join(ROOT, 'test-results');
const KNOWN_ISSUES_PATH = path.join(ROOT, 'tests', 'known-issues.json');

const args = process.argv.slice(2);
const flag = (name) => args.includes(`--${name}`);
const option = (name) => args.find((a) => a.startsWith(`--${name}=`))?.split('=')[1];

const FAST = flag('fast');
const STRICT = flag('strict');
const UPDATE_BASELINE = flag('update-baseline');
const ONLY = option('only');

const C = {
  reset: '\x1b[0m',
  bold: '\x1b[1m',
  dim: '\x1b[2m',
  red: '\x1b[31m',
  green: '\x1b[32m',
  yellow: '\x1b[33m',
  blue: '\x1b[36m',
};
const paint = (color, s) => (process.stdout.isTTY ? `${C[color]}${s}${C.reset}` : s);

fs.mkdirSync(RESULTS_DIR, { recursive: true });

// --------------------------------------------------------------- stages ------

/**
 * Each stage either reports pass/fail as a whole (`kind: 'gate'`) or produces a
 * machine-readable per-test result that can be reconciled with the baseline
 * (`kind: 'tests'`).
 */
const STAGES = [
  {
    id: 'typecheck',
    concurrent: true,
    label: 'TypeScript',
    kind: 'gate',
    fastOk: true,
    cmd: ['npx', 'tsc', '--noEmit'],
  },
  {
    id: 'lint',
    concurrent: true,
    label: 'ESLint',
    kind: 'gate',
    fastOk: true,
    cmd: ['npx', 'next', 'lint', '--max-warnings=0'],
  },
  {
    id: 'contracts',
    concurrent: true,
    label: 'Dataset contracts, invariants & drift (vitest/node)',
    kind: 'tests',
    fastOk: true,
    cmd: ['npx', 'vitest', 'run', '--project', 'node', '--reporter=default', '--reporter=json',
      '--outputFile=test-results/vitest-node.json'],
    resultFile: 'vitest-node.json',
    parse: parseVitest,
  },
  {
    id: 'components',
    concurrent: true,
    label: 'React components (vitest/jsdom)',
    kind: 'tests',
    fastOk: true,
    cmd: ['npx', 'vitest', 'run', '--project', 'components', '--reporter=default', '--reporter=json',
      '--outputFile=test-results/vitest-components.json'],
    resultFile: 'vitest-components.json',
    parse: parseVitest,
  },
  {
    id: 'build',
    label: 'Production build',
    kind: 'gate',
    fastOk: false,
    cmd: ['npx', 'next', 'build'],
  },
  {
    id: 'e2e',
    label: 'End-to-end (Playwright, desktop + mobile)',
    kind: 'tests',
    fastOk: false,
    cmd: ['npx', 'playwright', 'test'],
    resultFile: 'playwright-results.json',
    parse: parsePlaywright,
    // Skipped (not passed) when tests/e2e holds no spec files, so an empty
    // `{"suites": []}` report is never mistaken for a green run. The
    // webServer is scripts/serve-export.mjs, which serves the static export.
    skip: () => {
      const dir = path.join(ROOT, 'tests', 'e2e');
      const specs = fs.existsSync(dir)
        ? fs.readdirSync(dir).filter((f) => /\.spec\.[cm]?[jt]sx?$/.test(f))
        : [];
      return specs.length ? null : 'no spec files in tests/e2e -- nothing to run';
    },
  },
];

// ---------------------------------------------------------------- parsing ----

function readJson(file) {
  const p = path.join(RESULTS_DIR, file);
  if (!fs.existsSync(p)) return null;
  try {
    return JSON.parse(fs.readFileSync(p, 'utf-8'));
  } catch {
    return null;
  }
}

/** vitest --reporter=json -> [{ name, status }] */
function parseVitest(file) {
  const data = readJson(file);
  if (!data?.testResults) return null;
  const out = [];
  for (const suite of data.testResults) {
    for (const t of suite.assertionResults ?? []) {
      const name = [...(t.ancestorTitles ?? []), t.title].join(' > ');
      out.push({
        name,
        status: t.status === 'passed' ? 'passed' : t.status === 'pending' || t.status === 'skipped' ? 'skipped' : 'failed',
        message: (t.failureMessages ?? []).join('\n').split('\n')[0] ?? '',
      });
    }
  }
  return out;
}

/** playwright --reporter=json -> [{ name, status }] */
function parsePlaywright(file) {
  const data = readJson(file);
  if (!data?.suites) return null;
  const out = [];
  const walk = (suites, trail) => {
    for (const suite of suites ?? []) {
      const next = suite.title ? [...trail, suite.title] : trail;
      for (const spec of suite.specs ?? []) {
        for (const t of spec.tests ?? []) {
          const results = t.results ?? [];
          const last = results[results.length - 1];
          const status = spec.ok ? 'passed' : last?.status === 'skipped' ? 'skipped' : 'failed';
          out.push({
            name: [...next, spec.title].join(' > '),
            project: t.projectName ?? '',
            status,
            message: (last?.error?.message ?? '').split('\n')[0],
          });
        }
      }
      walk(suite.suites, next);
    }
  };
  walk(data.suites, []);
  return out;
}

// --------------------------------------------------------------- baseline ----

function loadKnownIssues() {
  if (!fs.existsSync(KNOWN_ISSUES_PATH)) return [];
  const raw = JSON.parse(fs.readFileSync(KNOWN_ISSUES_PATH, 'utf-8'));
  return raw.issues ?? [];
}

/** Find the known issue whose test patterns match this test name. */
function matchIssue(issues, testName) {
  for (const issue of issues) {
    for (const pattern of issue.tests ?? []) {
      if (testName.includes(pattern)) return issue;
    }
  }
  return null;
}

// ------------------------------------------------------------------- run -----

/**
 * Run one stage. With `buffer`, its output is collected and returned instead of
 * streamed, so stages running side by side do not interleave their logs.
 */
function runStage(stage, { buffer = false } = {}) {
  const [cmd, ...rest] = stage.cmd;
  const started = Date.now();
  const header = `\n${paint('blue', '▶')} ${paint('bold', stage.label)}\n`;
  if (!buffer) process.stdout.write(header);
  return new Promise((resolve) => {
    const child = spawn(cmd, rest, {
      cwd: ROOT,
      stdio: buffer ? ['ignore', 'pipe', 'pipe'] : 'inherit',
      shell: process.platform === 'win32',
      env: { ...process.env, ...(stage.env ?? {}), FORCE_COLOR: '1' },
    });
    const chunks = [header];
    if (buffer) {
      child.stdout.on('data', (d) => chunks.push(d.toString()));
      child.stderr.on('data', (d) => chunks.push(d.toString()));
    }
    let done = false;
    const finish = (exitCode) => {
      if (done) return;
      done = true;
      resolve({ exitCode, durationMs: Date.now() - started, output: buffer ? chunks.join('') : '' });
    };
    child.on('error', (err) => {
      chunks.push(`${err.message}\n`);
      finish(1);
    });
    child.on('close', (code) => finish(code ?? 1));
  });
}

const issues = loadKnownIssues();
const ONLY_IDS = ONLY
  ? ONLY.split(',')
      .map((s) => s.trim())
      .filter(Boolean)
  : null;

if (ONLY !== undefined && (!ONLY_IDS || ONLY_IDS.length === 0)) {
  console.error(`No stage matched --only=${ONLY}. Known stages: ${STAGES.map((s) => s.id).join(', ')}`);
  process.exit(2);
}

if (ONLY_IDS) {
  const knownIds = new Set(STAGES.map((s) => s.id));
  const unknown = ONLY_IDS.filter((id) => !knownIds.has(id));
  if (unknown.length) {
    console.error(
      `No stage matched --only=${ONLY} (unknown: ${unknown.join(', ')}). Known stages: ${STAGES.map((s) => s.id).join(', ')}`,
    );
    process.exit(2);
  }
}

const stagesToRun = STAGES.filter((s) => {
  if (ONLY_IDS) return ONLY_IDS.includes(s.id);
  if (FAST) return s.fastOk;
  return true;
});

// The build would repeat the type check and lint that this run already does
// (front-office#306): next.config.mjs skips them when FO_SUITE_BUILD_SKIP_CHECKS=1.
if (stagesToRun.some((s) => s.id === 'typecheck') && stagesToRun.some((s) => s.id === 'lint')) {
  const build = stagesToRun.find((s) => s.id === 'build');
  if (build) build.env = { ...(build.env ?? {}), FO_SUITE_BUILD_SKIP_CHECKS: '1' };
}

if (!stagesToRun.length) {
  console.error(`No stage matched --only=${ONLY}. Known stages: ${STAGES.map((s) => s.id).join(', ')}`);
  process.exit(2);
}

const report = [];
let hardFailure = false;
const allKnown = [];
const allRegressions = [];
const allFixed = [];

const suiteStarted = Date.now();

/** Report a stage that cannot run here; true when it was skipped. */
function reportSkip(stage) {
  // An explicit --only= asks for this stage by name, so report why it cannot
  // run rather than silently obeying the skip.
  const skipped = stage.skip?.();
  if (skipped) {
    process.stdout.write(`
${paint('yellow', '•')} ${paint('bold', stage.label)} ${paint('dim', `— skipped: ${skipped}`)}
`);
    report.push({ id: stage.id, label: stage.label, kind: stage.kind, durationMs: 0, ok: true, skipped });
    return true;
  }
  return false;
}

// Consecutive `concurrent` stages form one batch that runs at the same time;
// every other stage is a batch of one, run with its output streamed live.
const batches = [];
for (const stage of stagesToRun) {
  const last = batches[batches.length - 1];
  if (stage.concurrent && last?.[0].concurrent) last.push(stage);
  else batches.push([stage]);
}

for (const batch of batches) {
  const runnable = batch.filter((stage) => !reportSkip(stage));
  if (runnable.length === 1) {
    const { exitCode, durationMs } = await runStage(runnable[0]);
    record(runnable[0], exitCode, durationMs);
    continue;
  }
  if (!runnable.length) continue;
  process.stdout.write(
    `\n${paint('blue', '▶')} ${paint('bold', `Running side by side: ${runnable.map((s) => s.label).join(' | ')}`)}\n`,
  );
  const results = await Promise.all(runnable.map((stage) => runStage(stage, { buffer: true })));
  runnable.forEach((stage, i) => {
    process.stdout.write(results[i].output);
    record(stage, results[i].exitCode, results[i].durationMs);
  });
}

const suiteMs = Date.now() - suiteStarted;

function record(stage, exitCode, durationMs) {
  const entry = { id: stage.id, label: stage.label, exitCode, durationMs, kind: stage.kind };

  if (stage.kind === 'gate') {
    entry.ok = exitCode === 0;
    if (!entry.ok) hardFailure = true;
    report.push(entry);
    return;
  }

  const tests = stage.parse(stage.resultFile);
  if (!tests) {
    entry.ok = false;
    entry.note = `could not read ${stage.resultFile}; treating the stage as failed`;
    hardFailure = true;
    report.push(entry);
    return;
  }

  // A runner that exits non-zero without reporting a single test ran nothing
  // (Playwright's webServer failing to start, for one: front-office#306 saw
  // a port clash report "0/0, pass"). That is a failure, not a pass.
  if (exitCode !== 0 && tests.length === 0) {
    entry.ok = false;
    entry.note = `exited with code ${exitCode} without running a test; treating the stage as failed`;
    hardFailure = true;
    report.push(entry);
    return;
  }

  const failed = tests.filter((t) => t.status === 'failed');
  const passed = tests.filter((t) => t.status === 'passed');

  const known = [];
  const regressions = [];
  for (const t of failed) {
    const issue = STRICT ? null : matchIssue(issues, t.name);
    if (issue) known.push({ ...t, issueId: issue.id, issueTitle: issue.title });
    else regressions.push(t);
  }

  // A baseline entry whose tests now all pass is a fix worth surfacing.
  const fixed = [];
  for (const issue of issues) {
    const related = tests.filter((t) => (issue.tests ?? []).some((p) => t.name.includes(p)));
    if (related.length && related.every((t) => t.status === 'passed')) {
      fixed.push({ issueId: issue.id, issueTitle: issue.title, count: related.length });
    }
  }

  entry.total = tests.length;
  entry.passed = passed.length;
  entry.failed = failed.length;
  entry.known = known;
  entry.regressions = regressions;
  entry.fixed = fixed;
  entry.ok = regressions.length === 0;
  if (!entry.ok) hardFailure = true;

  allKnown.push(...known);
  allRegressions.push(...regressions);
  allFixed.push(...fixed);
  report.push(entry);
}

// ---------------------------------------------------------------- summary ----

const dur = (ms) => `${(ms / 1000).toFixed(1)}s`;
const line = '─'.repeat(74);

console.log(`\n${line}\n${paint('bold', 'TEST SUITE SUMMARY')}\n${line}`);
console.log(paint('dim', `Wall clock ${dur(suiteMs)}; TypeScript, ESLint and both vitest projects ran side by side`));

for (const s of report) {
  if (s.skipped) {
    console.log(`${paint('yellow', 'SKIP')}  ${s.label.padEnd(50)} ${paint('dim', s.skipped)}`);
    continue;
  }
  if (s.kind === 'gate') {
    const tag = s.ok ? paint('green', 'PASS') : paint('red', 'FAIL');
    console.log(`${tag}  ${s.label.padEnd(50)} ${paint('dim', dur(s.durationMs))}`);
    continue;
  }
  const tag = s.ok ? paint('green', 'PASS') : paint('red', 'FAIL');
  const bits = [`${s.passed}/${s.total} passed`];
  if (s.known?.length) bits.push(paint('yellow', `${s.known.length} known`));
  if (s.regressions?.length) bits.push(paint('red', `${s.regressions.length} NEW`));
  console.log(`${tag}  ${s.label.padEnd(50)} ${paint('dim', dur(s.durationMs))}`);
  console.log(`      ${bits.join(', ')}${s.note ? ` — ${s.note}` : ''}`);
}

if (allRegressions.length) {
  console.log(`\n${paint('red', paint('bold', `NEW FAILURES (${allRegressions.length}) — not in tests/known-issues.json`))}`);
  for (const t of allRegressions.slice(0, 40)) {
    console.log(`  ${paint('red', '✗')} ${t.name}${t.project ? paint('dim', ` [${t.project}]`) : ''}`);
    if (t.message) console.log(`      ${paint('dim', t.message.slice(0, 160))}`);
  }
  if (allRegressions.length > 40) console.log(`  ${paint('dim', `...and ${allRegressions.length - 40} more`)}`);
}

if (allKnown.length) {
  const byIssue = new Map();
  for (const t of allKnown) {
    if (!byIssue.has(t.issueId)) byIssue.set(t.issueId, { title: t.issueTitle, count: 0 });
    byIssue.get(t.issueId).count++;
  }
  console.log(`\n${paint('yellow', paint('bold', `KNOWN DEFECTS (${byIssue.size} issues, ${allKnown.length} failing tests)`))}`);
  for (const [id, info] of byIssue) {
    console.log(`  ${paint('yellow', '!')} ${paint('bold', id)} (${info.count}) ${info.title.slice(0, 110)}`);
  }
  console.log(paint('dim', '  Each has a documented fix in tests/known-issues.json.'));
}

if (allFixed.length) {
  const unique = [...new Map(allFixed.map((f) => [f.issueId, f])).values()];
  console.log(`\n${paint('green', paint('bold', `FIXED (${unique.length}) — remove these from tests/known-issues.json`))}`);
  for (const f of unique) console.log(`  ${paint('green', '✓')} ${paint('bold', f.issueId)} ${f.issueTitle.slice(0, 110)}`);
}

// ------------------------------------------------------------- markdown ------

const md = [];
md.push('# Test suite summary', '');
md.push(`Run at ${new Date().toISOString()}`);
md.push(`Wall clock: ${dur(suiteMs)}. TypeScript, ESLint and both vitest projects run side by side, so their times overlap.`);
md.push(`Mode: ${STRICT ? 'strict (baseline ignored)' : 'baseline-aware'}${FAST ? ', fast (no build/e2e)' : ''}${ONLY ? `, only=${ONLY}` : ''}`, '');
md.push('| Stage | Result | Passed | Known | New | Time |');
md.push('| --- | --- | --- | --- | --- | --- |');
for (const s of report) {
  if (s.skipped) {
    md.push(`| ${s.label} | skipped — ${s.skipped} | — | — | — | — |`);
    continue;
  }
  md.push(
    `| ${s.label} | ${s.ok ? 'pass' : 'fail'} | ${s.kind === 'gate' ? '—' : `${s.passed}/${s.total}`} | ` +
      `${s.known?.length ?? '—'} | ${s.regressions?.length ?? '—'} | ${dur(s.durationMs)} |`,
  );
}
if (allRegressions.length) {
  md.push('', '## New failures', '');
  for (const t of allRegressions) md.push(`- \`${t.name}\`${t.project ? ` [${t.project}]` : ''} — ${t.message}`);
}
if (allKnown.length) {
  md.push('', '## Known defects still failing', '');
  const byIssue = new Map();
  for (const t of allKnown) {
    if (!byIssue.has(t.issueId)) byIssue.set(t.issueId, { title: t.issueTitle, tests: [] });
    byIssue.get(t.issueId).tests.push(t.name);
  }
  for (const [id, info] of byIssue) {
    md.push(`### ${id}`, '', info.title, '');
    for (const name of info.tests) md.push(`- \`${name}\``);
    md.push('');
  }
}
fs.writeFileSync(path.join(RESULTS_DIR, 'SUMMARY.md'), `${md.join('\n')}\n`);
console.log(`\n${paint('dim', `Markdown summary: test-results/SUMMARY.md`)}`);

// ------------------------------------------------------- baseline update -----

if (UPDATE_BASELINE) {
  console.log(
    `\n${paint('yellow', '--update-baseline is intentionally not automatic.')}\n` +
      `Adding an entry requires a human-written title and fix, so the baseline cannot\n` +
      `silently absorb a regression. Copy the NEW FAILURES above into\n` +
      `tests/known-issues.json with an id, severity, title and fix.`,
  );
}

console.log(line);
if (hardFailure) {
  console.log(paint('red', paint('bold', 'RESULT: FAILED')));
  process.exit(1);
}
console.log(
  paint('green', paint('bold', 'RESULT: PASSED')) +
    (allKnown.length ? paint('yellow', ` (with ${allKnown.length} known defect(s) still open)`) : ''),
);
process.exit(0);
