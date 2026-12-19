#!/usr/bin/env node
/**
 * Mutation check for the kailot-harris/front-office#493 changes and the kailot-harris/front-office#492/#494
 * classifier in tools/check_fabrication_idioms.mjs.
 *
 * Each mutant loosens or reverses one #493 check in a temporary copy of the
 * guard, then runs tools/test_check_fabrication_idioms.mjs against that copy
 * (FAB_GUARD_UNDER_TEST). Every mutant must make the suite fail ("killed").
 * A mutant whose search text is no longer in the guard is reported as STALE
 * and also fails this script, so the list cannot rot silently.
 *
 * The suite is first run on the unmutated guard; if it fails there, the script
 * refuses to run the mutants.
 *
 * Usage: node tools/test_fabrication_guard_mutants.mjs   (about 30 minutes)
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
  // Classifier (kailot-harris/front-office#492, kailot-harris/front-office#494): each mutant lets one shape that is not
  // proven leave published_writer. The first group is the reviewer's list.
  ['C: proof always clean', 'result.published = reasons.length > 0;', 'result.published = false;'],
  ['C: sinks ignored', "for (const s of sinks) reasons.push(`${s.why} ${s.fn}() at line ${s.line}`);", ''],
  ['C: unknown target counts clean', "else if (w.verdict !== 'clean') reasons.push(", 'else if (false) reasons.push('],
  ['C: published target not a reason', "if (w.verdict === 'published') reasons.push(", 'if (false) reasons.push('],
  ['C: setwd rule off', "if (DIR_CHANGE_FNS.has(c.bare) && !isLocal(c)) reasons.push(", 'if (false) reasons.push('],
  ['C: local function result as target clean', "if (redefined(fn)) return 'unknown';", "if (redefined(fn)) return 'clean';"],
  ['C: undefined name clean', "      if (found.defs.length === 0) return 'unknown';\n      const key", "      if (found.defs.length === 0) return 'clean';\n      const key"],
  ['C: indirect writer use ignored', "reasons.push(`${name} used other than by a direct call at line ${lineAt(m.index)}`);", ''],
  ['C: hop limit returns clean', "if (raw.length === 0 || hops > MAX_RESOLVE_HOPS) return 'unknown';", "if (raw.length === 0 || hops > MAX_RESOLVE_HOPS) return 'clean';"],
  ['C: missing target without default clean', "verdict = spec.default ? 'clean' : 'unknown';", "verdict = 'clean';"],
  ['C: source() rule off', 'if (!vals || !vals.every((v) => fileExists(v))) {', 'if (false) {'],
  ['C: str2lang/evalq rule off', "if (CODE_TEXT_FNS.has(c.bare) && !isLocal(c)) reasons.push(", 'if (false) reasons.push('],
  ['C: file_copy dropped from WRITER_FORMALS', "  file_copy: { formals: ['path', 'new_path', 'overwrite'], target: 'new_path' },\n", ''],
  ['C: pair writer csv_path not checked', ", also: ['csv_path'] }", ' }'],
  ['C: taint by name off', 'if (ids.some(({ id }) => taintedNames.has(id) || extTainted(id))) return true;', ''],
  ['C: tempfile(tmpdir =) unchecked', "const dir = pick('tmpdir', '\\u0001tempdir');", "const dir = ['\\u0001tempdir'];"],
  ['C: extra arguments to a complete writer allowed', '(spec.complete && positional > spec.formals.length) || ', ''],
  // The fail-closed rules of the kailot-harris/front-office#494 review (M1-M7, S1-S3).
  ['M1: nested and member functions count as local', 'const localFns = new Set(fns.filter((f) => f.name && innermostScope(fns, f.start) === null).map((f) => f.name));', 'const localFns = new Set(fns.map((f) => f.looseName || f.name).filter(Boolean));'],
  ['M1: writer-named function literal ignored', 'if (n && guardedNames.has(n)) reasons.push(', 'if (false) reasons.push('],
  ['M1: pkg::name counts as local', 'const isLocal = (c) => c.name === c.bare && localFns.has(c.bare);', 'const isLocal = (c) => localFns.has(c.bare) || localFns.has(c.name);'],
  ['M2: ggsave(path =) not read', "target: 'filename', also: ['path'] }", "target: 'filename' }"],
  ['M3: shortened argument names read only for complete writers', 'const unmodelledName = args.some((x) => x.name && !exactNames.has(x.name)', 'const unmodelledName = spec.complete === true && args.some((x) => x.name && !exactNames.has(x.name)'],
  ['M4: unlisted builder clean', "if (vals === null) return 'unknown';", "if (vals === null) return 'clean';"],
  ['M4: unlisted sprintf %s value read as a digit', "if (p === '%s') opts = lv;", "if (p === '%s') opts = lv ?? ['0'];"],
  ['M4: unlisted glue piece dropped', "              if (opts === null) return null;\n            }\n            acc = capped", "              if (opts === null) opts = [''];\n            }\n            acc = capped"],
  ['M5: file_move dropped from WRITER_FORMALS', "  file_move: { formals: ['path', 'new_path'], target: 'new_path' },\n", ''],
  ['M6: names a sourced file sets stay clean', 'const extSet = (name) => envOpaque || extSets.has(name);', 'const extSet = (name) => false;'],
  ['M6: load() ignored', "let envOpaque = calls.some((c) => ['load', 'attach', 'list2env'].includes(c.bare));", 'let envOpaque = false;'],
  ['M6: sourced file that loads code ignored', '    if (parsed.loadsEnv) envOpaque = true;\n', ''],
  ['M6: replacement calls ignored', "    defs.push({ name: m[1], text: OPAQUE, start: m.index, scope: innermostScope(fns, m.index), replacement: true });\n", ''],
  ['M7: computed callee ignored', 'reasons.push(`a computed function is called at line ${lineAt(close)}`);', ''],
  ['M7/S3: obj$writer( and obj@writer( not writers', 'const writerKey = (c) => c.member ?? c.bare;', 'const writerKey = (c) => c.bare;'],
  ['S1: symlink source not checked', "'file.symlink': { formals: ['from', 'to'], target: 'to', also: ['from'] },", "'file.symlink': { formals: ['from', 'to'], target: 'to' },"],
  ['S2: do.call(setwd) ignored', 'const indirectNames = new Set([...writerNames, ...writingFns, ...DIR_CHANGE_FNS, ...CODE_TEXT_FNS]);', 'const indirectNames = new Set([...writerNames, ...writingFns]);'],
  ['S2: with_tempdir not a directory change', "'chdir', 'with_tempdir', 'local_tempdir']", "'chdir']"],
  ['C: sink dropped from the classifier-only writers', "  sink: { formals: ['file'], target: 'file', default: 'NULL' },\n", ''],
  // The closed world of the kailot-harris/front-office#494 round-2 review (N1-N11, A3).
  // N2 is mutated where it is decided (redefined()): the checks that use it in litVals(),
  // resolve() and the call check of g. back each other up.
  ['N1: builder parts looked up at offsets inside the target', 'const sub = (a) => litVals(a.text, pos + a.start, hops + 1, seen);', 'const sub = (a) => litVals(a.text, a.start, hops + 1, seen);'],
  ['N2: only a top-level function redefines a builder', 'const redefined = (n) => definedNames.has(n) || extSets.has(n) || judgedFns.has(n) || extFnsSeen.has(n);', 'const redefined = (n) => localFns.has(n);'],
  ['N3: a parent literal is clean', "return literalIsFolderParent(unquoteLiteral(raw)) ? 'unknown' : 'clean';", "return 'clean';"],
  ['N3: a parent built by a builder is clean', "return vals.some(literalIsFolderParent) ? 'unknown' : 'clean';", "return 'clean';"],
  ['N4: entry writer matches not checked', 'if (!calls.some((c) => c.openIdx === open && isWriterCall(c))) reasons.push(', 'if (false) reasons.push('],
  ['N4: entry cat() matches not checked', "if (!calls.some((c) => c.openIdx === open && writerKey(c) === 'cat')) reasons.push(", 'if (false) reasons.push('],
  ['N5: <<-, ->>, .GlobalEnv and unknown %op% allowed', '    if (!KNOWN_OPS.has(m[0])) reasons.push(`${m[0]} at line', '    if (false) reasons.push(`${m[0]} at line'],
  ['N5: local(envir =) allowed', "if (n === 'local' && c.args.some((a) => a.name === 'envir' || a.name === 'e')) {", 'if (false) {'],
  ['N6: a number tested by its first character', 'if (/^-?(?:\\d+\\.?\\d*|\\.\\d+)(?:[eE][+-]?\\d+)?L?$/.test(raw)', 'if (/^-?\\d/.test(raw)'],
  ['N6: a block value split on newlines', '      const left = statementLeft(im, end);\n      return resolve(inner.slice(end - left.length, end), pos + 1 + end - left.length, hops + 1, seen);', '      return resolve(lastStatement(inner), pos + 1, hops + 1, seen);'],
  ['N7: a directory change in a sourced file ignored', 'if (DIR_CHANGE_FNS.has(c.bare)) { reasons.push(`it changes the working directory', 'if (false) { reasons.push(`it changes the working directory'],
  ['N8: any sprintf conversion read as digits', "else if (p === '%d' || p === '%i') opts = lv ? (lv.every((x) => /^-?\\d+$/.test(x)) ? lv : null) : ['0'];\n              else opts = null;", "else opts = lv ?? ['0'];"],
  ['N8: width and precision on %s ignored', "if (p === '%s') opts = lv;", 'if (/s$/.test(p)) opts = lv;'],
  ['N8: %d of a listed non-integer taken as is', '(lv.every((x) => /^-?\\d+$/.test(x)) ? lv : null)', 'lv'],
  ['N9: do.call()/apply function not checked', 'if (!slot || !knownCallee(slot.text)) reasons.push(', 'if (false) reasons.push('],
  ['N10: a call to an unknown function allowed', 'if (!KNOWN_FNS.has(n)) { reasons.push(', 'if (false) { reasons.push('],
  ['N10: a call on an object allowed', 'if (c.member) { reasons.push(`${c.name}() ${at} is a call on an object', 'if (false) { reasons.push(`${c.name}() ${at} is a call on an object'],
  ['N11: file.link from side not checked', "'file.link': { formals: ['from', 'to'], target: 'to', also: ['from'] },", "'file.link': { formals: ['from', 'to'], target: 'to' },"],
  ['N11: ->> inside a function of a sourced file bound locally', "scope: m[0].startsWith('->>') ? null : innermostScope(fns, m.index) });", 'scope: innermostScope(fns, m.index) });'],
  ['A3: an unread sourced file allowed', 'if (t == null) { sourceReasons.push(', 'if (false) { sourceReasons.push('],
  ["A3: a sourced file's faults ignored", 'for (const x of j.reasons) sourceReasons.push(', 'for (const x of []) sourceReasons.push('],
  ['A3: a writer in a sourced file allowed', "if (WRITER_FORMALS[key] && (key !== 'cat' || c.args.some((a) => a.name === 'file'))) { reasons.push(`it calls the writer", 'if (false) { reasons.push(`it calls the writer'],
  ['A3: an unknown call in a sourced file allowed', 'reasons.push(`it calls ${c.name}(), a function the guard does not know`);', ''],
  ['A3: a method call in a sourced file allowed', 'if (c.member) { reasons.push(`it calls ${c.name}() on an object`); continue; }', ''],
  ['A3: <<- in a sourced file allowed', '    if (!KNOWN_OPS.has(m[0])) reasons.push(`it uses ${m[0]}`);', ''],
  ['A3: names a judged file sets stay clean', 'j.sets.forEach((n) => extSets.add(n));', ''],
  ['A3: an unread nested source allowed', 'if (t == null) { reasons.push(`it runs ${c.bare}() on a file the guard cannot read`); continue; }', ''],
  ['escape: a code escape in a literal target is read as text', "      if (hasCodeEscape(raw)) return 'unknown';\n", ''],
  ['escape: a code escape inside a builder is read as text', 'return hasCodeEscape(raw) ? null : [unquoteLiteral(raw)];', 'return [unquoteLiteral(raw)];'],
];

function main() {
  // Normalise line endings so a CRLF checkout matches the LF search texts.
  const source = readFileSync(GUARD, 'utf8').replace(/\r\n/g, '\n');
  const dir = mkdtempSync(join(tmpdir(), 'fo-fab-mutant-'));
  const target = join(dir, 'check_fabrication_idioms.mjs');
  let bad = 0;
  try {
    // Baseline: the unmutated guard must pass the suite, or no mutant result means anything.
    writeFileSync(target, source, 'utf8');
    const base = spawnSync(process.execPath, [SUITE], { env: { ...process.env, FAB_GUARD_UNDER_TEST: target }, encoding: 'utf8' });
    if (base.status !== 0) {
      console.error(`${base.stdout}${base.stderr}`);
      console.error('test_fabrication_guard_mutants: REFUSED (the suite fails on the unmutated guard)');
      process.exitCode = 1;
      return;
    }
    console.log('baseline ok: the suite passes on the unmutated guard');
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
