#!/usr/bin/env node
/**
 * Per-sport checks the subtree sync runs after each sport's pull, before it
 * pushes (front-office#498, follow-up to front-office#497).
 *
 * Sync commits are pushed with the workflow token, so they start no workflow
 * runs on `main`: a check that runs only on `push: main` never sees what a
 * sync brings in. `.github/workflows/sync-sports.yml` already gates each pull
 * on the nav and shared-UI drift checks; this script adds the checks a sport
 * pull can break that nothing else runs before publishing, and decides, for
 * ONE sport, whether its pull must be held back. The other sports are judged
 * on their own, so one sport's fault never holds another.
 *
 * Checks, and why each is (or is not) here:
 *   - R offline imports (`tools/check_r_offline_imports.mjs --sport <sport>`):
 *     scans only that sport's folder, so any failure is that sport's own.
 *     Exit 1 = fault in the sport: hold. Exit 2 or any other result = the
 *     check could not run: hold too, and say so (never pass silently).
 *   - Design tokens (`tools/check_design_tokens.mjs`): one of its parts is
 *     whether each sport's `web/app/design-tokens.css` still matches the
 *     canonical file, which a sport pull can break. The script checks all
 *     sports and the canonical file at once, so its FAIL lines are compared
 *     with those of a baseline recorded before this pull: hold only for a FAIL
 *     line the baseline did not have. A failure that was already there
 *     (canonical file, contrast, another sport) holds nobody, and a pull that
 *     removes failures or changes only `ok` lines is kept. The check could
 *     not run, and the sport is held, when it exits other than 0 or 1, or
 *     exits 1 with no FAIL line (Node exits 1 on an uncaught error, e.g. a
 *     token copy that became a folder). A FAIL line carries the copy's hash,
 *     so a sport already drifted that pulls a different wrong copy is held
 *     as a new failure: the safe side, on purpose.
 *   - A sport folder missing from the tree is refused (held): the scanner
 *     itself would pass it, having nothing to scan.
 *   - Not here: the landing-page checks (`check-landing-page.yml`) test this
 *     repo's own landing tools and pages against fixtures and need a browser;
 *     no file a sport pull can change is an input. The git-noninteractive test
 *     (`check-git-noninteractive.yml`) checks this repo's own entry points
 *     (root, tools/, scripts/), not the subtrees; each sport repo runs its own
 *     copy on its pull requests. Adding either would let a fault no sport
 *     introduced hold every sport.
 *
 * Usage:
 *   node tools/sync_sport_checks.mjs --record-baseline <file> [--root <dir>]
 *   node tools/sync_sport_checks.mjs --sport <sport> --baseline <file> [--root <dir>] [--allowlist <path>]
 *
 * Exit codes: 0 = pass; 10 = hold this sport (reasons printed); 11 = hold,
 * because a check could not run (reasons printed; reported apart from a
 * sport fault); 2 = bad usage. tools/sync_gate.sh treats any other exit as
 * "hold, the gate itself crashed".
 */

import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
export const SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
export const HOLD = 10;
export const UNRUN = 11;

function run(script, args, env = {}) {
  const res = spawnSync(process.execPath, [join(__dirname, script), ...args], {
    encoding: 'utf8',
    env: { ...process.env, ...env },
  });
  const out = `${res.stdout || ''}${res.stderr || ''}${res.error ? String(res.error) : ''}`.replace(/\r\n/g, '\n').trimEnd();
  return { status: res.status, signal: res.signal, out };
}

export function tokensOutput(root) {
  const r = run('check_design_tokens.mjs', [], { DESIGN_TOKENS_ROOT: root });
  return { status: r.status, text: `exit ${r.status === null ? `signal ${r.signal}` : r.status}\n${r.out}` };
}

/** The set of `FAIL ...` lines in a design-token output (or baseline file). */
export function failLines(text) {
  return new Set((text || '').split('\n').map((l) => l.trimEnd()).filter((l) => l.startsWith('FAIL ')));
}

/** Returns `{hold, reasons, notes}` for one sport's pulled tree. */
export function judgeSport({ sport, root, baselineText, allowlist = null }) {
  const reasons = [];
  const notes = [];
  let unrun = false;

  // The scanner passes a missing sport folder (nothing to scan); here that
  // would wave through a pull that deleted or renamed it, so refuse.
  if (!existsSync(join(root, sport)) || !statSync(join(root, sport)).isDirectory()) {
    reasons.push(`the ${sport}/ folder is missing from the tree; nothing was checked, so ${sport} is held`);
    return { hold: true, reasons, notes };
  }

  const importArgs = ['--sport', sport, '--root', root];
  if (allowlist) importArgs.push('--allowlist', allowlist);
  const imp = run('check_r_offline_imports.mjs', importArgs, { OFFLINE_R_GUARD_ROOT: '', OFFLINE_R_GUARD_ALLOWLIST: '' });
  if (imp.status === 0) notes.push(`${sport}: R offline-import check passed`);
  else if (imp.status === 1) reasons.push(`R offline-import check failed for ${sport}:\n${imp.out}`);
  else {
    unrun = true;
    reasons.push(`R offline-import check could not run for ${sport} (exit ${imp.status === null ? `signal ${imp.signal}` : imp.status}); held until it runs:\n${imp.out}`);
  }

  const tok = tokensOutput(root);
  if (tok.status === 0) notes.push(`${sport}: design-token check passed`);
  else if (tok.status !== 1 || failLines(tok.text).size === 0) {
    // Exit 1 with no FAIL line is a crash (Node's exit code for an uncaught
    // error), not a failure: "could not run" must never count as "passed".
    unrun = true;
    reasons.push(`design-token check could not run after the ${sport} pull; held until it runs:\n${tok.text}`);
  } else {
    // Hold only for FAIL lines the baseline did not have. A pull that fixes a
    // failure, or changes only `ok` lines, is kept; one that adds a failure
    // is held even if it also fixes another.
    const before = failLines(baselineText);
    const added = [...failLines(tok.text)].filter((l) => !before.has(l));
    if (added.length === 0) notes.push(`${sport}: design-token check has failures, all of them also in the baseline from before this pull; not held for it`);
    else reasons.push(`design-token check has failures new with the ${sport} pull:\n${added.join('\n')}\n\nFull output:\n${tok.text}`);
  }

  return { hold: reasons.length > 0, unrun, reasons, notes };
}

function parseArgs(argv) {
  const a = { root: resolve(__dirname, '..'), sport: null, baseline: null, record: null, allowlist: null };
  for (let i = 0; i < argv.length; i += 1) {
    const v = argv[i + 1];
    if (v === undefined) throw new Error(`missing value for ${argv[i]}`);
    if (argv[i] === '--root') a.root = resolve(v);
    else if (argv[i] === '--sport') a.sport = v;
    else if (argv[i] === '--baseline') a.baseline = resolve(v);
    else if (argv[i] === '--record-baseline') a.record = resolve(v);
    else if (argv[i] === '--allowlist') a.allowlist = resolve(v);
    else throw new Error(`unknown argument ${argv[i]}`);
    i += 1;
  }
  if (!a.record && !SPORTS.includes(a.sport)) throw new Error(`--sport must be one of ${SPORTS.join(', ')}`);
  if (!a.record && !a.baseline) throw new Error('--baseline <file> is required (record it with --record-baseline first)');
  return a;
}

function main() {
  let a;
  try {
    a = parseArgs(process.argv.slice(2));
  } catch (err) {
    console.error(`sync_sport_checks: ${err.message}`);
    process.exit(2);
  }
  if (a.record) {
    writeFileSync(a.record, tokensOutput(a.root).text);
    console.log(`sync_sport_checks: design-token baseline recorded`);
    return;
  }
  // A missing baseline file means no baseline: any token failure then holds.
  const baselineText = existsSync(a.baseline) ? readFileSync(a.baseline, 'utf8') : null;
  const verdict = judgeSport({ sport: a.sport, root: a.root, baselineText, allowlist: a.allowlist });
  for (const n of verdict.notes) console.log(n);
  if (verdict.hold) {
    for (const r of verdict.reasons) console.log(`# HOLD ${a.sport}: ${r}`);
    process.exit(verdict.unrun ? UNRUN : HOLD);
  }
}

const isMain = Boolean(process.argv[1]) && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) main();
