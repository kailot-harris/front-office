#!/usr/bin/env node
/**
 * Mutation check for the front-office#493 changes in
 * tools/check_fabrication_idioms.mjs.
 *
 * Each mutant loosens or reverses one #493 check in a temporary copy of the
 * guard, then runs tools/test_check_fabrication_idioms.mjs against that copy
 * (FAB_GUARD_UNDER_TEST). Every mutant must make the suite fail ("killed").
 * A mutant whose search text is no longer in the guard is reported as STALE
 * and also fails this script, so the list cannot rot silently.
 *
 * Usage: node tools/test_fabrication_guard_mutants.mjs   (about 1-2 minutes)
 */

import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const GUARD = join(__dirname, 'check_fabrication_idioms.mjs');
const SUITE = join(__dirname, 'test_check_fabrication_idioms.mjs');

// [name, exact text in the guard, replacement]
// Two mutants were dropped as equivalent: removing the lookbehind before
// identical( (the line-start lead check already refuses my_identical( and
// obj$identical(), and dropping isWholeCall on the vector (the all-literal
// element check already refuses `c(...) * k` and `c(...) -> x`).
export const MUTANTS = [
  // Selection
  ['entry: lookbehind lets my_write_json( count', "`(?<![A-Za-z0-9_.])(${[...names]", "`(?<![A-Za-z0-9.])(${[...names]"],
  ['entry: lookbehind drops obj$write_json(', "`(?<![A-Za-z0-9_.])(${[...names]", "`(?<![A-Za-z0-9_.$@])(${[...names]"],
  ['entry: cat(file =) not a write', "some((a) => /^file\\s*=/.test(a.trim()))) return true;", "some((a) => /^file\\s*=/.test(a.trim()))) return false;"],
  ['entry: cat() always a write', "if (splitTopLevelArgs(call.text.slice(1, -1)).some((a) => /^file\\s*=/.test(a.trim()))) return true;", 'return true;'],
  ['entry: unparseable writer call fails open', "    if (!call) return true;\n    if (!isInMemoryWrite", "    if (!call) continue;\n    if (!isInMemoryWrite"],
  // A1
  ['A1: never in memory', "if (name !== 'writeBin' && name !== 'writeChar') return false;", 'return false;'],
  ['A1: every writer may be in memory', "if (name !== 'writeBin' && name !== 'writeChar') return false;", ''],
  ['A1: any target starting with raw', '(?:raw|rawConnection)\\s*\\(/;', '(?:raw|rawConnection)/;'],
  ['A1: first positional argument read as target', 'named ?? positional[1]', 'named ?? positional[0]'],
  // A2
  ['A2: target list gains notes', "['out', 'detail']", "['out', 'detail', 'notes']"],
  ['A2: target list gains msg', "['out', 'detail']", "['out', 'detail', 'msg']"],
  ['A2: fixed = TRUE not required', "return args.slice(2).some((a) => /^fixed\\s*=\\s*TRUE$/.test(a.trim()));", 'return true;'],
  ['A2: upper case not required', 'if (!UPPER_HEADER_RE.test(lit)) return false;', ''],
  ['A2: target not checked', 'if (!LOG_HEADER_TARGET_RE.test(targetArg.trim())) return false;', ''],
  ['A2: str_detect allowed', "if (fnName !== 'grep' && fnName !== 'grepl') return false;", ''],
  // A3
  ['A3: any number (0.5 passes)', '\\s*=\\s*0L$/.test(a.trim())', '\\s*=\\s*[0-9.]+L?$/.test(a.trim())'],
  ['A3: double 0 passes', '\\s*=\\s*0L$/.test(a.trim())', '\\s*=\\s*0(?:\\.0*)?L?$/.test(a.trim())'],
  ['A3: increment not required', 'return inc.test(text);', 'return true;'],
  ['A3: assignment line not required', 'if (!head) return false;', 'if (!head) return true;'],
  // A4
  ['A4: expect_equal accepted', '(identical|expect_identical)\\s*\\(/g', '(identical|expect_identical|expect_equal|all\\.equal)\\s*\\(/g'],
  ['A4: identical outside if () accepted', "const ok = m[1] === 'identical' ? /\\bif\\s*\\(\\s*!?\\s*$/.test(lead) : /^\\s*(?:testthat::)?$/.test(lead);", 'const ok = true;'],
  ['A4: argument count not checked', 'if (args.length !== 2) continue;', ''],
  ['A4: non-literal elements accepted', 'if (!vecArgs.every((a) => NUM_ARG_RE.test(a.trim()))) continue;', ''],
  // A5
  ['A5: only the first inner argument checked', 'const valueArgs = innerArgs.filter(', 'const valueArgs = innerArgs.slice(0, 1).filter('],
  ['A5: extra outer/inner arguments accepted', 'if (outerArgs.length !== 2 || innerArgs.length !== 2) return false;', ''],
  ['A5: 1 - clip (log-loss complement) treated as a rescale', '(!complement && /(?:[*/^]', '(/(?:[*/^]'],
  ['A5: arithmetic after the clip ignored', "|| /^[ \\t]*(?:[*/^]|[+-][ \\t]*\\.?\\d)/.test(after);", ';'],
  ['A5: arithmetic before the clip ignored', "(!complement && /(?:[*/^]|\\d[ \\t]*[+-])[ \\t]*$/.test(before))", 'false'],
  ['A5: rescaled clip accepted', 'if (epsClip && !rescaledClip) continue;', 'if (epsClip) continue;'],
  ['A5: stats::pnorm with literals accepted', "return !/(?<![A-Za-z0-9_.])\\.?\\d/.test(inner);", 'return true;'],
  ['A5: stats::plogis accepted', 'const STATS_PNORM_CALL_RE = /^(?:stats::)?pnorm\\s*\\(/;', 'const STATS_PNORM_CALL_RE = /^(?:stats::)?(?:pnorm|plogis)\\s*\\(/;'],
  ['A5: bare pnorm( prefix exempt as before #493', 'return !/[+\\-*/]/.test(t) || isLiteralFreeStatsPnorm(t);', 'return !/[+\\-*/]/.test(t) || /^pnorm\\s*\\(/.test(t) || isLiteralFreeStatsPnorm(t);'],
  ['A5: whole call not required', 'if (!STATS_PNORM_CALL_RE.test(t) || !isWholeCall(t)) return false;', 'if (!STATS_PNORM_CALL_RE.test(t)) return false;'],
];

function main() {
  const source = readFileSync(GUARD, 'utf8');
  const dir = mkdtempSync(join(tmpdir(), 'fo-fab-mutant-'));
  const target = join(dir, 'check_fabrication_idioms.mjs');
  let bad = 0;
  try {
    for (const [name, from, to] of MUTANTS) {
      if (!source.includes(from)) {
        console.error(`STALE    ${name}`);
        bad += 1;
        continue;
      }
      writeFileSync(target, source.replace(from, () => to), 'utf8');
      const res = spawnSync(process.execPath, [SUITE], {
        env: { ...process.env, FAB_GUARD_UNDER_TEST: target },
        encoding: 'utf8',
      });
      if (res.status === 0) {
        console.error(`SURVIVED ${name}`);
        bad += 1;
      } else {
        console.log(`killed   ${name}`);
      }
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
  if (bad) {
    console.error(`\ntest_fabrication_guard_mutants: FAILED (${bad} of ${MUTANTS.length} not killed)`);
    process.exitCode = 1;
  } else {
    console.log(`\ntest_fabrication_guard_mutants: OK (${MUTANTS.length}/${MUTANTS.length} mutants killed)`);
  }
}

main();
