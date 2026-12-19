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
 * Usage: node tools/test_fabrication_guard_mutants.mjs   (about 3 minutes)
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
// Dropped as equivalent (no input changes the result):
// - the lookbehind before identical( (with or without `$@:`): the lead check
//   already requires `if (!` or a bare line start right before the name, so
//   my_identical(, obj$identical( and pkg::identical( never reach it;
// - isWholeCall on the expected vector: the all-literal element check already
//   refuses `c(...) * k` and `c(...) -> x`;
// - A2 `fixed =` searched in every argument, not only after the second: the
//   pattern and target must be the first two, so `fixed =` cannot be there;
// - the `^` on the A3 increment regex: the match must also start at the
//   occurrence (`m.index === 0`), so `counts[["live"]] <- 27L; <increment>`
//   is refused either way (a table test pins that case);
// (The A5 inner argument count is not equivalent: pmin(pmax(p, 1e-6, 0.4),
// 1 - 1e-6) passes every other check; it has its own mutant below.)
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
  ['A1: second positional argument beats con =', 'const target = named ?? positional[1];', 'const target = positional[1] ?? named;'],
  ['A1: con = argument ignored', 'const target = named ?? positional[1];', 'const target = positional[1];'],
  ['A1: target need not be one whole call', 'return IN_MEMORY_TARGET_RE.test(t) && isWholeCall(t);', 'return IN_MEMORY_TARGET_RE.test(t);'],
  ['A1: any pkg:: prefix on raw()', '(?:base::)?(?:raw|rawConnection)', '(?:[A-Za-z.]+::)?(?:raw|rawConnection)'],
  ['entry: unparseable cat() fails open', "    if (!call) return true;\n    if (splitTopLevelArgs", "    if (!call) continue;\n    if (splitTopLevelArgs"],
  // A2
  ['A2: header list gains a name', "['TEST SUITE SUMMARY', 'NO LIFECYCLE']", "['TEST SUITE SUMMARY', 'NO LIFECYCLE', 'LEBRON JAMES']"],
  ['A2: any upper-case header', 'if (!LOG_HEADERS.includes(lit)) return false;', "if (!/^[A-Z][A-Z0-9'. -]*$/.test(lit)) return false;"],
  ['A2: bare detail accepted', '/^(?:out|[A-Za-z_.][A-Za-z0-9_.]*\\$detail)$/', '/^(?:out|(?:[A-Za-z_.][A-Za-z0-9_.]*\\$)?detail)$/'],
  ['A2: <obj>$out accepted', '/^(?:out|[A-Za-z_.][A-Za-z0-9_.]*\\$detail)$/', '/^(?:(?:[A-Za-z_.][A-Za-z0-9_.]*\\$)?out|[A-Za-z_.][A-Za-z0-9_.]*\\$detail)$/'],
  ['A2: nested $ chain accepted', '/^(?:out|[A-Za-z_.][A-Za-z0-9_.]*\\$detail)$/', '/^(?:out|[A-Za-z_.][A-Za-z0-9_.$]*\\$detail)$/'],
  ['A2: target end not anchored', '/^(?:out|[A-Za-z_.][A-Za-z0-9_.]*\\$detail)$/', '/^(?:out|[A-Za-z_.][A-Za-z0-9_.]*\\$detail)/'],
  ['A2: fixed = T accepted', '/^fixed\\s*=\\s*TRUE$/', '/^fixed\\s*=\\s*T(?:RUE)?$/'],
  ['A2: fixed = TRUE not required', "return args.slice(2).some((a) => /^fixed\\s*=\\s*TRUE$/.test(a.trim()));", 'return true;'],
  ['A2: target not checked', 'if (!LOG_HEADER_TARGET_RE.test(targetArg.trim())) return false;', ''],
  ['A2: str_detect allowed', "if (fnName !== 'grep' && fnName !== 'grepl') return false;", ''],
  // A3
  ['A3: any number (0.5 passes)', '\\s*=\\s*0L$/.test(a.trim())', '\\s*=\\s*[0-9.]+L?$/.test(a.trim())'],
  ['A3: double 0 passes', '\\s*=\\s*0L$/.test(a.trim())', '\\s*=\\s*0(?:\\.0*)?L?$/.test(a.trim())'],
  ['A3: increment not required', 'return incs > 0;', 'return true;'],
  ['A3: right-assignment and assign() ignored', '  if (rightOrAssign.test(after)) return false;\n', ''],
  ['A3: <- / <<- writes not read', '    if (leftWrite.test(rest)) return false;\n', ''],
  ['A3: statement-start = not read', '    if (atStatement && eqWrite.test(rest)) return false;\n', ''],
  ['A3: extra indexes not read', "(?:\\\\[\\\\[[^\\\\]\\\\n]*\\\\]\\\\]|\\\\[[^\\\\]\\\\n]*\\\\]|\\\\$[A-Za-z_.][A-Za-z0-9_.]*)*\\\\s*`;", "(?:\\\\[\\\\[[^\\\\]\\\\n]*\\\\]\\\\]|\\\\[[^\\\\]\\\\n]*\\\\]|\\\\$[A-Za-z_.][A-Za-z0-9_.]*)?\\\\s*`;"],
  ['A3: any integer increment', '\\\\s*\\\\+\\\\s*1L?\\\\s*(?:$|[;}])', '\\\\s*\\\\+\\\\s*\\\\d+L?\\\\s*(?:$|[;}])'],
    ['A3: trailing code after c() allowed', "if (!/^\\s*;?\\s*$/.test(text.slice(endIndex", "if (false && !/^\\s*;?\\s*$/.test(text.slice(endIndex"],
  ['A3: lhs may contain $', '/^\\s*([A-Za-z_.][A-Za-z0-9_.]*)\\s*<-\\s*$/', '/^\\s*([A-Za-z_.][A-Za-z0-9_.$]*)\\s*<-\\s*$/'],
  ['A3: assignment line not required', 'if (!head) return false;', 'if (!head) return true;'],
  // A4
  ['A4: expect_equal accepted', '(identical|expect_identical)\\s*\\(/g', '(identical|expect_identical|expect_equal|all\\.equal)\\s*\\(/g'],
  ['A4: identical outside if () accepted', "const ok = m[1] === 'identical' ? /\\bif\\s*\\(\\s*!?\\s*$/.test(lead) : /^\\s*$/.test(lead);", 'const ok = true;'],
  ['A4: if anywhere earlier on the line', '/\\bif\\s*\\(\\s*!?\\s*$/.test(lead)', '/\\bif\\s*\\(/.test(lead)'],
  ['A4: expect_identical anywhere on the line', ": /^\\s*$/.test(lead);", ': true;'],
  ['A4: argument count not checked', 'if (args.length !== 2) continue;', ''],
  ['A4: non-literal elements accepted', 'if (!vecArgs.every((a) => NUM_ARG_RE.test(a.trim()))) continue;', ''],
  // A5
  ['A5: only the first inner argument checked', 'const valueArgs = innerArgs.filter(', 'const valueArgs = innerArgs.slice(0, 1).filter('],
  ['A5: inner argument count not checked', 'outerArgs.length !== 2 || innerArgs.length !== 2', 'outerArgs.length !== 2'],
  ['A5: extra outer/inner arguments accepted', 'if (outerArgs.length !== 2 || innerArgs.length !== 2) return false;', ''],
  ['A5: 1 - clip (log-loss complement) treated as a rescale', '(!complement && /(?:[*/^]', '(/(?:[*/^]'],
  ['A5: arithmetic after the clip ignored', "|| /^[ \\t]*(?:[*/^]|[+-][ \\t]*\\.?\\d)/.test(after);", ';'],
  ['A5: arithmetic before the clip ignored', "(!complement && /(?:[*/^]|\\d[ \\t]*[+-])[ \\t]*$/.test(before))", 'false'],
  ['A5: rescaled clip accepted', 'if (epsClip && !rescaledClip) continue;', 'if (epsClip) continue;'],
  ['A5: stats::pnorm with literals accepted', "return !/(?<![A-Za-z0-9_.])\\.?\\d/.test(inner);", 'return true;'],
  ['A5: stats::plogis accepted', 'const STATS_PNORM_CALL_RE = /^(?:stats::)?pnorm\\s*\\(/;', 'const STATS_PNORM_CALL_RE = /^(?:stats::)?(?:pnorm|plogis)\\s*\\(/;'],
  ['A5: bare pnorm( prefix exempt as before #493', 'return !/[+\\-*/]/.test(t) || isLiteralFreeStatsPnorm(t);', 'return !/[+\\-*/]/.test(t) || /^pnorm\\s*\\(/.test(t) || isLiteralFreeStatsPnorm(t);'],
  ['A5: complement accepts any number ending in 1', '(?<![\\w.])1[ \\t]*-[ \\t]*$', '1[ \\t]*-[ \\t]*$'],
  ['A5: literal check skips leading-dot decimals', '(?<![A-Za-z0-9_.])\\.?\\d', '(?<![A-Za-z0-9_.])\\d'],
  ['A5: literal check skips digits after a letter or *', '(?<![A-Za-z0-9_.])\\.?\\d', '(?<![A-Za-z0-9_.*])\\.?\\d'],
  ['A5: any pkg::pnorm', '/^(?:stats::)?pnorm\\s*\\(/', '/^(?:[A-Za-z.]+::)?pnorm\\s*\\('],
  ['A5: whole call not required', 'if (!STATS_PNORM_CALL_RE.test(t) || !isWholeCall(t)) return false;', 'if (!STATS_PNORM_CALL_RE.test(t)) return false;'],
];

function main() {
  // Normalise line endings so a CRLF checkout matches the LF search texts.
  const source = readFileSync(GUARD, 'utf8').replace(/\r\n/g, '\n');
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
