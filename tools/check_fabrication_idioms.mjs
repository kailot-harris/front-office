#!/usr/bin/env node
/**
 * Static veracity guard for R pipeline builders, stage scripts, and web data
 * writers (front-office#108, front-office#228).
 *
 * Scans R scripts under this repo's four read-only sport subtree mirrors
 * (`mlb/`, `nba/`, `nfl/`, `wnba/`, skipping `node_modules`, `.git`, `renv`,
 * and `archive`) selected by behavior:
 *   1. `published_writer`: calls any file writer in `WRITER_NAMES` (base and
 *      package writers, `file.copy`/`file.rename`, `ggsave`, the sport repos'
 *      atomic helpers) or `cat(file = )`, other than `writeBin`/`writeChar`
 *      into one whole `raw()`/`rawConnection()` call, in a file referencing `WEB_DATA_DIR`, `WEB_JSON_*`, or
 *      `web/public/data` (front-office#493).
 *      Since kailot-harris/front-office#492 such a file stays in the class
 *      unless classifyPublishedWriter() PROVES it clean. THE RULE (fail
 *      closed, kailot-harris/front-office#494): a file is dropped ONLY when
 *      every call and every binding form in it is one the classifier knows
 *      and has judged, and every write target is proven outside the
 *      published folder. The closed world is:
 *        - calls: the writers in WRITER_FORMALS (each target judged), the
 *          file's own top-level functions (bodies judged in place), the
 *          functions of a sourced file judged by the same rule, and the
 *          names in KNOWN_FNS (readers, path builders, pure maths, data and
 *          printing helpers, apply calls naming such a function), each only
 *          while nothing in the file or a sourced file redefines it;
 *        - bindings: `<-`, `=`, `->`, for loops and function parameters,
 *          looked up in lexical scope at the point of use;
 *        - source(): only of a literal path to a file of the sport that the
 *          guard reads and judges by the same rule (no writes, no directory
 *          change, known calls only);
 *        - every writer call main's entry sees (WRITER_CALL_RE, cat(file =))
 *          is a call the classifier judged.
 *      Anything else (an unknown function, a call on an object, with(),
 *      assign(), eval(), `<<-`, `->>`, `.GlobalEnv`, an environment, an
 *      unknown %op%, a directory change, an unread sourced file, a target
 *      that is the folder's parent) keeps the file scanned. Merely reading a
 *      published file (fromJSON, readRDS, file.exists, ...) does not make a
 *      file a published writer. Assumed, not proven: a package function
 *      (`pkg::name`, or attached by library()) does what its name says in
 *      KNOWN_FNS. Dropped by decision (kailot-harris/front-office#491): a
 *      raw string holding quotes (r"(["'])"), which the string masking does
 *      not read, may hide a call. Long chains of reverse assignments take
 *      quadratic time.
 *   2. `pipeline_stage`: any R script sourced or run by `run_full_pipeline.R`
 *      (including via `pipeline_stages.R`).
 *   3. `build_or_export_floor`: any `build_*.R` or `export_*.R` filename floor.
 *
 * Checks for four classes of synthetic data fabrication idioms:
 *   1. `unreviewed_rng`: RNG calls (`runif(`, `rnorm(`, `sample(`, etc.) outside
 *      reviewed allow-list entries (which must also carry `set.seed(` in-file).
 *   2. `player_name_override`: Player-name literal conditional overrides
 *      (`grepl("<Player Name>"`, `str_detect(..., "<Player Name>")`, or
 *      `player_name == "<Player Name>"`), not one of the two `LOG_HEADERS`
 *      grepped with `fixed = TRUE` in runner output `out` or a gate's `<obj>$detail`.
 *   3. `affine_clamp_formula`: `clamp(` calls or nested `pmin`/`pmax` clamps
 *      combining arithmetic/weights (excluding pure literal-epsilon clips of a
 *      value or of one whole literal-free `pnorm()`/`stats::pnorm()` call, not
 *      rescaled on the same line, and nonparametric `percent_rank(` scalers).
 *   4. `hardcoded_metric_vector`: Hard-coded `tribble(` tables or numeric
 *      vector literals `c(num, num, num, ...)` (outside `%in% c(...)` filters,
 *      `0L` counters only ever incremented by `+ 1L` afterwards, and the literal expected value of
 *      `if (!identical(x, c(...)))` / `expect_identical(x, c(...))`).
 *
 * Files may be excluded only via explicit reason-annotated entries in
 * `exclusions` inside `tools/fabrication_guard_allowlist.json`.
 *
 * R `#` comments are stripped in-place (preserving line numbers and `#` inside
 * quoted strings) so explanatory comments never false-trigger.
 *
 * Never writes inside `mlb/`, `nba/`, `nfl/`, or `wnba/` — those are managed
 * exclusively via subtree syncs.
 *
 * Usage:
 *   node tools/check_fabrication_idioms.mjs [--root <dir>] [--allowlist <path>]
 *
 * Environment overrides (used by tests):
 *   FABRICATION_GUARD_ROOT       Root directory containing sport subtrees
 *   FABRICATION_GUARD_ALLOWLIST  Path to JSON allow-list file
 *
 * Exit codes:
 *   0 = clean (all hits covered by reviewed allow-list entries)
 *   1 = unreviewed fabrication idiom(s) or malformed configuration/allow-list
 */

import { readFileSync, readdirSync, existsSync, realpathSync } from 'node:fs';
import { join, dirname, relative, resolve, isAbsolute, resolve as resolvePath } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const DEFAULT_ROOT = join(__dirname, '..');
const DEFAULT_ALLOWLIST = join(__dirname, 'fabrication_guard_allowlist.json');

export const SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
export const SKIP_DIRS = new Set(['node_modules', '.git', 'renv', 'archive']);
export const TARGET_FILE_RE = /^(build_|export_).*\.R$/i;
// front-office#493: every way an R file writes a file. A file is a
// published_writer when it calls one of these (other than into memory, see
// isInMemoryWrite) and names a published path anywhere in the file.
export const WRITER_NAMES = [
  'write_json', 'writeLines', 'saveRDS', 'write', 'write.csv', 'write.csv2', 'write.table',
  'write_csv', 'write_lines', 'write_file', 'write_rds', 'fwrite', 'file.copy', 'file.rename',
  'file.append', 'file.symlink', 'file_copy', 'file_move', 'writeBin', 'writeChar', 'ggsave',
  'save', 'write_yaml',
  // Atomic helpers in each sport's R/atomic_write.R.
  'write_atomic', 'write_rds_atomic', 'write_json_atomic', 'write_lines_atomic', 'write_csv_atomic',
  'append_csv_rows_atomic', 'write_prediction_log_atomic', 'write_rds_csv_pair_atomic',
];
const escapeRe = (x) => x.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
// Same lookbehind as before #493, so `obj$write_json(` and `self$saveRDS(`
// still count as writes (fail closed).
export function buildWriterCallRe(names) {
  return new RegExp(
    `(?<![A-Za-z0-9_.])(${[...names].sort((a, b) => b.length - a.length).map(escapeRe).join('|')})\\s*\\(`
  );
}
export const WRITER_CALL_RE = buildWriterCallRe(WRITER_NAMES);
// cat() writes a file only with a file = argument.
const CAT_CALL_RE = /(?<![A-Za-z0-9_.])cat\s*\(/g;
// writeBin()/writeChar() into raw() or a rawConnection() return bytes in memory.
const IN_MEMORY_TARGET_RE = /^(?:con\s*=\s*)?(?:base::)?(?:raw|rawConnection)\s*\(/;
export const PUBLISHED_TARGET_RE = /\bWEB_DATA_DIR\b|\bWEB_JSON_[A-Z0-9_]+\b|web[/\\]+public[/\\]+data|file\.path\([^)]*['"]web['"][^)]*['"]public['"][^)]*['"]data['"]/i;
const R_SCRIPT_REF_RE = /['"]([A-Za-z0-9_./-]+\.R)['"]/g;

export const RULES = {
  UNREVIEWED_RNG: 'unreviewed_rng',
  PLAYER_NAME_OVERRIDE: 'player_name_override',
  AFFINE_CLAMP_FORMULA: 'affine_clamp_formula',
  HARDCODED_METRIC_VECTOR: 'hardcoded_metric_vector',
};

const VALID_RULES = new Set(Object.values(RULES));

const PBP_EVENT_LITERAL_RE = /^(?:Free Throw|Shooting Foul|Turnover|Overturned|Coach's Challenge|Jump Ball|Technical Foul|Flagrant Foul|Timeout|Rebound|Three Point|Two Point|Semifinals|Finals|Quarterfinals|Confirmed|Tentative|Guaranteed)$/i;
const PLAYER_VAR_HINT_RE = /(?:player|athlete|full_name|display_name|passer|rusher|receiver|batter|pitcher)/i;
const PLAYER_FIELD_RE = /\b(?:player_name|athlete_name|athlete_display_name|passer_player_name|rusher_player_name|receiver_player_name|batter_name|pitcher_name|player|full_name)\b/;
const CAP_NAME_LITERAL_RE = /^[A-Z][A-Za-z'.-]*(?:\s+(?:[A-Z][A-Za-z'.-]*|de|da|del|van|von|la|Jr\.|Sr\.|II|III|IV)){0,3}$/;
const REGEX_META_RE = /[\\^$|[\](){}*+?,=<>]/;
const NUM_ARG_RE = /^(?:(?:[A-Za-z_][A-Za-z0-9_.]*|["'][^"']+["'])\s*=\s*)?-?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?L?$/;
// #493: the two log headers the real tree searches for, and the two target
// shapes it searches them in: runner output `out` and a gate result's
// `<obj>$detail`.
export const LOG_HEADERS = ['TEST SUITE SUMMARY', 'NO LIFECYCLE'];
const LOG_HEADER_TARGET_RE = /^(?:out|[A-Za-z_.][A-Za-z0-9_.]*\$detail)$/;

function isFixedLogHeaderSearch(fnName, lit, targetArg, args) {
  if (fnName !== 'grep' && fnName !== 'grepl') return false;
  if (!LOG_HEADERS.includes(lit)) return false;
  if (!LOG_HEADER_TARGET_RE.test(targetArg.trim())) return false;
  return args.slice(2).some((a) => /^fixed\s*=\s*TRUE$/.test(a.trim()));
}
const EPS_LOW_RE =/^(?:1e-\d+|eps)$/i;
const EPS_HIGH_RE = /^1\s*-\s*(?:1e-\d+|eps)$/i;

/**
 * Replaces R `#` comments with spaces while preserving line structure and
 * keeping `#` characters inside single-quoted, double-quoted, or backticked
 * literals intact.
 */
export function stripRCommentsPreserveLines(source) {
  const out = [];
  let inQuote = null;
  let inComment = false;

  for (let i = 0; i < source.length; i += 1) {
    const ch = source[i];

    if (inComment) {
      if (ch === '\n') {
        inComment = false;
        out.push('\n');
      } else if (ch === '\r') {
        out.push('\r');
      } else {
        out.push(' ');
      }
      continue;
    }

    if (inQuote !== null) {
      out.push(ch);
      if (ch === '\\' && i + 1 < source.length) {
        out.push(source[i + 1]);
        i += 1;
        continue;
      }
      if (ch === inQuote) {
        inQuote = null;
      }
      continue;
    }

    if (ch === '"' || ch === "'" || ch === '`') {
      inQuote = ch;
      out.push(ch);
      continue;
    }

    if (ch === '#') {
      inComment = true;
      out.push(' ');
      continue;
    }

    out.push(ch);
  }

  return out.join('');
}

function lineNumberAt(text, index) {
  let line = 1;
  for (let i = 0; i < index; i += 1) {
    if (text.charCodeAt(i) === 10) line += 1;
  }
  return line;
}

/**
 * Extracts a balanced `(...)` slice starting at the opening `(` index.
 * Returns `{ text, endIndex }` or null if unbalanced.
 */
function extractBalancedParens(text, openParenIdx) {
  if (text[openParenIdx] !== '(') return null;
  let depth = 0;
  let inQuote = null;

  for (let i = openParenIdx; i < text.length; i += 1) {
    const ch = text[i];
    if (inQuote !== null) {
      if (ch === '\\' && i + 1 < text.length) {
        i += 1;
        continue;
      }
      if (ch === inQuote) inQuote = null;
      continue;
    }
    if (ch === '"' || ch === "'" || ch === '`') {
      inQuote = ch;
      continue;
    }
    if (ch === '(') depth += 1;
    else if (ch === ')') {
      depth -= 1;
      if (depth === 0) {
        return { text: text.slice(openParenIdx, i + 1), endIndex: i + 1 };
      }
    }
  }
  return null;
}

/** Splits top-level comma-separated arguments inside `(...)` (without outer parens). */
function splitTopLevelArgs(innerText) {
  const args = [];
  let depth = 0;
  let inQuote = null;
  let start = 0;

  for (let i = 0; i < innerText.length; i += 1) {
    const ch = innerText[i];
    if (inQuote !== null) {
      if (ch === '\\' && i + 1 < innerText.length) {
        i += 1;
        continue;
      }
      if (ch === inQuote) inQuote = null;
      continue;
    }
    if (ch === '"' || ch === "'" || ch === '`') {
      inQuote = ch;
      continue;
    }
    if (ch === '(' || ch === '[' || ch === '{') depth += 1;
    else if (ch === ')' || ch === ']' || ch === '}') depth -= 1;
    else if (ch === ',' && depth === 0) {
      args.push(innerText.slice(start, i).trim());
      start = i + 1;
    }
  }
  const tail = innerText.slice(start).trim();
  if (tail.length > 0 || args.length > 0) args.push(tail);
  return args;
}

function unquoteLiteral(expr) {
  const trimmed = expr.trim();
  if (trimmed.length < 2) return null;
  const quote = trimmed[0];
  if ((quote !== '"' && quote !== "'") || trimmed[trimmed.length - 1] !== quote) {
    return null;
  }
  return trimmed.slice(1, -1);
}

function collapseSnippet(text, maxLen = 160) {
  const collapsed = text.replace(/\s+/g, ' ').trim();
  return collapsed.length > maxLen ? `${collapsed.slice(0, maxLen - 3)}...` : collapsed;
}

function detectUnreviewedRng(relPath, stripped, rawLines) {
  const findings = [];
  const re = /(?<![A-Za-z0-9_.])(runif|rnorm|rbinom|rpois|rexp|rgamma|sample\.int|sample)\s*\(/g;

  for (const m of stripped.matchAll(re)) {
    const line = lineNumberAt(stripped, m.index);
    const openIdx = stripped.indexOf('(', m.index);
    const call = extractBalancedParens(stripped, openIdx);
    const matchText = call
      ? collapseSnippet(`${m[1]}${call.text}`, 300)
      : collapseSnippet(stripped.slice(m.index, m.index + 80), 300);
    const rawLine = (rawLines[line - 1] ?? '').trim();
    findings.push({
      file: relPath,
      line,
      rule: RULES.UNREVIEWED_RNG,
      match: matchText,
      context: rawLine,
    });
  }
  return findings;
}

function detectPlayerNameOverrides(relPath, stripped, rawLines) {
  const findings = [];
  const seenLines = new Set();

  const callRe = /(?<![A-Za-z0-9_.])(grepl|grep|str_detect)\s*\(/g;
  for (const m of stripped.matchAll(callRe)) {
    const fnName = m[1];
    const openIdx = stripped.indexOf('(', m.index);
    const call = extractBalancedParens(stripped, openIdx);
    if (!call) continue;

    const args = splitTopLevelArgs(call.text.slice(1, -1));
    if (args.length < 2) continue;

    const rawPatternArg = fnName === 'str_detect' ? args[1] : args[0];
    const rawTargetArg = fnName === 'str_detect' ? args[0] : args[1];
    const patternArg = rawPatternArg.replace(/^(?:pattern|x|string)\s*=\s*/, '');
    const targetArg = rawTargetArg.replace(/^(?:pattern|x|string)\s*=\s*/, '');
    const lit = unquoteLiteral(patternArg);
    if (!lit) continue;
    if (REGEX_META_RE.test(lit) || !CAP_NAME_LITERAL_RE.test(lit)) continue;

    // An upper-case log header searched with fixed = TRUE in runner output or
    // a gate's detail text (`grep("TEST SUITE SUMMARY", out, fixed = TRUE)`,
    // `grepl("NO LIFECYCLE", F4$detail, fixed = TRUE)`) is not a name (#493).
    if (isFixedLogHeaderSearch(fnName, lit, targetArg, args)) {
      continue;
    }
    if (!PLAYER_VAR_HINT_RE.test(targetArg) && PBP_EVENT_LITERAL_RE.test(lit)) {
      continue;
    }

    const line = lineNumberAt(stripped, m.index);
    seenLines.add(`${line}:${m.index}`);
    findings.push({
      file: relPath,
      line,
      rule: RULES.PLAYER_NAME_OVERRIDE,
      match: collapseSnippet(`${fnName}${call.text}`, 300),
      context: (rawLines[line - 1] ?? '').trim(),
    });
  }

  const eqPatterns = [
    new RegExp(`${PLAYER_FIELD_RE.source}\\s*(?:==|!=)\\s*(["'])([A-Z][A-Za-z'.-]*(?:\\s+[A-Za-z'.-]+){0,3})\\1`, 'g'),
    new RegExp(`(["'])([A-Z][A-Za-z'.-]*(?:\\s+[A-Za-z'.-]+){0,3})\\1\\s*(?:==|!=)\\s*${PLAYER_FIELD_RE.source}`, 'g'),
    new RegExp(`${PLAYER_FIELD_RE.source}\\s*%in%\\s*c\\([^)]*(["'])([A-Z][A-Za-z'.-]*(?:\\s+[A-Za-z'.-]+){0,3})\\1`, 'g'),
  ];

  for (const re of eqPatterns) {
    for (const m of stripped.matchAll(re)) {
      const line = lineNumberAt(stripped, m.index);
      const key = `${line}:${m.index}`;
      if (seenLines.has(key)) continue;
      seenLines.add(key);
      findings.push({
        file: relPath,
        line,
        rule: RULES.PLAYER_NAME_OVERRIDE,
        match: collapseSnippet(m[0], 300),
        context: (rawLines[line - 1] ?? '').trim(),
      });
    }
  }

  return findings;
}

// #493: a clipped value with arithmetic is exempt only as one whole
// `pnorm(...)` / `stats::pnorm(...)` call whose argument has no numeric literal
// (a ratio of names, as in `stats::pnorm(predicted_margin / sigma)`). Before
// #493 any argument starting `pnorm(` was exempt, typed-in coefficients too.
const STATS_PNORM_CALL_RE = /^(?:stats::)?pnorm\s*\(/;

function isWholeCall(text) {
  const open = text.indexOf('(');
  const call = open >= 0 ? extractBalancedParens(text, open) : null;
  return Boolean(call) && call.endIndex === text.length;
}

function isLiteralFreeStatsPnorm(t) {
  if (!STATS_PNORM_CALL_RE.test(t) || !isWholeCall(t)) return false;
  const inner = t.slice(t.indexOf('(') + 1, -1);
  return !/(?<![A-Za-z0-9_.])\.?\d/.test(inner);
}

function isPureProbabilityEpsilonClip(outerArgs, innerArgs) {
  // #493: exactly a value and two bounds; a third argument may carry a formula.
  if (outerArgs.length !== 2 || innerArgs.length !== 2) return false;
  const allArgs = [...outerArgs, ...innerArgs];
  const hasLowEps = allArgs.some((a) => EPS_LOW_RE.test(a.trim()));
  const hasHighEps = allArgs.some((a) => EPS_HIGH_RE.test(a.trim()));
  if (!hasLowEps || !hasHighEps) return false;

  const valueArgs = innerArgs.filter((a) => {
    const t = a.trim();
    return !EPS_LOW_RE.test(t) && !EPS_HIGH_RE.test(t);
  });
  return valueArgs.every((a) => {
    const t = a.trim();
    return !/[+\-*/]/.test(t) || isLiteralFreeStatsPnorm(t);
  });
}

// #493: `0.25 + 0.5 * pmin(pmax(p, 1e-6), 1 - 1e-6)` rescales the clip, so the
// exemption does not apply when a multiplier or a numeric shift touches the call.
function hasArithmeticAround(text, start, end) {
  const before = text.slice(Math.max(0, start - 40), start);
  const after = text.slice(end, end + 40);
  // Same line only. `1 - pmin(...)` (a complement, as in log loss) is not a rescale.
  const complement = /(?<![\w.])1[ \t]*-[ \t]*$/.test(before);
  return (!complement && /(?:[*/^]|\d[ \t]*[+-])[ \t]*$/.test(before)) || /^[ \t]*(?:[*/^]|[+-][ \t]*\.?\d)/.test(after);
}

function detectAffineClamps(relPath, stripped, rawLines) {
  const findings = [];

  const clampRe = /(?<![A-Za-z0-9_.])clamp\s*\(/g;
  for (const m of stripped.matchAll(clampRe)) {
    const line = lineNumberAt(stripped, m.index);
    const openIdx = stripped.indexOf('(', m.index);
    const call = extractBalancedParens(stripped, openIdx);
    findings.push({
      file: relPath,
      line,
      rule: RULES.AFFINE_CLAMP_FORMULA,
      match: collapseSnippet(call ? `clamp${call.text}` : m[0], 300),
      context: (rawLines[line - 1] ?? '').trim(),
    });
  }

  const pmRe = /(?<![A-Za-z0-9_.])(pmin|pmax)\s*\(/g;
  let lastAcceptedEnd = -1;
  for (const m of stripped.matchAll(pmRe)) {
    if (m.index < lastAcceptedEnd) continue;

    const outerFn = m[1];
    const innerFn = outerFn === 'pmin' ? 'pmax' : 'pmin';
    const openIdx = stripped.indexOf('(', m.index);
    const call = extractBalancedParens(stripped, openIdx);
    if (!call) continue;

    const innerMatch = new RegExp(`(?<![A-Za-z0-9_.])${innerFn}\\s*\\(`).exec(call.text.slice(1, -1));
    if (!innerMatch) continue;

    const outerArgs = splitTopLevelArgs(call.text.slice(1, -1));
    const innerOpenRelative = call.text.slice(1, -1).indexOf('(', innerMatch.index);
    const innerCall = extractBalancedParens(call.text.slice(1, -1), innerOpenRelative);
    const innerArgs = innerCall ? splitTopLevelArgs(innerCall.text.slice(1, -1)) : [];

    if (/\bpercent_rank\s*\(/.test(call.text)) continue;
    const epsClip = isPureProbabilityEpsilonClip(outerArgs, innerArgs);
    const rescaledClip = epsClip && hasArithmeticAround(stripped, m.index, call.endIndex);
    if (epsClip && !rescaledClip) continue;

    // Strip epsilon upper-bound pattern `1 - 1e-6` and unary minus on numeric
    // literals (e.g. `pmax(-4, pmin(4, x))`) before testing for arithmetic.
    const bodyForArith = call.text
      .slice(1, -1)
      .replace(/1\s*-\s*(?:1e-\d+|eps)\b/gi, '')
      .replace(/(^|[(\[,=+\-*/])\s*-(?=\s*(?:\d|\.\d))/g, '$1');
    if (!/[+\-*/]/.test(bodyForArith) && !rescaledClip) continue;

    const line = lineNumberAt(stripped, m.index);
    lastAcceptedEnd = call.endIndex;
    findings.push({
      file: relPath,
      line,
      rule: RULES.AFFINE_CLAMP_FORMULA,
      match: collapseSnippet(`${outerFn}${call.text}`, 300),
      context: (rawLines[line - 1] ?? '').trim(),
    });
  }

  return findings;
}

// #493: `counts <- c(live = 0L, season_final = 0L, archived = 0L)` on its own
// line, every element an integer 0L, and the file later increments it
// (`counts[[lc]] <- counts[[lc]] + 1L`). A counter, not a typed-in metric.
function isZeroCounterInit(text, cIndex, endIndex, args) {
  if (args.length === 0 || !args.every((a) => /^[A-Za-z_.][A-Za-z0-9_.]*\s*=\s*0L$/.test(a.trim()))) return false;
  const lineStart = text.lastIndexOf('\n', cIndex - 1) + 1;
  const head = /^\s*([A-Za-z_.][A-Za-z0-9_.]*)\s*<-\s*$/.exec(text.slice(lineStart, cIndex));
  if (!head) return false;
  const lineEnd = text.indexOf('\n', endIndex);
  if (!/^\s*;?\s*$/.test(text.slice(endIndex, lineEnd < 0 ? text.length : lineEnd))) return false;
  const v = escapeRe(head[1]);
  // After the c(...), every write to NAME must be a statement-start
  // `NAME[[i]] <- NAME[[i]] + 1L`. Any other write disqualifies, at any
  // position on a line: `<-`, `<<-`, `->`, `->>`, extra indexes, a
  // statement-start `=`, and `assign("NAME", ...)`. Earlier code (another
  // function's NAME) is not read.
  const after = text.slice(endIndex);
  const rightOrAssign = new RegExp(`->>?\\s*${v}(?![A-Za-z0-9_.])|\\bassign\\s*\\(\\s*["']${v}["']`);
  if (rightOrAssign.test(after)) return false;
  const inc = new RegExp(`^${v}\\[\\[?([^\\]\\n]+)\\]\\]?\\s*<-\\s*${v}\\[\\[?\\1\\]\\]?\\s*\\+\\s*1L?\\s*(?:$|[;}])`, 'm');
  const target = `${v}\\s*(?:\\[\\[[^\\]\\n]*\\]\\]|\\[[^\\]\\n]*\\]|\\$[A-Za-z_.][A-Za-z0-9_.]*)*\\s*`;
  const leftWrite = new RegExp(`^${target}<<?-`);
  const eqWrite = new RegExp(`^${target}=(?!=)`);
  const occ = new RegExp(`(?<![A-Za-z0-9_.$@])${v}(?![A-Za-z0-9_.])`, 'g');
  let incs = 0;
  let skipUntil = 0;
  for (const a of after.matchAll(occ)) {
    if (a.index < skipUntil) continue;
    const ls = after.lastIndexOf('\n', a.index - 1) + 1;
    const lead = after.slice(ls, a.index);
    const rest = after.slice(a.index);
    const atStatement = /^[\s;{]*$/.test(lead) || /;\s*$/.test(lead);
    const m = atStatement ? inc.exec(rest) : null;
    if (m && m.index === 0) { incs += 1; skipUntil = a.index + m[0].length; continue; }
    if (leftWrite.test(rest)) return false;
    if (atStatement && eqWrite.test(rest)) return false;
  }
  return incs > 0;
}

// #493: a numeric vector that is the whole second argument of
// `if (!identical(x, c(...)))` or of a statement `expect_identical(x, c(...))`:
// a contract check or test expectation. Returns the start index of each such c(.
function identicalExpectationVectors(text) {
  const starts = new Set();
  const re = /(?<![A-Za-z0-9_.$@:])(identical|expect_identical)\s*\(/g;
  for (const m of text.matchAll(re)) {
    const lineStart = text.lastIndexOf('\n', m.index - 1) + 1;
    const lead = text.slice(lineStart, m.index);
    const ok = m[1] === 'identical' ? /\bif\s*\(\s*!?\s*$/.test(lead) : /^\s*$/.test(lead);
    if (!ok) continue;
    const open = text.indexOf('(', m.index + m[1].length);
    const call = extractBalancedParens(text, open);
    if (!call) continue;
    const inner = call.text.slice(1, -1);
    const args = splitTopLevelArgs(inner);
    if (args.length !== 2) continue;
    const last = args[1];
    if (!/^c\s*\(/.test(last) || !isWholeCall(last)) continue;
    const vecArgs = splitTopLevelArgs(last.slice(last.indexOf('(') + 1, -1));
    if (!vecArgs.every((a) => NUM_ARG_RE.test(a.trim()))) continue;
    const rel = inner.lastIndexOf(last);
    starts.add(open + 1 + rel);
  }
  return starts;
}

function detectHardcodedMetricVectors(relPath, stripped, rawLines) {
  const findings = [];

  const tribbleRe = /(?<![A-Za-z0-9_.])(?:tibble::)?tribble\s*\(/g;
  for (const m of stripped.matchAll(tribbleRe)) {
    const line = lineNumberAt(stripped, m.index);
    const openIdx = stripped.indexOf('(', m.index);
    const call = extractBalancedParens(stripped, openIdx);
    const snippet = call ? `${m[0].replace(/\s*\($/, '')}${call.text}` : m[0];
    findings.push({
      file: relPath,
      line,
      rule: RULES.HARDCODED_METRIC_VECTOR,
      match: collapseSnippet(snippet, 300),
      context: (rawLines[line - 1] ?? '').trim(),
    });
  }

  const expectations = identicalExpectationVectors(stripped);
  const vecRe = /(?<![A-Za-z0-9_.])c\s*\(/g;
  for (const m of stripped.matchAll(vecRe)) {
    // Skip `%in% c(...)` membership filter predicates.
    const prefix = stripped.slice(Math.max(0, m.index - 20), m.index);
    if (/%in%\s*$/.test(prefix)) continue;

    const openIdx = stripped.indexOf('(', m.index);
    const call = extractBalancedParens(stripped, openIdx);
    if (!call) continue;

    const args = splitTopLevelArgs(call.text.slice(1, -1));
    const numCount = args.filter((a) => NUM_ARG_RE.test(a.trim())).length;
    if (numCount < 3) continue;
    if (isZeroCounterInit(stripped, m.index, call.endIndex, args)) continue;
    if (expectations.has(m.index)) continue;

    const line = lineNumberAt(stripped, m.index);
    findings.push({
      file: relPath,
      line,
      rule: RULES.HARDCODED_METRIC_VECTOR,
      match: collapseSnippet(`c${call.text}`, 300),
      context: (rawLines[line - 1] ?? '').trim(),
    });
  }

  return findings;
}

/**
 * Loads and validates `tools/fabrication_guard_allowlist.json`.
 * Rejects missing justification, invalid rule names, or wildcard catch-alls.
 */
export function loadAllowlist(allowlistPath) {
  const raw = readFileSync(allowlistPath, 'utf8');
  const parsed = JSON.parse(raw);
  const rawEntries = Array.isArray(parsed) ? parsed : parsed?.entries;
  if (!Array.isArray(rawEntries)) {
    throw new Error(`Allow-list at ${allowlistPath} must contain an 'entries' array.`);
  }

  const entries = rawEntries.map((entry, idx) => {
    if (!entry || typeof entry !== 'object') {
      throw new Error(`Allow-list entry #${idx} must be an object.`);
    }
    const file = typeof entry.file === 'string' ? entry.file.replace(/\\/g, '/').trim() : '';
    const rule = typeof entry.rule === 'string' ? entry.rule.trim() : '';
    const pattern = typeof entry.pattern === 'string' ? entry.pattern : '';
    const justification = typeof entry.justification === 'string' ? entry.justification.trim() : '';

    if (!file || file.includes('*')) {
      throw new Error(`Allow-list entry #${idx} must specify an exact relative 'file' path (no wildcards).`);
    }
    if (!VALID_RULES.has(rule)) {
      throw new Error(`Allow-list entry #${idx} (${file}) has invalid rule '${rule}'.`);
    }
    if (pattern.trim().length < 5 || /^(\.\*|\.\+|\\s\*)$/.test(pattern.trim())) {
      throw new Error(`Allow-list entry #${idx} (${file}) must provide a concrete, non-wildcard 'pattern'.`);
    }
    if (justification.length < 15 || /[\r\n]/.test(justification) || /^(todo|tbd|fixme)$/i.test(justification)) {
      throw new Error(`Allow-list entry #${idx} (${file}) must include a concrete one-line 'justification'.`);
    }

    let regex;
    try {
      regex = new RegExp(pattern);
    } catch (err) {
      throw new Error(`Allow-list entry #${idx} (${file}) has invalid regex '${pattern}': ${err.message}`);
    }

    return { file, rule, pattern, justification, regex };
  });

  const rawExclusions = Array.isArray(parsed?.exclusions) ? parsed.exclusions : [];
  const exclusions = rawExclusions.map((excl, idx) => {
    if (!excl || typeof excl !== 'object') {
      throw new Error(`Allow-list exclusion #${idx} must be an object.`);
    }
    const file = typeof excl.file === 'string' ? excl.file.replace(/\\/g, '/').trim() : '';
    const justification = typeof excl.justification === 'string' ? excl.justification.trim() : '';

    if (!file || file.includes('*')) {
      throw new Error(`Allow-list exclusion #${idx} must specify an exact relative 'file' path (no wildcards).`);
    }
    if (justification.length < 15 || /[\r\n]/.test(justification) || /^(todo|tbd|fixme)$/i.test(justification)) {
      throw new Error(`Allow-list exclusion #${idx} (${file}) must include a concrete one-line 'justification'.`);
    }

    return { file, justification };
  });

  return { entries, exclusions };
}

/** Scans a single R file and returns raw (pre-allowlist) findings plus seed status. */
function isInMemoryWrite(name, args) {
  if (name !== 'writeBin' && name !== 'writeChar') return false;
  const named = args.find((a) => /^con\s*=/.test(a.trim()));
  const positional = args.filter((a) => !/^[A-Za-z_.][A-Za-z0-9_.]*\s*=(?!=)/.test(a.trim()));
  const target = named ?? positional[1];
  if (target === undefined) return false;
  const t = target.trim().replace(/^con\s*=\s*/, '');
  return IN_MEMORY_TARGET_RE.test(t) && isWholeCall(t);
}

/**
 * True when comment-stripped R text calls a file writer (front-office#493).
 * Fails closed: a call whose parentheses cannot be read counts as a write.
 */
export function hasFileWriterCall(stripped) {
  const re = new RegExp(WRITER_CALL_RE.source, 'g');
  for (const m of stripped.matchAll(re)) {
    const call = extractBalancedParens(stripped, stripped.indexOf('(', m.index + m[1].length));
    if (!call) return true;
    if (!isInMemoryWrite(m[1], splitTopLevelArgs(call.text.slice(1, -1)))) return true;
  }
  for (const m of stripped.matchAll(CAT_CALL_RE)) {
    const call = extractBalancedParens(stripped, stripped.indexOf('(', m.index));
    if (!call) return true;
    if (splitTopLevelArgs(call.text.slice(1, -1)).some((a) => /^file\s*=/.test(a.trim()))) return true;
  }
  return false;
}

export function scanFile(absPath, relPath) {
  const raw = readFileSync(absPath, 'utf8');
  const rawLines = raw.split(/\r?\n/);
  const stripped = stripRCommentsPreserveLines(raw);
  const hasSetSeed = /(?<![A-Za-z0-9_.])set\.seed\s*\(/.test(stripped);

  const findings = [
    ...detectUnreviewedRng(relPath, stripped, rawLines),
    ...detectPlayerNameOverrides(relPath, stripped, rawLines),
    ...detectAffineClamps(relPath, stripped, rawLines),
    ...detectHardcodedMetricVectors(relPath, stripped, rawLines),
  ];

  return { findings, hasSetSeed };
}

// ---------------------------------------------------------------------------
// published_writer classification by write TARGET (kailot-harris/front-office#492)
// ---------------------------------------------------------------------------
//
// Fail closed by inversion: a file that names the published folder leaves the
// class only when it is PROVEN clean. Anything the classifier does not fully
// understand keeps it scanned. On the comment-stripped source:
//
//   a. Taint. An expression is "published" when its text matches
//      PUBLISHED_TARGET_RE, a string literal in it is the folder once
//      normalised (backslashes to `/`, `./` and `x/..` collapsed), its literal
//      parts joined through file.path/here/fs::path/paste0/paste/str_c are the
//      folder, or it uses a variable with a published definition. Text inside a
//      READER call (fromJSON, readRDS, file.exists, ...) does not taint; every
//      other call passes taint on (a local function, an apply call, a pure
//      helper), and a local function that can return a published value taints
//      its calls. Definitions include `=` inside grouping parentheses and `->`
//      with the whole statement on its left (across a pipe); assignments that
//      reach outside their function (`<<-`, `->>`, assign()) taint by NAME,
//      blind to scope.
//   b. Writer targets. Every WRITER_FORMALS call must be parsed with certainty.
//      It is UNKNOWN when any `%op%` other than `%>%`, or a pipe that does not
//      feed the call directly, is on its left in the same statement (comments
//      and blank lines do not hide it), when a `.` or `_` placeholder is in
//      its arguments, when `...` is forwarded to it, when the piped value
//      lands on the target, or when a complete writer gets arguments it does
//      not have. The writers include save, fs::file_copy, yaml::write_yaml,
//      file.symlink and the sport repos' atomic writers (write_atomic,
//      write_*_atomic, append_csv_rows_atomic, ...), whose path must be proven
//      clean like saveRDS's. The target is clean
//      only when EVERY part is a literal or an understood call (file.path,
//      paste0, paste, sprintf with plain %s or %d/%i, glue without
//      dot options, here, path, normalizePath, tempfile, file(), ...) with
//      EVERY argument, named or positional, clean. Unknown: any other function
//      (sub, gsub, str_replace included), Sys.getenv(), a name without an
//      in-file definition, a parameter that some caller leaves out (its default
//      can be overridden), any parameter in a file another R file of the sport
//      names as "<file>.R" (options.sourced), parameters bound by apply calls
//      other than the lapply/map family's first vector, a chain longer than
//      MAX_RESOLVE_HOPS.
//   c. Indirect writers and code. The file stays scanned when a writer is
//      used other than by a direct call (aliased, passed to do.call, Reduce,
//      Map, mapply, vapply, pwalk, walk, ...), named in backticks or in a
//      string (get(), match.fun(), eval(parse())), when a local function that
//      writes is used that way and any write in the file is not clean with
//      that function's parameters unknown, when code is run from text
//      (parse(text =), str2lang, evalq), when setwd()/with_dir()/local_dir()
//      appears anywhere, or when source(), sys.source() or parse(file =) runs
//      a file that is not a literal path to an R file of the sport (from the
//      sport folder or the file's own folder; options.fileExists) that the
//      guard has read (options.readSourced) and judged (judgeSourcedText).
//   d. Sinks. Any call that is not a reader, a path builder, a harmless or pure
//      helper, a writer (judged in b) or a local function (its body is judged
//      in place) keeps the file scanned when it gets a published value or a
//      value that may be a path the guard cannot see: from the environment,
//      the command line, a prompt, an unknown function called with no or only
//      literal arguments (`resolve_out()`), an unknown parameter or an
//      undefined name, carried through builders, containers, indexing and
//      variables (atomic(x, out), sink(out), capture.output(file = out),
//      unzip(exdir = out), Sys.setenv(...), ...), and a local function that
//      writes keeps it scanned when it gets a published value. A name defined
//      only in a file this one names as "<file>.R" is followed there to ADD
//      taint (its text, literal parts joined, names the folder) and, for
//      non-target uses only, to see whether it may be a path; as a writer
//      target it is unknown.
//   e. Verdict. Published or unknown in any of b to d, or a reason from g,
//      keeps the file scanned.
//
//   g. The closed world (kailot-harris/front-office#494, round 2): every
//      call, binding form and source() must be one the classifier knows (see
//      the header); judgeSourcedText() applies the same test to a sourced
//      file. Any other keeps the file scanned.
//
// Dropped by decision (kailot-harris/front-office#491): raw strings holding
// quotes, which the string masking does not read. Assumed: a package function
// does what its KNOWN_FNS name says.
//
// Every exit that proves a target clean (kailot-harris/front-office#494), and
// why it is a proof (each applies only inside the closed world of g.):
//   - resolve(): a quoted literal with no code escape (\x, \u, octal) that is
//     neither in the folder nor its parent ("web", "web/public", "."): its one
//     value is known and cannot reach the folder.
//   - resolve(): a whole number token, TRUE, FALSE, NULL or NA: not a path.
//   - resolve(): a path builder, tempdir(), stdout() and the like: only when
//     its name is not redefined and litVals() lists EVERY value it can take,
//     none in the folder or its parent. litVals() returns null (not proven)
//     for anything it cannot list; names inside are looked up at their file
//     position; sprintf() is listed only for plain %s and %d/%i.
//   - resolve(): if/else, a block (its last statement) and a name: only when
//     every branch or every in-scope definition is clean (combineVerdicts); a
//     name another file or load() can set is never clean (extSet).
//   - writeVerdict(): a missing target only for a writer whose default is a
//     known non-file (stdout() for writeLines(), "" for the console writers,
//     NULL for sink()) or a relative file name ("data" for write()), with
//     the working directory never changed in the file.
//   - litVals(): an unlisted value for a plain %d or %i is a run of digits,
//     which cannot spell the folder.
//
// collectTargetFiles() asks this only of files that pass hasFileWriterCall()
// (the kailot-harris/front-office#493 entry), so the class can only shrink against it.

export const MAX_RESOLVE_HOPS = 8;

/** Writer functions and their formals, in R order; `target` names the path formal. */
export const WRITER_FORMALS = {
  write_json: { formals: ['x', 'path'], target: 'path' },
  writeLines: { formals: ['text', 'con', 'sep', 'useBytes'], target: 'con', default: 'stdout()', complete: true },
  saveRDS: { formals: ['object', 'file', 'ascii', 'version', 'compress', 'refhook'], target: 'file', default: '""', complete: true },
  write: { formals: ['x', 'file', 'ncolumns', 'append', 'sep'], target: 'file', default: '"data"', complete: true },
  'write.csv': { formals: ['x', 'file'], target: 'file', default: '""' },
  'write.csv2': { formals: ['x', 'file'], target: 'file', default: '""' },
  'write.table': { formals: ['x', 'file'], target: 'file', default: '""' },
  write_csv: { formals: ['x', 'file'], target: 'file', aliases: ['path'] },
  write_lines: { formals: ['x', 'file'], target: 'file', aliases: ['path'] },
  write_file: { formals: ['x', 'file'], target: 'file', aliases: ['path'] },
  write_rds: { formals: ['x', 'file'], target: 'file', aliases: ['path'] },
  fwrite: { formals: ['x', 'file'], target: 'file', default: '""' },
  cat: { formals: ['...', 'file'], target: 'file', default: '""' },
  'file.copy': { formals: ['from', 'to'], target: 'to' },
  'file.rename': { formals: ['from', 'to'], target: 'to', complete: true },
  'file.append': { formals: ['file1', 'file2'], target: 'file1' },
  writeBin: { formals: ['object', 'con'], target: 'con' },
  writeChar: { formals: ['object', 'con'], target: 'con' },
  // ggsave() writes to file.path(path, filename): both must be proven
  ggsave: { formals: ['filename', 'plot', 'device', 'path'], target: 'filename', also: ['path'] },
  save: { formals: ['...', 'list', 'file'], target: 'file' },
  file_copy: { formals: ['path', 'new_path', 'overwrite'], target: 'new_path' },
  file_move: { formals: ['path', 'new_path'], target: 'new_path' },
  write_yaml: { formals: ['x', 'file'], target: 'file' },
  // a link INTO the folder lets later writes reach it: the link's target is proven too
  'file.symlink': { formals: ['from', 'to'], target: 'to', also: ['from'] },
  // the sport repos' atomic writers (R/atomic_write.R): their targets must be proven clean too
  write_atomic: { formals: ['path', 'writer'], target: 'path' },
  write_rds_atomic: { formals: ['x', 'path'], target: 'path' },
  write_json_atomic: { formals: ['x', 'path'], target: 'path' },
  write_lines_atomic: { formals: ['text', 'path'], target: 'path' },
  write_csv_atomic: { formals: ['df', 'path'], target: 'path' },
  append_csv_rows_atomic: { formals: ['path', 'append_rows'], target: 'path' },
  write_prediction_log_atomic: { formals: ['df', 'path', 'writer'], target: 'path' },
  write_rds_csv_pair_atomic: { formals: ['df', 'rds_path', 'csv_path'], target: 'rds_path', also: ['csv_path'] },
  // Classifier-only writers (CLASSIFIER_ONLY_WRITERS): not in the kailot-harris/front-office#493 entry,
  // but inside a selected file their targets must be proven like any other.
  sink: { formals: ['file'], target: 'file', default: 'NULL' },
  write_parquet: { formals: ['x', 'sink'], target: 'sink' },
  write_feather: { formals: ['x', 'sink'], target: 'sink' },
  write_ipc_file: { formals: ['x', 'sink'], target: 'sink' },
  write_xlsx: { formals: ['x', 'path'], target: 'path' },
  write_fst: { formals: ['x', 'path'], target: 'path' },
  qsave: { formals: ['x', 'file'], target: 'file' },
  saveWidget: { formals: ['widget', 'file'], target: 'file' },
  'download.file': { formals: ['url', 'destfile'], target: 'destfile' },
  'file.link': { formals: ['from', 'to'], target: 'to', also: ['from'] },
  png: { formals: ['filename'], target: 'filename' },
  jpeg: { formals: ['filename'], target: 'filename' },
  bmp: { formals: ['filename'], target: 'filename' },
  tiff: { formals: ['filename'], target: 'filename' },
  svg: { formals: ['filename'], target: 'filename' },
  pdf: { formals: ['file'], target: 'file' },
  cairo_pdf: { formals: ['filename'], target: 'filename' },
};

/** WRITER_FORMALS keys that are not in the kailot-harris/front-office#493 entry list (WRITER_NAMES) besides cat(). */
export const CLASSIFIER_ONLY_WRITERS = ['sink', 'write_parquet', 'write_feather', 'write_ipc_file', 'write_xlsx',
  'write_fst', 'qsave', 'saveWidget', 'download.file', 'file.link', 'png', 'jpeg', 'bmp', 'tiff', 'svg', 'pdf', 'cairo_pdf'];

/** Calls after which any name may hold a value the guard cannot see (another file's or a saved state). */
const ENV_LOAD_FNS = new Set(['load', 'attach', 'sys.source', 'source', 'list2env', 'loadNamespace']);

/** Calls that only read: published paths inside them never taint or sink. */
export const READER_FNS = new Set([
  'fromJSON', 'read_json', 'readRDS', 'read_rds', 'readLines', 'read_lines', 'read_file',
  'read.csv', 'read.csv2', 'read.table', 'read.delim', 'read_csv', 'read_tsv', 'read_delim', 'fread',
  'readBin', 'readChar', 'scan', 'load', 'file.exists', 'dir.exists', 'file.info', 'file.mtime',
  'file.size', 'file.access', 'list.files', 'list.dirs', 'dir', 'md5sum', 'sha256sum', 'digest',
  'validate', 'stream_in', 'parse_json', 'parse',
]);

/** Path builders: their result is a path, its root is the first component. */
const PATH_BUILDER_FNS = new Set([
  'file.path', 'paste0', 'paste', 'sprintf', 'normalizePath', 'path.expand', 'dirname',
  'file', 'gzfile', 'bzfile', 'xzfile', 'here', 'path', 'tempfile', 'Sys.getenv',
  'enc2utf8', 'as.character', 'glue', 'str_glue', 'str_c', 'trimws',
]);

/**
 * Pure maths, statistics and data helpers: they neither write nor return a path
 * the guard must follow. Values made only by these (and by readers) are data.
 */
const PURE_FNS = new Set([
  'sum', 'mean', 'median', 'min', 'max', 'range', 'abs', 'exp', 'log', 'log1p', 'log2', 'log10', 'sqrt',
  'round', 'signif', 'floor', 'ceiling', 'trunc', 'pmin', 'pmax', 'cumsum', 'cumprod', 'diff', 'prod',
  'var', 'sd', 'cor', 'cov', 'quantile', 'plogis', 'qlogis', 'pnorm', 'qnorm', 'dnorm', 'rnorm', 'runif',
  'rbinom', 'rpois', 'sample', 'sample.int', 'set.seed', 'replicate', 'nrow', 'ncol', 'NROW', 'NCOL', 'dim',
  'seq', 'seq_len', 'rep', 'rep_len', 'order', 'rank', 'table', 'tabulate', 'cut', 'findInterval', 'factor',
  'levels', 'as.numeric', 'as.integer', 'as.logical', 'as.double', 'as.vector', 'as.list', 'as.matrix',
  'as.data.frame', 'as.Date', 'as.POSIXct', 'difftime', 'numeric', 'integer', 'logical', 'character',
  'vector', 'matrix', 'array', 't', 'colMeans', 'rowMeans', 'colSums', 'rowSums', 'colnames', 'rownames',
  'which.min', 'which.max', 'is.finite', 'is.numeric', 'anyNA', 'duplicated', 'setdiff', 'intersect',
  'union', 'lengths', 'rowsum', 'ave', 'tapply', 'aggregate', 'merge', 'split', 'xor', 'Negate',
  'lm', 'lm.fit', 'lm.wfit', 'glm', 'glm.fit', 'binomial', 'coef', 'optim', 'optimize', 'predict',
  'new.env', 'gc', 'rm', 'is.call', 'as.name', 'nlevels', 'complete.cases', 'na.omit', 'crossprod',
  'solve', 'diag', 'outer', 'sweep', 'scale', 'weighted.mean', 'ecdf', 'approx', 'cumall', 'cummax', 'cummin',
  'library', 'require', 'requireNamespace', 'suppressPackageStartupMessages', 'quit', 'q',
  'sprintf', 'paste', 'paste0', 'format', 'formatC', 'substr', 'substring', 'strsplit', 'nchar', 'rev',
  'filter', 'arrange', 'select', 'group_by', 'ungroup', 'left_join', 'inner_join', 'bind_rows', 'n',
  'distinct', 'pull', 'count', 'rename', 'slice', 'across', 'everything', 'case_when', 'coalesce',
]);

/** Data, string, control and printing helpers: a published path passing through them is not written. */
const HARMLESS_FNS = new Set([
  'list', 'c', 'data.frame', 'tibble', 'data.table', 'setNames', 'unname', 'structure', 'rbind', 'cbind',
  'message', 'warning', 'stop', 'print', 'format', 'nchar', 'identical', 'stopifnot',
  'invisible', 'return', 'is.null', 'length', 'toJSON', 'tryCatch', 'try', 'suppressWarnings',
  'suppressMessages', 'isTRUE', 'isFALSE', 'all.equal', 'basename', 'file_ext', 'file_path_sans_ext',
  'grepl', 'regmatches', 'regexpr', 'gregexpr', 'startsWith', 'endsWith', 'match.arg', 'nzchar',
  'toupper', 'tolower', 'unlist', 'is.character', 'is.na', 'any', 'all', 'ifelse', 'if_else',
  'shQuote', 'dQuote', 'sQuote', 'encodeString', 'cli_alert', 'cli_alert_info',
  'cli_alert_success', 'cli_alert_warning', 'cli_abort', 'cli_inform', 'inform', 'abort', 'warn',
  'log_info', 'log_warn', 'log_error', 'log_debug', 'flog.info', 'on.exit', 'local', 'withCallingHandlers',
  'Sys.time', 'Sys.Date', 'force', 'names', 'mutate', 'transmute', 'summarise', 'summarize',
  'expect_true', 'expect_false', 'expect_equal', 'expect_identical', 'expect_match', 'expect_error',
  'dir.create', 'exists', 'switch', 'seq_along', 'rev', 'sort', 'unique', 'head', 'tail', 'which', 'match', 'utf8ToInt',
]);

/** Apply-style calls: harmless when the function they apply is a literal, a reader or local. */
const APPLY_FNS = new Set([
  'lapply', 'sapply', 'vapply', 'mapply', 'apply', 'tapply', 'Map', 'Filter', 'map', 'map_chr', 'map_dfr', 'map_lgl',
  'map_int', 'map_dbl', 'walk', 'for_each', 'Reduce', 'walk2', 'map2', 'pwalk', 'pmap', 'iwalk', 'imap',
]);

/** Apply calls whose first vector is bound, element by element, to the function's first parameter. */
const MAP1_FNS = new Set(['lapply', 'sapply', 'map', 'map_chr', 'map_dfr', 'map_lgl', 'map_int', 'map_dbl', 'walk', 'Filter']);

/** Calls that change the working directory: any of them in a file that names the folder keeps it scanned. */
const DIR_CHANGE_FNS = new Set(['setwd', 'with_dir', 'local_dir', 'with_wd', 'chdir', 'with_tempdir', 'local_tempdir']);

/** Calls that run code given as text: any of them keeps a file scanned. */
const CODE_TEXT_FNS = new Set(['str2lang', 'str2expression', 'evalq']);

/** Operators the classifier knows (kailot-harris/front-office#494, round 2): any other %op% may bind a name. */
const KNOWN_OPS = new Set(['%in%', '%%', '%/%', '%*%', '%o%', '%>%', '%||%']);

/** Calls that make or name an environment: through one, `e$x <-` or `[[<-` can set any name. */
const ENV_FNS = new Set(['environment', 'globalenv', 'parent.frame', 'parent.env', 'sys.frame', 'sys.function',
  'as.environment', 'topenv', 'emptyenv', 'baseenv', 'new.env', 'list2env']);

/**
 * The closed world (kailot-harris/front-office#494, round 2): the only functions a dropped file may call,
 * besides the writers in WRITER_FORMALS (each target judged), its own top-level functions
 * (judged in place) and the functions of sourced files judged by the same rule.
 */
export const KNOWN_FNS = new Set([...READER_FNS, ...PATH_BUILDER_FNS, ...PURE_FNS, ...HARMLESS_FNS, ...APPLY_FNS,
  'cat', 'source', 'sys.source', 'do.call', 'tempdir', 'stdout', 'stderr', 'nullfile', 'basename', 'close']
  .filter((n) => !ENV_FNS.has(n)));

/** Constants R defines everywhere (data, not paths). */
const R_CONSTANTS = new Set(['pi', 'letters', 'LETTERS', 'month.name', 'month.abb', 'T', 'F']);

/** Placeholder definition text for a value the guard cannot see (always resolves to unknown). */
const OPAQUE = '\u0000opaque';

const R_KEYWORDS = new Set(['if', 'for', 'while', 'function', 'repeat', 'return', 'else', 'in', 'next', 'break', 'TRUE', 'FALSE', 'NULL', 'NA', 'Inf', 'NaN', 'NA_character_', 'NA_integer_', 'NA_real_']);
const IDENT = '[A-Za-z.][A-Za-z0-9_.]*';
const CALL_NAME = `((?:${IDENT}:::?)?${IDENT}(?:[$@]${IDENT})*)`;

/** Blanks the contents of quoted literals and backticked names (keeping the quotes and line structure). */
function maskStrings(text) {
  const out = text.split('');
  let inQuote = null;
  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (inQuote !== null) {
      if (ch === '\\' && i + 1 < text.length) {
        out[i] = ' ';
        if (text[i + 1] !== '\n') out[i + 1] = ' ';
        i += 1;
        continue;
      }
      if (ch === inQuote) { inQuote = null; continue; }
      if (ch !== '\n' && ch !== '\r') out[i] = ' ';
      continue;
    }
    if (ch === '"' || ch === "'" || ch === '`') inQuote = ch;
  }
  return out.join('');
}

/** Index of the matching close bracket for the opener at `openIdx` in masked text, or -1. */
function matchBracket(masked, openIdx) {
  const open = masked[openIdx];
  const close = open === '(' ? ')' : open === '{' ? '}' : ']';
  let depth = 0;
  for (let i = openIdx; i < masked.length; i += 1) {
    const ch = masked[i];
    if (ch === '(' || ch === '{' || ch === '[') depth += 1;
    else if (ch === ')' || ch === '}' || ch === ']') {
      depth -= 1;
      if (depth === 0) return ch === close ? i : -1;
    }
  }
  return -1;
}

/** Index of the matching open bracket for the closer at `closeIdx` in masked text, or -1. */
function matchBracket2(masked, closeIdx) {
  let depth = 0;
  for (let i = closeIdx; i >= 0; i -= 1) {
    const ch = masked[i];
    if (ch === ')' || ch === '}' || ch === ']') depth += 1;
    else if (ch === '(' || ch === '{' || ch === '[') {
      depth -= 1;
      if (depth === 0) return i;
    }
  }
  return -1;
}

/** End index (exclusive) of the R expression starting at `start` in masked text. */
function expressionEnd(masked, start) {
  let depth = 0;
  let i = start;
  for (; i < masked.length; i += 1) {
    const ch = masked[i];
    if (ch === '(' || ch === '{' || ch === '[') depth += 1;
    else if (ch === ')' || ch === '}' || ch === ']') {
      if (depth === 0) return i;
      depth -= 1;
    } else if (depth === 0 && (ch === ';' || ch === ',')) {
      return i;
    } else if (depth === 0 && ch === '\n') {
      const before = masked.slice(start, i).replace(/\s+$/, '');
      if (before.length === 0) continue;
      if (/(?:[-+*/^&|,=<>!~(]|%[^%\n]*%|<-|\|>|\belse)$/.test(before)) continue;
      const rest = masked.slice(i + 1);
      if (/^\s*(?:else\b|%[^%\n]*%|\|>|[+*/^&|])/.test(rest)) continue;
      return i;
    }
  }
  return i;
}

/** Splits arguments of a call: returns [{ name|null, text, start }] with positions into the source. */
function callArgs(stripped, masked, openIdx, closeIdx) {
  const args = [];
  let depth = 0;
  let start = openIdx + 1;
  const nameRe = new RegExp(`^\\s*(${IDENT}|\`[^\`]+\`)\\s*=(?!=)`);
  const push = (end) => {
    const raw = stripped.slice(start, end);
    const mraw = masked.slice(start, end);
    if (raw.trim().length === 0 && args.length === 0 && end === closeIdx) return;
    const named = mraw.match(nameRe);
    if (named) {
      const off = named[0].length;
      args.push({ name: named[1].replace(/`/g, ''), text: raw.slice(off), start: start + off });
    } else {
      args.push({ name: null, text: raw, start });
    }
  };
  for (let i = openIdx + 1; i < closeIdx; i += 1) {
    const ch = masked[i];
    if (ch === '(' || ch === '{' || ch === '[') depth += 1;
    else if (ch === ')' || ch === '}' || ch === ']') depth -= 1;
    else if (ch === ',' && depth === 0) { push(i); start = i + 1; }
  }
  push(closeIdx);
  return args;
}

/** R-style argument matching: the arg bound to `target` (exact name or alias, then position). */
function matchArg(args, formals, target, aliases = []) {
  const byName = args.find((a) => a.name === target || aliases.includes(a.name));
  if (byName) return byName;
  if (formals[0] === '...') return null;
  const namedFormals = new Set(args.filter((a) => a.name).map((a) => a.name));
  const free = formals.filter((f) => !namedFormals.has(f));
  const positional = args.filter((a) => a.name === null);
  const idx = free.indexOf(target);
  if (idx < 0 || idx >= positional.length) return null;
  return positional[idx];
}

/** Strips `pkg::` / `pkg:::` from a call name. */
function bareName(name) {
  return name.replace(/^[A-Za-z.][A-Za-z0-9_.]*:::?/, '');
}

/** Every call `name(` in the source (name may be pkg::name or obj$name). */
function findCalls(stripped, masked) {
  const calls = [];
  const re = new RegExp(`(?<![A-Za-z0-9_.$@:])${CALL_NAME}\\s*\\(`, 'g');
  for (const m of masked.matchAll(re)) {
    const name = m[1];
    if (R_KEYWORDS.has(name)) continue;
    const openIdx = m.index + m[0].length - 1;
    const closeIdx = matchBracket(masked, openIdx);
    if (closeIdx < 0) continue;
    calls.push({ name, bare: bareName(name), member: /[$@]/.test(name) ? name.split(/[$@]/).pop() : null, start: m.index, openIdx, closeIdx, args: callArgs(stripped, masked, openIdx, closeIdx) });
  }
  return calls;
}

/** Function literals with their parameter list, body extent and assigned name. */
function findFunctions(stripped, masked) {
  const fns = [];
  const re = /(?<![A-Za-z0-9_.])(?:function\s*|\\)\(/g;
  // `name <- function`, at statement level only: a list member (`list(write = function`),
  // `obj$name <- function`, a default parameter or a named argument is not a definition
  const nameRe = new RegExp(`(?<![A-Za-z0-9_.$@])(${IDENT})\\s*(?:<<-|<-|=)\\s*$`);
  const looseNameRe = new RegExp(`(${IDENT})\`?\\s*(?:<<-|<-|=|:=)\\s*$`);
  for (const m of masked.matchAll(re)) {
    const openIdx = m.index + m[0].length - 1;
    const closeIdx = matchBracket(masked, openIdx);
    if (closeIdx < 0) continue;
    let b = closeIdx + 1;
    while (b < masked.length && /\s/.test(masked[b])) b += 1;
    let bodyEnd;
    if (masked[b] === '{') {
      const e = matchBracket(masked, b);
      bodyEnd = e < 0 ? masked.length : e + 1;
    } else {
      bodyEnd = expressionEnd(masked, b);
    }
    const params = callArgs(stripped, masked, openIdx, closeIdx).map((a) => {
      if (a.name) return { name: a.name, defaultText: a.text, defaultStart: a.start };
      return { name: a.text.trim(), defaultText: null, defaultStart: a.start };
    }).filter((p) => p.name && p.name !== '...');
    const before = masked.slice(Math.max(0, m.index - 200), m.index);
    let nameMatch = before.match(nameRe);
    if (nameMatch && !['{', null].includes(enclosingOpener(masked, m.index - nameMatch[0].length))) nameMatch = null;
    const loose = before.match(looseNameRe);
    fns.push({ start: m.index, bodyStart: b, end: bodyEnd, params, name: nameMatch ? nameMatch[1] : null, looseName: loose ? loose[1] : null });
  }
  return fns;
}

/** Net bracket depth of masked text between two positions. */
function bracketDepth(masked, from, to) {
  let depth = 0;
  for (let i = from; i < to; i += 1) {
    const ch = masked[i];
    if (ch === '(' || ch === '{' || ch === '[') depth += 1;
    else if (ch === ')' || ch === '}' || ch === ']') depth -= 1;
  }
  return depth;
}

/** Innermost function whose body contains `pos`, or null for top level. */
function innermostScope(fns, pos) {
  let best = null;
  for (const f of fns) {
    if (pos >= f.bodyStart && pos < f.end && (best === null || f.bodyStart >= best.bodyStart)) best = f;
  }
  return best;
}

/** Nearest unclosed opener before `pos` in masked text. */
function enclosingOpener(masked, pos) {
  let depth = 0;
  for (let i = pos - 1; i >= 0; i -= 1) {
    const ch = masked[i];
    if (ch === ')' || ch === '}' || ch === ']') depth += 1;
    else if (ch === '(' || ch === '{' || ch === '[') {
      if (depth === 0) return ch;
      depth -= 1;
    }
  }
  return null;
}

/** All in-file definitions: { name, text, start, scope }. */
/** True when the innermost open `(` before `pos` groups an expression rather than holding a call's arguments. */
function groupingParen(masked, pos) {
  let depth = 0;
  for (let i = pos - 1; i >= 0; i -= 1) {
    const ch = masked[i];
    if (ch === ')' || ch === ']' || ch === '}') depth += 1;
    else if (ch === '(' || ch === '[' || ch === '{') {
      if (depth > 0) { depth -= 1; continue; }
      if (ch !== '(') return false;
      let k = i - 1;
      while (k >= 0 && /[ \t]/.test(masked[k])) k -= 1;
      // a call: a name, `)`, `]` or `}` right before; `if`/`while`/`for` conditions group
      const word = masked.slice(Math.max(0, k - 80), k + 1).match(/([A-Za-z0-9_.]+)$/);
      if (word) return ['if', 'while', 'for', 'return', 'function'].includes(word[1]) ? word[1] !== 'function' : false;
      return !/[)\]}]/.test(masked[k] || '');
    }
  }
  return false;
}

function collectDefinitions(stripped, masked, fns, calls, sourced = false) {
  const defs = [];
  const assignRe = new RegExp(`(?<![A-Za-z0-9_.$@:])(${IDENT})\\s*(?:\\[\\[[^\\]\\n]*\\]\\]|\\[[^\\]\\n]*\\]|\\$${IDENT})*\\s*(<<-|<-|=)(?!=)`, 'g');
  for (const m of masked.matchAll(assignRe)) {
    const name = m[1];
    if (R_KEYWORDS.has(name)) continue;
    if (m[2] === '=') {
      // `=` assigns only at statement level, not as a named argument
      const opener = enclosingOpener(masked, m.index);
      if (opener === '[') continue;
      // inside a call's parentheses it names an argument; inside grouping ones it assigns
      if (opener === '(' && !groupingParen(masked, m.index)) continue;
    }
    const rhsStart = m.index + m[0].length;
    // a function definition is not a value: its body is analysed in place
    if (/^\s*(?:function\s*\(|\\\()/.test(masked.slice(rhsStart, rhsStart + 40))) continue;
    const rhsEnd = expressionEnd(masked, rhsStart);
    defs.push({ name, text: stripped.slice(rhsStart, rhsEnd), start: rhsStart, scope: m[2] === '<<-' ? null : innermostScope(fns, m.index) });
  }
  // a replacement call (`substr(out, 1, 3) <- "web"`, `names(x) <- ...`) changes its first
  // argument in a way the guard does not follow: the name may now hold anything
  for (const m of masked.matchAll(new RegExp(`(?<![A-Za-z0-9_.$@:])(?:${IDENT}:::?)?${IDENT}\\s*\\(\\s*(${IDENT})\\b`, 'g'))) {
    const open = masked.indexOf('(', m.index);
    const close = matchBracket(masked, open);
    if (close < 0 || !/^\s*(?:<<-|<-|=(?!=))/.test(masked.slice(close + 1))) continue;
    if (/^\s*=/.test(masked.slice(close + 1)) && enclosingOpener(masked, m.index) === '(') continue;
    defs.push({ name: m[1], text: OPAQUE, start: m.index, scope: innermostScope(fns, m.index), replacement: true });
  }
  for (const m of masked.matchAll(new RegExp(`->>?\\s*(${IDENT})`, 'g'))) {
    const left = statementLeft(masked, m.index);
    const lineStart = m.index - left.length;
    defs.push({ name: m[1], text: stripped.slice(lineStart, m.index), start: lineStart, scope: m[0].startsWith('->>') ? null : innermostScope(fns, m.index) });
  }
  for (const m of masked.matchAll(new RegExp(`(?<![A-Za-z0-9_.])for\\s*\\(\\s*(${IDENT})\\s+in\\s+`, 'g'))) {
    const open = masked.indexOf('(', m.index);
    const close = matchBracket(masked, open);
    if (close < 0) continue;
    const exprStart = m.index + m[0].length;
    defs.push({ name: m[1], text: stripped.slice(exprStart, close), start: exprStart, scope: innermostScope(fns, m.index) });
  }
  for (const c of calls) {
    if (c.bare !== 'assign' || c.args.length < 2) continue;
    const nm = unquoteLiteral(c.args[0].text);
    defs.push({ name: nm || '\u0000dynamic', text: c.args[1].text, start: c.args[1].start, scope: nm ? innermostScope(fns, c.start) : null });
  }
  const isFnText = (t) => /^\s*(?:function\b|\\\(|~)/.test(t);
  for (const f of fns) {
    const paramDefs = [];
    let callersSeen = false;
    const names = f.params.map((p) => p.name);
    // apply-style calls that run this function: an anonymous literal inside the call, or the
    // function's name passed as an argument. Vectors bind to the parameters in order.
    const hosts = calls.filter((c) => APPLY_FNS.has(c.bare) && (
      (!f.name && c.openIdx < f.start && c.closeIdx >= f.end
        && !calls.some((d) => APPLY_FNS.has(d.bare) && d.openIdx > c.openIdx && d.openIdx < f.start && d.closeIdx >= f.end))
      || (f.name && c.args.some((a) => a.text.trim() === f.name))));
    const opaque = (p, missing = false, hosted = false) => ({ name: p.name, text: OPAQUE, start: f.start, scope: f, param: true, anon: !f.name || hosted, dflt: missing && !sourced ? p.defaultText : null, dfltStart: p.defaultStart });
    for (const host of hosts) {
      callersSeen = true;
      // Only the lapply/map family has a binding the guard models: the first vector to the
      // first parameter, extra arguments by name. Every other parameter, and every parameter
      // under Reduce, Map, mapply, vapply, pwalk and the rest, is unknown.
      const vecs = host.args.filter((a) => a.name === null && !isFnText(a.text) && a.text.trim() !== f.name);
      f.params.forEach((p, i) => {
        const named = MAP1_FNS.has(host.bare) ? host.args.find((a) => a.name === p.name) : null;
        const a = named || (MAP1_FNS.has(host.bare) && i === 0 ? vecs[0] : null);
        paramDefs.push(a ? { name: p.name, text: a.text, start: a.start, scope: f, param: true } : opaque(p, false, true));
      });
    }
    if (f.name) {
      for (const c of calls) {
        if (c.name !== f.name) continue;
        callersSeen = true;
        for (const p of f.params) {
          // a parameter a caller leaves out takes its default, which another file can
          // override; it counts as unknown (kailot-harris/front-office#492, round 2)
          const a = matchArg(c.args, names, p.name);
          paramDefs.push(a ? { name: p.name, text: a.text, start: a.start, scope: f, param: true } : opaque(p, true));
        }
        // more positional arguments than parameters, or `...`: not modelled
        if (c.args.filter((a) => a.name === null).length > f.params.length) f.params.forEach((p) => paramDefs.push(opaque(p)));
      }
    }
    for (const p of f.params) {
      // nobody in the file calls it, or other files source it and may call it with anything
      if (!callersSeen || sourced) paramDefs.push(opaque(p, false, !sourced));
    }
    defs.push(...paramDefs.filter(Boolean));
  }
  return defs;
}

/** Identifiers used as values in an expression (not call names, named-arg names or `$field`s). */
function valueIdentifiers(text) {
  const masked = maskStrings(text);
  const out = [];
  const re = new RegExp(`(?<![A-Za-z0-9_.$@:])${IDENT}`, 'g');
  for (const m of masked.matchAll(re)) {
    const id = m[0];
    if (R_KEYWORDS.has(id) || /^\.\d/.test(id)) continue;
    const after = masked.slice(m.index + id.length);
    if (/^\s*\(/.test(after) || /^:::?/.test(after)) continue;
    if (/^\s*=(?!=)/.test(after)) continue;
    out.push({ id, offset: m.index });
  }
  return out;
}

/** Blanks every balanced call whose bare name satisfies `predicate`. */
function blankCalls(text, predicate) {
  const masked = maskStrings(text);
  const chars = text.split('');
  const re = new RegExp(`(?<![A-Za-z0-9_.$@:])${CALL_NAME}\\s*\\(`, 'g');
  for (const m of masked.matchAll(re)) {
    if (!predicate(bareName(m[1]), m[1])) continue;
    const open = m.index + m[0].length - 1;
    const close = matchBracket(masked, open);
    if (close < 0) continue;
    for (let i = m.index; i <= close; i += 1) if (chars[i] !== '\n') chars[i] = ' ';
  }
  return chars.join('');
}

/** `{expr}` pieces inside string literals of a glue-style template: [{ expr, offset }]. */
function glueExpressions(text) {
  const out = [];
  const masked = maskStrings(text);
  for (let i = 0; i < text.length; i += 1) {
    if ((text[i] !== '"' && text[i] !== "'") || masked[i] !== text[i]) continue;
    let j = i + 1;
    while (j < text.length && !(text[j] === text[i] && masked[j] === text[i])) j += 1;
    const body = text.slice(i + 1, j);
    for (const m of body.matchAll(/(?<!\{)\{([^{}]+)\}(?!\})/g)) out.push({ expr: m[1], offset: i + 1 + m.index + 1 });
    i = j;
  }
  return out;
}

/** True when an argument looks like a file path: a path-building call or a bare (possibly $-indexed) name. */
function looksLikePath(text) {
  const t = text.trim();
  if (new RegExp(`^(?:[A-Za-z.][A-Za-z0-9_.]*:::?)?(?:file\\.path|paste0?|sprintf|glue|str_glue|here|path|normalizePath|tempfile)\\s*\\(`).test(t)) return true;
  return new RegExp(`^${IDENT}(?:\\$${IDENT}|\\[\\[[^\\]]*\\]\\])*$`).test(t);
}

function combineVerdicts(verdicts) {
  if (verdicts.includes('published')) return 'published';
  if (verdicts.includes('unknown')) return 'unknown';
  if (verdicts.every((v) => v === 'cycle')) return 'unknown';
  return 'clean';
}

function topLevelElse(maskedRest) {
  let depth = 0;
  for (let i = 0; i < maskedRest.length; i += 1) {
    const ch = maskedRest[i];
    if (ch === '(' || ch === '{' || ch === '[') depth += 1;
    else if (ch === ')' || ch === '}' || ch === ']') depth -= 1;
    else if (depth === 0 && maskedRest.startsWith('else', i)
      && !/[A-Za-z0-9_.]/.test(maskedRest[i - 1] || ' ') && !/[A-Za-z0-9_.]/.test(maskedRest[i + 4] || ' ')) return i;
  }
  return -1;
}

function lastStatement(body) {
  const parts = body.split(/[;\n]/).map((s) => s.trim()).filter(Boolean);
  return parts.length ? parts[parts.length - 1] : 'NULL';
}

/** A literal path, normalised: `\` to `/`, `./` and `x/..` segments collapsed, repeated `/` joined. */
export function normalisePathLiteral(s) {
  let t = s.replace(/\\/g, '/').replace(/\/{2,}/g, '/');
  let prev;
  do {
    prev = t;
    t = t.replace(/(^|\/)\.(?:\/|$)/g, '$1').replace(/(^|\/)(?!\.\.\/)[^/]+\/\.\.(?:\/|$)/g, '$1');
  } while (t !== prev);
  return t;
}

/** True when a literal path, once normalised, is in the published folder. */
export function literalIsPublished(s) {
  return /(?:^|\/)web\/public\/data(?:\/|$)/i.test(normalisePathLiteral(s));
}

/**
 * True when a literal path is the published folder's parent or the working directory
 * ("web", "web/public", "."): copying, moving or linking a `data` directory there reaches the
 * folder (kailot-harris/front-office#494, round 2, N3).
 */
export function literalIsFolderParent(s) {
  const t = normalisePathLiteral(s).replace(/\/+$/, '');
  return s !== '' && (t === '' || t === '.' || /(?:^|\/)web(?:\/public)?$/i.test(t));
}

/** True when a literal holds an escape (\x, \u, \U, octal) that could spell the folder. */
function hasCodeEscape(raw) {
  return /\\(?:[xuU]|[0-7])/.test(raw.replace(/\\\\/g, ''));
}

/**
 * Text before `pos` in the same R statement (masked text): back to `;`, an
 * unclosed opener, or a line break that does not continue the statement.
 * Comments are already gone, so a comment or any number of blank lines between
 * a pipe and its call does not hide the pipe.
 */
function statementLeft(masked, pos) {
  let depth = 0;
  let i = pos - 1;
  for (; i >= 0; i -= 1) {
    const ch = masked[i];
    if (ch === ')' || ch === '}' || ch === ']') depth += 1;
    else if (ch === '(' || ch === '{' || ch === '[') {
      if (depth === 0) break;
      depth -= 1;
    } else if (depth === 0 && ch === ';') {
      break;
    } else if (depth === 0 && ch === '\n') {
      let k = i - 1;
      while (k >= 0 && /\s/.test(masked[k])) k -= 1;
      const before = masked.slice(Math.max(0, k - 200), k + 1);
      const after = masked.slice(i + 1, Math.min(pos, i + 201)).replace(/^\s+/, '');
      if (k >= 0 && /(?:[-+*/^&|,=<>!~]|%[^%\n]*%|\|>)$/.test(before)) continue;
      if (/^(?:%[^%\n]*%|\|>|[+*/^&|])/.test(after)) continue;
      break;
    }
  }
  return masked.slice(i + 1, pos);
}

/**
 * Classifies one comment-stripped R source. Returns
 * `{ namesFolder, published, reasons: string[], writes: [{fn, line, target, verdict}] }`
 * where verdict is 'published', 'clean' or 'unknown'. `options.sourced` says
 * that other files source this one, so its functions' parameters can be
 * anything (when the caller does not know, it should pass true).
 */
const CALL_HEAD_RE = new RegExp(`(?<![A-Za-z0-9_.$@:])${CALL_NAME}\\s*\\(`, 'g');

// a helper file is parsed once however many files name it
const sourcedTextCache = new Map();
function parseSourcedText(text) {
  if (sourcedTextCache.has(text)) return sourcedTextCache.get(text);
  const em = maskStrings(text);
  const efns = findFunctions(text, em);
  const ecalls = findCalls(text, em);
  const allDefs = collectDefinitions(text, em, efns, ecalls);
  const out = {
    fns: efns.filter((f) => f.name).map((f) => [f.name, text.slice(f.bodyStart, f.end + 1)]),
    defs: allDefs.filter((d) => d.scope === null && !d.param).map((d) => [d.name, d.text]),
    // every name the file can set in the caller's environment: its top-level
    // definitions and functions (collectDefinitions() binds `->>` at top level
    // wherever it is), and `<<-` anywhere in it; a file that calls assign()
    // makes every name unknown (loadsEnv)
    sets: new Set([
      ...allDefs.filter((d) => d.scope === null && !d.param).map((d) => d.name),
      ...efns.filter((f) => f.name && innermostScope(efns, f.start) === null).map((f) => f.name),
      ...[...em.matchAll(new RegExp(`(?<![A-Za-z0-9_.$@:])(${IDENT})\\s*(?:\\[\\[[^\\]\\n]*\\]\\]|\\[[^\\]\\n]*\\]|[$@]${IDENT})*\\s*<<-`, 'g'))].map((m) => m[1]),
    ]),
    // the file itself loads state or other code: any name may change
    loadsEnv: ecalls.some((c) => ENV_LOAD_FNS.has(c.bare) || c.bare === 'assign' || c.bare === 'eval' || c.bare === 'evalq'),
  };
  sourcedTextCache.set(text, out);
  return out;
}

/** The literal path a source()/sys.source()/parse(file =) call runs, or null. */
function sourcedPath(c) {
  const a = matchArg(c.args, c.bare === 'sys.source' ? ['file', 'envir'] : ['file'], 'file');
  if (!a) return null;
  const raw = a.text.trim();
  const v = unquoteLiteral(raw);
  return v !== null && /^["']/.test(raw) && maskStrings(raw).slice(1, -1).trim() === '' && !hasCodeEscape(raw) ? v : null;
}

/**
 * Judges a file that a dropped file sources, by the closed-world rule
 * (kailot-harris/front-office#494, round 2): it may call only KNOWN_FNS, its own top-level
 * functions and functions of files it sources that pass the same test; it may
 * not write, change directory, run code from text, use an environment, an
 * unknown %op%, <<- or ->>, or source a file the guard cannot read. Returns
 * { reasons, fns, sets, loadsEnv }: `fns` are functions a caller may call (they
 * cannot write), `sets` names the file can set in the caller.
 */
export function judgeSourcedText(text, readSourced, depth = 0, seen = new Set()) {
  const reasons = [];
  const fnsOut = new Set();
  const sets = new Set();
  let loadsEnv = false;
  if (depth > 6) return { reasons: ['sources nested more than 6 deep'], fns: fnsOut, sets, loadsEnv };
  const st = stripRCommentsPreserveLines(text);
  const sm = maskStrings(st);
  const sfns = findFunctions(st, sm);
  const scalls = findCalls(st, sm);
  const sdefs = collectDefinitions(st, sm, sfns, scalls, true);
  const top = new Set(sfns.filter((g) => g.name && innermostScope(sfns, g.start) === null).map((g) => g.name));
  const named = new Set([...sdefs.map((d) => d.name), ...sfns.map((g) => g.name || g.looseName).filter(Boolean)]);
  const nested = new Set();
  for (const c of scalls) {
    const key = c.member ?? c.bare;
    if (WRITER_FORMALS[key] && (key !== 'cat' || c.args.some((a) => a.name === 'file'))) { reasons.push(`it calls the writer ${c.name}()`); continue; }
    if (c.member) { reasons.push(`it calls ${c.name}() on an object`); continue; }
    if (DIR_CHANGE_FNS.has(c.bare)) { reasons.push(`it changes the working directory (${c.bare}())`); continue; }
    if (['source', 'sys.source'].includes(c.bare) || (c.bare === 'parse' && !c.args.some((a) => a.name === 'text'))) {
      const p = sourcedPath(c);
      const t = p === null ? null : readSourced(p);
      if (t == null) { reasons.push(`it runs ${c.bare}() on a file the guard cannot read`); continue; }
      if (seen.has(p)) continue;
      const sub = judgeSourcedText(t, readSourced, depth + 1, new Set([...seen, p]));
      reasons.push(...sub.reasons.map((x) => `${p}: ${x}`));
      sub.fns.forEach((n) => nested.add(n));
      sub.sets.forEach((n) => sets.add(n));
      if (sub.loadsEnv) loadsEnv = true;
      continue;
    }
    if (['load', 'attach'].includes(c.bare)) loadsEnv = true;
    if (c.name === c.bare && (top.has(c.bare) || nested.has(c.bare))) continue;
    if (KNOWN_FNS.has(c.bare) && !named.has(c.bare)) continue;
    reasons.push(`it calls ${c.name}(), a function the guard does not know`);
  }
  for (const m of sm.matchAll(/<<-|->>|\.GlobalEnv\b|%[^%\n]*%/g)) {
    if (!KNOWN_OPS.has(m[0])) reasons.push(`it uses ${m[0]}`);
  }
  sdefs.filter((d) => d.scope === null && !d.param).forEach((d) => sets.add(d.name));
  top.forEach((n) => { sets.add(n); fnsOut.add(n); });
  nested.forEach((n) => fnsOut.add(n));
  return { reasons, fns: fnsOut, sets, loadsEnv };
}

export function classifyPublishedWriter(stripped, options = {}) {
  const namesFolder = PUBLISHED_TARGET_RE.test(stripped);
  const result = { namesFolder, published: false, reasons: [], writes: [] };
  if (!namesFolder) return result;
  const reasons = result.reasons;
  const lineAt = (pos) => lineNumberAt(stripped, pos);

  const masked = maskStrings(stripped);
  const fns = findFunctions(stripped, masked);
  const calls = findCalls(stripped, masked);
  // Local functions: only a top-level `name <- function` definition. A call
  // counts as local only by its plain name (not `pkg::name`, `obj$name`).
  const localFns = new Set(fns.filter((f) => f.name && innermostScope(fns, f.start) === null).map((f) => f.name));
  const defs = collectDefinitions(stripped, masked, fns, calls, options.sourced === true);
  const isLocal = (c) => c.name === c.bare && localFns.has(c.bare);
  // names another file or a saved state may set (kailot-harris/front-office#494, M6): a name a
  // sourced file can set is never proven clean, and after load()/attach()/list2env(), or a
  // sourced file that loads code or state itself, no name is
  const extSets = new Set();
  let envOpaque = calls.some((c) => ['load', 'attach', 'list2env'].includes(c.bare));
  const extSet = (name) => envOpaque || extSets.has(name);
  // sourced files, judged by the same rule (A3): a source() of a literal path the guard can read
  // and that passes judgeSourcedText() is proven; its functions may then be called, and every
  // name it can set is unknown here
  const readSourced = typeof options.readSourced === 'function' ? options.readSourced : () => null;
  const judgedFns = new Set();
  const sourceReasons = [];
  for (const c of calls) {
    if (!['source', 'sys.source'].includes(c.bare) && !(c.bare === 'parse' && !c.args.some((a) => a.name === 'text'))) continue;
    if (c.member || (c.name === c.bare && fns.some((g) => g.name === c.bare))) continue;
    const p = sourcedPath(c);
    const t = p === null ? null : readSourced(p);
    if (t == null) { sourceReasons.push(`${c.bare}() at line ${lineAt(c.start)} runs a file the guard has not read`); continue; }
    const j = judgeSourcedText(t, readSourced, 0, new Set([p]));
    for (const x of j.reasons) sourceReasons.push(`${c.bare}("${p}") at line ${lineAt(c.start)}: ${x}`);
    j.fns.forEach((n) => judgedFns.add(n));
    j.sets.forEach((n) => extSets.add(n));
    if (j.loadsEnv) envOpaque = true;
  }
  // a name with any definition in the file (any scope, any form) or set by a sourced file:
  // as a builder it is not the builder (N2)
  const definedNames = new Set([...defs.map((d) => d.name), ...fns.map((g) => g.name || g.looseName).filter(Boolean)]);
  const redefined = (n) => definedNames.has(n) || extSets.has(n) || judgedFns.has(n) || extFnsSeen.has(n);
  const extFnsSeen = new Set();
  const isReader = (n) => READER_FNS.has(n) && !localFns.has(n);
  const transparent = (n) => !localFns.has(n) && (PATH_BUILDER_FNS.has(n) || HARMLESS_FNS.has(n) || PURE_FNS.has(n));
  // a writer name is a writer whoever defines it, also as `obj$name(` or `obj@name(` (fail closed)
  const writerKey = (c) => c.member ?? c.bare;
  const isWriterCall = (c) => Boolean(WRITER_FORMALS[writerKey(c)]) && (writerKey(c) !== 'cat' || c.args.some((a) => a.name === 'file'));

  // definitions visible from a position, in lexical scope
  const defsByName = new Map();
  for (const d of defs) {
    if (!defsByName.has(d.name)) defsByName.set(d.name, []);
    defsByName.get(d.name).push(d);
  }
  const parentScope = (scope) => innermostScope(fns.filter((f) => f !== scope && f.bodyStart <= scope.start && f.end >= scope.end), scope.start);
  // Every definition in the enclosing scopes counts (a local assignment may be
  // conditional), stopping at the first function whose parameter binds the name.
  // `forcedOpaque`: a function whose parameters are treated as unknown (it is
  // used other than by direct calls, so its callers' arguments are not visible)
  let forcedOpaque = null;
  const directCache = new Map();
  const directDef = (d, scope) => {
    if (!directCache.has(d)) {
      directCache.set(d, bracketDepth(masked, scope.bodyStart + 1, d.start) === 0
        && new RegExp(`^\\s*${IDENT}\\s*(?:<-|=)\\s*$`).test(statementLeft(masked, d.start)));
    }
    return directCache.get(d);
  };
  const lookup = (name, pos) => {
    const all = defsByName.get(name) || [];
    const first = innermostScope(fns, pos);
    const found = [];
    for (let scope = first; ; scope = parentScope(scope)) {
      if (scope !== null && scope === forcedOpaque && scope.params.some((p) => p.name === name)) {
        found.push(...all.filter((d) => d.scope === scope && !d.param), { name, text: OPAQUE, start: scope.start, scope, param: true });
        break;
      }
      const here = all.filter((d) => d.scope === scope);
      found.push(...here);
      if (scope === null || scope.params.some((p) => p.name === name)) break;
      // an assignment made directly in this function's body (not inside an if,
      // loop or block) before the use always runs first: outer definitions are hidden
      if (masked[scope.bodyStart] === '{' && here.some((d) => !d.param && d.start + d.text.length <= pos && directDef(d, scope))) break;
    }
    return { defs: found, scope: first };
  };

  // literal values an expression can take (null when any part is not a literal)
  const LIT_CAP = 32;
  // `pos` is the file position of `text`; every lookup inside uses file positions
  // (pos + offset of the part), so a parameter or local name is found in its own scope (N1)
  const litVals = (text, pos0, hops, seen) => {
    const raw = text.trim();
    const pos = pos0 + (text.length - text.trimStart().length);
    if (raw.length === 0 || hops > MAX_RESOLVE_HOPS) return null;
    const m0 = maskStrings(raw);
    if (/^["']/.test(raw) && m0.slice(1, -1).trim() === '' && unquoteLiteral(raw) !== null) return hasCodeEscape(raw) ? null : [unquoteLiteral(raw)];
    if (/^\d+(?:\.\d+)?L?$/.test(raw)) return [raw.replace(/L$/, '')];
    if (raw.startsWith('(') && matchBracket(m0, 0) === m0.length - 1) return litVals(raw.slice(1, -1), pos + 1, hops + 1, seen);
    // `if (cond) a else b`: either branch (no else: NULL, which is not a path)
    const ifm = m0.match(/^if\s*\(/);
    if (ifm) {
      const close = matchBracket(m0, ifm[0].length - 1);
      if (close < 0) return null;
      const elseIdx = topLevelElse(m0.slice(close + 1));
      if (elseIdx < 0) return null;
      const a = litVals(raw.slice(close + 1, close + 1 + elseIdx), pos + close + 1, hops + 1, seen);
      const b = litVals(raw.slice(close + 1 + elseIdx + 4), pos + close + 1 + elseIdx + 4, hops + 1, seen);
      return a && b && a.length + b.length <= LIT_CAP ? [...a, ...b] : null;
    }
    const callM = m0.match(new RegExp(`^((?:${IDENT}:::?)?${IDENT})\\s*\\(`));
    if (callM) {
      const open = callM[0].length - 1;
      const close = matchBracket(m0, open);
      if (close !== m0.trimEnd().length - 1) return null;
      const fn = bareName(callM[1]);
      // a builder name defined anywhere in the file or by a sourced file is not the builder (N2)
      if (redefined(fn)) return null;
      const args = callArgs(raw, m0, open, close);
      const sub = (a) => litVals(a.text, pos + a.start, hops + 1, seen);
      const capped = (list) => (list.length > LIT_CAP ? null : list);
      // every argument but the value must itself list (it is ignored, but must be a literal)
      const firstValue = (formal, others) => {
        const v = args.find((a) => a.name === formal) || args.find((a) => a.name === null);
        if (!v || args.some((a) => a !== v && (!others.includes(a.name) || sub(a) === null))) return null;
        return sub(v);
      };
      // functions that hand on their path argument unchanged (as far as the folder goes)
      if (['normalizePath', 'path.expand', 'as.character', 'enc2utf8', 'enc2native', 'file', 'gzfile', 'bzfile', 'xzfile'].includes(fn)) {
        return firstValue(fn === 'normalizePath' || fn === 'path.expand' ? 'path' : fn === 'as.character' ? 'x' : fn.startsWith('enc2') ? 'x' : 'description',
          ['winslash', 'mustWork', 'open', 'encoding', 'compression', 'blocking', 'raw', 'method']);
      }
      if (fn === 'trimws') {
        const v = firstValue('x', ['which']);
        return v && v.map((x) => x.trim());
      }
      if (fn === 'dirname' || fn === 'basename') {
        const v = firstValue('path', []);
        return v && v.map((x) => {
          const t = x.replace(/[\\/]+$/, '');
          const i = Math.max(t.lastIndexOf('/'), t.lastIndexOf('\\'));
          if (fn === 'basename') return t.slice(i + 1);
          return i < 0 ? '.' : t.slice(0, i) || '/';
        });
      }
      if (['tempdir', 'stdout', 'stderr', 'nullfile'].includes(fn)) return args.length ? null : [`\u0001${fn}`];
      if (fn === 'tempfile') {
        if (args.some((a) => a.name && !['pattern', 'tmpdir', 'fileext'].includes(a.name)) || args.filter((a) => a.name === null).length > 3) return null;
        const formals = ['pattern', 'tmpdir', 'fileext'];
        const pick = (f, d) => { const a = matchArg(args, formals, f); return a ? sub(a) : [d]; };
        const pat = pick('pattern', 'file'); const dir = pick('tmpdir', '\u0001tempdir'); const ext = pick('fileext', '');
        if (!pat || !dir || !ext) return null;
        const out = [];
        for (const d of dir) for (const p of pat) for (const e of ext) out.push(`${d}/${p}X${e}`);
        return capped(out);
      }
      if (fn === 'sprintf') {
        if (args.some((a) => a.name && a.name !== 'fmt')) return null;
        const fmtArg = matchArg(args, ['fmt'], 'fmt');
        const fmts = fmtArg ? sub(fmtArg) : null;
        if (fmts === null) return null;
        const values = args.filter((a) => a !== fmtArg);
        let acc = [];
        for (const f of fmts) {
          if (/%\d+\$|%\*/.test(f)) return null;
          const pieces = f.split(/(%[-+ 0#]*\d*(?:\.\d+)?[a-zA-Z%])/);
          let part = [''];
          let k = 0;
          for (const p of pieces) {
            let opts;
            if (!/^%/.test(p)) opts = [p];
            else if (p === '%%') opts = ['%'];
            else {
              const v = values[k];
              k += 1;
              if (!v) return null;
              const lv = sub(v);
              // only plain %s and %d/%i are modelled (N8): %s hands on the listed value; %d/%i
              // print an integer, so an unlisted value is a run of digits, which cannot spell
              // the folder. Width, precision, flags and every other conversion are not proven.
              if (p === '%s') opts = lv;
              else if (p === '%d' || p === '%i') opts = lv ? (lv.every((x) => /^-?\d+$/.test(x)) ? lv : null) : ['0'];
              else opts = null;
              if (opts === null) return null;
            }
            part = capped(part.flatMap((x) => opts.map((y) => x + y)));
            if (part === null) return null;
          }
          if (k !== values.length) return null;
          acc = capped([...acc, ...part]);
          if (acc === null) return null;
        }
        return acc;
      }
      if (fn === 'glue' || fn === 'str_glue') {
        if (args.some((a) => a.name && a.name.startsWith('.'))) return null;
        const bindings = new Map(args.filter((a) => a.name).map((a) => [a.name, a]));
        let acc = [''];
        for (const a of args.filter((x) => x.name === null)) {
          const tpl = unquoteLiteral(a.text.trim());
          if (tpl === null) return null;
          const pieces = tpl.split(/(\{[^{}]*\})/);
          for (const p of pieces) {
            let opts = [p];
            if (/^\{.*\}$/.test(p)) {
              const e = p.slice(1, -1).trim();
              opts = bindings.has(e) ? sub(bindings.get(e)) : litVals(e, pos + a.start, hops + 1, seen);
              if (opts === null) return null;
            }
            acc = capped(acc.flatMap((x) => opts.map((y) => x + y)));
            if (acc === null) return null;
          }
        }
        return acc;
      }
      if (!['file.path', 'here', 'path', 'paste0', 'paste', 'str_c'].includes(fn)) return null;
      const sepArg = args.find((a) => ['sep', 'fsep'].includes(a.name));
      if (args.some((a) => a.name && !['sep', 'fsep'].includes(a.name))) return null;
      let sep = ['file.path', 'here', 'path'].includes(fn) ? '/' : fn === 'paste' ? ' ' : '';
      if (sepArg) {
        const sv = sub(sepArg);
        if (sv === null || sv.length !== 1) return null;
        sep = sv[0];
      }
      let acc = [''];
      const parts = args.filter((a) => a !== sepArg);
      for (let k = 0; k < parts.length; k += 1) {
        const v = sub(parts[k]);
        if (v === null) return null;
        const next = [];
        for (const x of acc) for (const y of v) next.push(k === 0 ? y : x + sep + y);
        if (next.length > LIT_CAP) return null;
        acc = next;
      }
      return acc;
    }
    const idM = m0.match(new RegExp(`^(${IDENT})$`));
    if (idM) {
      if (extSet(idM[1])) return null;
      const found = lookup(idM[1], pos);
      if (found.defs.length === 0) return null;
      const key = `${idM[1]}@${found.scope ? found.scope.start : 'top'}`;
      if (seen.has(key)) return null;
      const next = new Set(seen);
      next.add(key);
      const out = [];
      for (const d of found.defs) {
        const v = litVals(d.text, d.start, hops + 1, next);
        if (v === null) return null;
        out.push(...v);
        if (out.length > LIT_CAP) return null;
      }
      return out;
    }
    return null;
  };
  const literalPublished = (text, pos) => {
    const v = litVals(text, pos, 0, new Set());
    return v !== null && v.some(literalIsPublished);
  };

  // top-level definitions in the files this one names as "<name>.R" (options.sourcedTexts):
  // a name defined there is followed there; a name defined nowhere may be a path
  const extDefs = new Map();
  const extFns = new Set();
  const extFnBodies = new Map();
  for (const text of options.sourcedTexts || []) {
    const parsed = parseSourcedText(text);
    for (const [name, body] of parsed.fns) {
      extFns.add(name);
      extFnsSeen.add(name);
      if (!extFnBodies.has(name)) extFnBodies.set(name, []);
      extFnBodies.get(name).push(body);
    }
    for (const n of parsed.sets) extSets.add(n);
    if (parsed.loadsEnv) envOpaque = true;
    for (const [name, text2] of parsed.defs) {
      if (!extDefs.has(name)) extDefs.set(name, []);
      extDefs.get(name).push(text2);
    }
  }
  const extPath = new Map();
  const extMayBePath = (name, depth) => {
    if (extPath.has(name)) return extPath.get(name);
    extPath.set(name, false);
    const v = depth > MAX_RESOLVE_HOPS || extDefs.get(name).some((text) => {
      if (PUBLISHED_TARGET_RE.test(text)) return true;
      const t = blankCalls(text, (n) => isReader(n));
      const tm = maskStrings(t);
      for (const m of t.matchAll(/(["'])((?:\\.|(?!\1)[^\\])*)\1/g)) if (literalIsPublished(m[2])) return true;
      for (const c of findCalls(t, tm)) {
        if (['Sys.getenv', 'commandArgs', 'readline', 'file.choose'].includes(c.bare)) return true;
        if (PURE_FNS.has(c.bare) || transparent(c.bare) || PROPAGATE_FNS.has(c.bare) || APPLY_FNS.has(c.bare) || extFns.has(c.bare) || c.bare === 'function') continue;
        if (!c.args.some((a) => !isLit(a.text))) return true;
      }
      return valueIdentifiers(t).some(({ id }) => {
        if (R_CONSTANTS.has(id) || extFns.has(id) || isReader(id) || transparent(id) || APPLY_FNS.has(id)) return false;
        return extDefs.has(id) ? extMayBePath(id, depth + 1) : true;
      });
    });
    extPath.set(name, v);
    return v;
  };
  // a name or function from a file this one names is followed there only to ADD taint:
  // its text, with literal parts joined, naming the folder makes it published here
  const extTextPublished = (text) => {
    const t = notReader(text);
    if (PUBLISHED_TARGET_RE.test(t)) return true;
    const lits = [...t.matchAll(/(["'])((?:\\.|(?!\1)[^\\])*)\1/g)].map((m) => m[2]);
    return lits.some(literalIsPublished) || literalIsPublished(lits.join('/'));
  };
  const extTaintCache = new Map();
  const extTainted = (id) => {
    if (!extDefs.has(id) || localFns.has(id)) return false;
    if (!extTaintCache.has(id)) {
      extTaintCache.set(id, false);
      extTaintCache.set(id, extDefs.get(id).some((text) => extTextPublished(text)
        || valueIdentifiers(text).some((v) => v.id !== id && extTainted(v.id))
        || findCalls(text, maskStrings(text)).some((c) => extTaintingFn(c.bare))));
    }
    return extTaintCache.get(id);
  };
  const extTaintingFn = (name) => !localFns.has(name) && extFnBodies.has(name) && extFnBodies.get(name).some((b) => extTextPublished(b));

  // a. taint, to a fixpoint, per definition in lexical scope
  const taintedDefs = new Set();
  // Only what a reader returns stops a published value: a published path passed
  // through a local function, an apply call, a pure helper or any other call is
  // still published (kailot-harris/front-office#492, round 3). The assignments that reach
  // outside their own function (`<<-`, `->>`, assign()) taint by NAME, blind to
  // scope; `<-`, `=` (also inside grouping parentheses) and `->` (with the whole
  // statement on its left, across a pipe) bind only in their own function and
  // are definitions in lexical scope.
  const taintedNames = new Set();
  const taintingFns = new Set();
  const notReader = (text) => blankCalls(text, (n) => isReader(n));
  const exprTainted = (text, pos) => {
    const t = notReader(text);
    if (PUBLISHED_TARGET_RE.test(t)) return true;
    for (const s of t.matchAll(/(["'])((?:\\.|(?!\1)[^\\])*)\1/g)) if (literalIsPublished(s[2])) return true;
    const ids = valueIdentifiers(t);
    for (const g of glueExpressions(t)) ids.push(...valueIdentifiers(g.expr).map((v) => ({ id: v.id, offset: g.offset })));
    if (ids.some(({ id }) => taintedNames.has(id) || extTainted(id))) return true;
    if (ids.some(({ id, offset }) => lookup(id, pos + offset).defs.some((d) => taintedDefs.has(d)))) return true;
    if (taintingFns.size || extFnBodies.size) {
      for (const m of maskStrings(t).matchAll(CALL_HEAD_RE)) {
        const n = bareName(m[1]);
        if (taintingFns.has(n) || taintingFns.has(m[1]) || extTaintingFn(n)) return true;
      }
    }
    return literalPublished(text, pos);
  };
  // what a local function can return: its last statement and every return() in its own body
  const returnsCache = new Map();
  const fnReturns = (f) => {
    if (returnsCache.has(f)) return returnsCache.get(f);
    const out = [];
    if (masked[f.bodyStart] === '{') {
      const close = f.end - 1;
      const left = statementLeft(masked, close);
      out.push({ text: stripped.slice(close - left.length, close), start: close - left.length });
    } else {
      out.push({ text: stripped.slice(f.bodyStart, f.end), start: f.bodyStart });
    }
    for (const c of calls) {
      if (c.bare === 'return' && c.start >= f.bodyStart && c.start < f.end && innermostScope(fns, c.start) === f) {
        out.push({ text: stripped.slice(c.openIdx + 1, c.closeIdx), start: c.openIdx + 1 });
      }
    }
    returnsCache.set(f, out);
    return out;
  };
  // every assignment that reaches outside its function: the assigned name and the value text
  const assignments = [];
  for (const m of masked.matchAll(new RegExp(`(?<![A-Za-z0-9_.$@:])(${IDENT})\\s*(?:\\[\\[[^\\]\\n]*\\]\\]|\\[[^\\]\\n]*\\]|\\$${IDENT}|@${IDENT})*\\s*(<<-)`, 'g'))) {
    if (R_KEYWORDS.has(m[1])) continue;
    const rhsStart = m.index + m[0].length;
    assignments.push({ name: m[1], text: stripped.slice(rhsStart, expressionEnd(masked, rhsStart)), start: rhsStart });
  }
  for (const m of masked.matchAll(new RegExp(`->>\\s*(${IDENT})`, 'g'))) {
    const left = statementLeft(masked, m.index);
    assignments.push({ name: m[1], text: stripped.slice(m.index - left.length, m.index), start: m.index - left.length });
  }
  for (const c of calls) {
    if (c.bare !== 'assign' || c.args.length < 2) continue;
    const nm = unquoteLiteral(c.args[0].text);
    if (nm) assignments.push({ name: nm, text: c.args[1].text, start: c.args[1].start });
  }
  for (let changed = true, rounds = 0; changed && rounds < 10000; rounds += 1) {
    changed = false;
    for (const a of assignments) {
      if (!taintedNames.has(a.name) && exprTainted(a.text, a.start)) { taintedNames.add(a.name); changed = true; }
    }
    for (const d of defs) {
      if (!taintedDefs.has(d) && d.text !== OPAQUE && exprTainted(d.text, d.start)) { taintedDefs.add(d); changed = true; }
    }
    for (const f of fns) {
      if (f.name && !taintingFns.has(f.name) && fnReturns(f).some((r) => exprTainted(r.text, r.start))) { taintingFns.add(f.name); changed = true; }
    }
  }

  // b. resolution of a target: 'clean' only when every part is a literal or an
  //    understood call with every argument clean
  const resolve = (text, pos0, hops, seen) => {
    const raw = text.trim();
    const pos = pos0 + (text.length - text.trimStart().length);
    if (raw.length === 0 || hops > MAX_RESOLVE_HOPS) return 'unknown';
    if (literalPublished(raw, pos)) return 'published';
    const m0 = maskStrings(raw);
    if (/^["']/.test(raw) && unquoteLiteral(raw) !== null && m0.slice(1, -1).trim() === '') {
      if (hasCodeEscape(raw)) return 'unknown';
      return literalIsFolderParent(unquoteLiteral(raw)) ? 'unknown' : 'clean';
    }
    // a whole number token, not "starts with a digit" (N6)
    if (/^-?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?L?$/.test(raw) || /^(?:TRUE|FALSE|NULL|NA)$/.test(raw)) return 'clean';
    if ((raw.startsWith('(') || raw.startsWith('{')) && matchBracket(m0, 0) === m0.length - 1) {
      const inner = raw.slice(1, -1);
      if (raw.startsWith('(')) return resolve(inner, pos + 1, hops + 1, seen);
      // a block's value is its last statement, found as R reads statements (N6)
      const im = maskStrings(inner);
      const end = im.trimEnd().length;
      const left = statementLeft(im, end);
      return resolve(inner.slice(end - left.length, end), pos + 1 + end - left.length, hops + 1, seen);
    }
    const ifm = m0.match(/^if\s*\(/);
    if (ifm) {
      const close = matchBracket(m0, ifm[0].length - 1);
      if (close < 0) return 'unknown';
      const elseIdx = topLevelElse(m0.slice(close + 1));
      const a = elseIdx < 0 ? raw.slice(close + 1) : raw.slice(close + 1, close + 1 + elseIdx);
      const b = elseIdx < 0 ? 'NULL' : raw.slice(close + 1 + elseIdx + 4);
      const bPos = elseIdx < 0 ? pos : pos + close + 1 + elseIdx + 4;
      return combineVerdicts([resolve(a, pos + close + 1, hops + 1, seen), resolve(b, bPos, hops + 1, seen)]);
    }
    const callM = m0.match(new RegExp(`^((?:${IDENT}:::?)?${IDENT})\\s*\\(`));
    if (callM) {
      const open = callM[0].length - 1;
      const close = matchBracket(m0, open);
      if (close !== m0.trimEnd().length - 1) return 'unknown';
      const fn = bareName(callM[1]);
      if (redefined(fn)) return 'unknown';
      // a builder is clean only when every value it can take is listed (litVals) and none is in
      // the folder; a builder whose values cannot be listed is not proven (kailot-harris/front-office#494, M4)
      if (PATH_BUILDER_FNS.has(fn) || ['tempdir', 'stdout', 'stderr', 'nullfile', 'basename'].includes(fn)) {
        const vals = litVals(raw, pos, hops, seen);
        if (vals === null) return 'unknown';
        if (vals.some(literalIsPublished)) return 'published';
        return vals.some(literalIsFolderParent) ? 'unknown' : 'clean';
      }
      return 'unknown';
    }
    const idM = m0.match(new RegExp(`^(${IDENT})(?:\\$${IDENT}|\\[\\[[^\\]]*\\]\\])*$`));
    if (idM) {
      if (extSet(idM[1])) return 'unknown';
      const found = lookup(idM[1], pos);
      if (found.defs.length === 0) return 'unknown';
      const key = `${idM[1]}@${found.scope ? found.scope.start : 'top'}`;
      if (seen.has(key)) return 'cycle';
      const next = new Set(seen);
      next.add(key);
      return combineVerdicts(found.defs.map((d) => resolve(d.text, d.start, hops + 1, next)));
    }
    return 'unknown';
  };

  // may-be-path: a value that can hold a path the guard cannot see. Sources:
  // the environment (Sys.getenv), the command line, prompts, a call to an
  // unknown function with no arguments or only literal ones (`resolve_out()`),
  // a parameter bound to something unknown, a name with no definition in the
  // file. It flows through path builders, c()/list() and other containers,
  // indexing and variables. It stops at readers (what they return is data),
  // pure maths and data helpers, local functions (their results are data;
  // their bodies are analysed in place), apply calls, and unknown functions
  // given at least one non-literal argument (their result is computed data).
  const PROPAGATE_FNS = new Set(['list', 'c', 'data.frame', 'tibble', 'data.table', 'setNames', 'unname',
    'structure', 'rbind', 'cbind', 'unlist', 'ifelse', 'if_else', 'switch', 'head', 'tail', 'rev', 'sort',
    'unique', 'invisible', 'return', 'force', 'identity', 'as.list', 'rep', 'tryCatch', 'try',
    'suppressWarnings', 'suppressMessages', 'local', 'withCallingHandlers', 'coalesce', 'basename']);
  const SOURCE_FNS = new Set(['Sys.getenv', 'commandArgs', 'readline', 'file.choose', 'readLines', 'scan', 'readRDS', 'fromJSON', 'read_json']);
  const pathByDef = new Map();
  const isLit = (t) => /^\s*(?:["'][^"'\n]*["']|-?\d[\d.eE+-]*L?|TRUE|FALSE|NULL|NA)\s*$/.test(t);
  const mayBePath = (text, pos) => {
    const raw = text.trim();
    if (raw.length === 0) return false;
    if (raw.includes(OPAQUE)) return true;
    const m0 = maskStrings(raw);
    if (/^(?:function\b|\\\(|~)/.test(m0)) return false;
    const stops = (n, full) => {
      if (n === 'Sys.getenv' || n === 'commandArgs' || n === 'readline' || n === 'file.choose') return false;
      if (localFns.has(n) && n === full) return true;
      if (isReader(n) || PURE_FNS.has(n) || APPLY_FNS.has(n)) return !PATH_BUILDER_FNS.has(n) && !PROPAGATE_FNS.has(n);
      if (PATH_BUILDER_FNS.has(n) || PROPAGATE_FNS.has(n) || HARMLESS_FNS.has(n)) return false;
      return null;
    };
    let t = raw;
    // blank calls that stop the flow; an unknown call stops it only when it is given data
    t = blankCalls(t, (n, full) => stops(n, full) === true);
    const tm = maskStrings(t);
    for (const c of findCalls(t, tm)) {
      if (c.bare === 'Sys.getenv' || c.bare === 'commandArgs' || c.bare === 'readline' || c.bare === 'file.choose') return true;
      if (stops(c.bare, c.name) === null && !c.args.some((a) => !isLit(a.text) && !/^\s*(?:function\b|\\\(|~|\{)/.test(a.text))) return true;
    }
    // unknown calls given data: their own arguments are checked as sinks, their result is data
    t = blankCalls(t, (n, full) => stops(n, full) === null);
    for (const { id, offset } of valueIdentifiers(t)) {
      if (R_CONSTANTS.has(id)) continue;
      const found = lookup(id, pos + offset);
      if (found.defs.length === 0) {
        // a function passed by name (`do.call(rbind, ...)`) is not a path; any other undefined name may be
        if (localFns.has(id) || isReader(id) || transparent(id) || APPLY_FNS.has(id) || extFns.has(id)) continue;
        if (extDefs.has(id) && !extMayBePath(id, 0)) continue;
        return true;
      }
      for (const d of found.defs) {
        // a parameter of a function literal handed to another call gets its value from
        // that call, whose own arguments are checked as sink arguments
        if (d.text === OPAQUE && d.anon) continue;
        // a replaced part of a data object is data (as a writer target it is unknown)
        if (d.replacement) continue;
        if (!pathByDef.has(d)) {
          pathByDef.set(d, false);
          // a parameter a caller leaves out takes its default (in a file nobody sources)
          pathByDef.set(d, d.text === OPAQUE && d.dflt != null ? mayBePath(d.dflt, d.dfltStart) : mayBePath(d.text, d.start));
        }
        if (pathByDef.get(d)) return true;
      }
    }
    return false;
  };

  // c. indirect writers: a writer, or a local function that writes, used other
  //    than by a direct call (aliased, passed to do.call/Reduce/Map/mapply/
  //    vapply/pwalk/walk/..., named in a string for get()/match.fun()/eval(),
  //    or in backticks) cannot be followed, so the file stays scanned.
  const writerNames = new Set(Object.keys(WRITER_FORMALS));
  const writingFns = new Set();
  const fnWrites = (f) => calls.some((c) => c.start >= f.bodyStart && c.start < f.end
    && (isWriterCall(c) || writingFns.has(c.bare) || DIR_CHANGE_FNS.has(c.bare)));
  for (let changed = true; changed;) {
    changed = false;
    for (const f of fns) {
      if (f.name && !writingFns.has(f.name) && fnWrites(f)) { writingFns.add(f.name); changed = true; }
    }
  }
  // directory changers and code runners count as writers here: `do.call("setwd", ...)` (S2)
  const indirectNames = new Set([...writerNames, ...writingFns, ...DIR_CHANGE_FNS, ...CODE_TEXT_FNS]);
  // a function literal given a writer's, directory changer's or code runner's name anywhere
  // (`list(write = function`, `io$saveRDS <- function`, an R6 method, a default parameter):
  // the guard cannot tell which one a call reaches (kailot-harris/front-office#494, M1)
  const guardedNames = new Set([...writerNames, ...DIR_CHANGE_FNS, ...CODE_TEXT_FNS, 'source', 'sys.source', 'parse', 'do.call', 'get', 'match.fun']);
  for (const f of fns) {
    const n = f.looseName || f.name;
    if (n && guardedNames.has(n)) reasons.push(`a function named ${n} is defined at line ${lineAt(f.start)}`);
  }
  // a call whose function is computed (`ws[["rds"]](`, `pick("rds")(`): its arguments are
  // not read, so the file is not proven (kailot-harris/front-office#494, M7)
  for (const m of masked.matchAll(/[\])]\s*\(/g)) {
    const close = m.index;
    const open = matchBracket2(masked, close);
    const head = masked.slice(Math.max(0, open - 12), open);
    // `if (x) (y)`, `while (x) (y)`, `function(x) (y)` group an expression; they are not calls
    if (masked[close] === ')' && /(?:\bif|\bwhile|\bfor|\bfunction|\\)\s*$/.test(head)) continue;
    reasons.push(`a computed function is called at line ${lineAt(close)}`);
  }
  const indirectLocal = [];
  for (const m of masked.matchAll(new RegExp(`(?<![A-Za-z0-9_.$@])(?:${IDENT}:::?)?(${IDENT})(?![A-Za-z0-9_.])`, 'g'))) {
    const name = m[1];
    if (!indirectNames.has(name)) continue;
    const after = masked.slice(m.index + m[0].length);
    if (/^\s*\(/.test(after)) continue;
    // the name of a named argument or a parameter (`write = TRUE`)
    if (/^\s*=(?!=)/.test(after) && ['(', '['].includes(enclosingOpener(masked, m.index))) continue;
    // the definition of a local writing function
    if (writingFns.has(name) && /^\s*(?:<<?-|=)\s*(?:function\b|\\\()/.test(after)) continue;
    if (!writerNames.has(name) && !DIR_CHANGE_FNS.has(name) && !CODE_TEXT_FNS.has(name)) { indirectLocal.push({ name, line: lineAt(m.index) }); continue; }
    // a cat() or write() name used for something else is still a writer name: fail closed
    reasons.push(`${name} used other than by a direct call at line ${lineAt(m.index)}`);
  }
  for (const m of stripped.matchAll(/`([^`\n]+)`/g)) {
    if (indirectNames.has(m[1])) reasons.push(`${m[1]} named in backticks at line ${lineAt(m.index)}`);
  }
  for (let i = 0; i < stripped.length; i += 1) {
    const q = stripped[i];
    if ((q !== '"' && q !== "'") || masked[i] !== q) continue;
    let j = i + 1;
    while (j < stripped.length && !(stripped[j] === q && masked[j] === q)) j += 1;
    const body = stripped.slice(i + 1, j);
    for (const name of indirectNames) {
      const esc = name.replace(/\./g, '\\.');
      if (body.trim() === name || new RegExp(`(?<![A-Za-z0-9_.])${esc}\\s*\\(`).test(body)) {
        reasons.push(`${name} named in a string at line ${lineAt(i)}`);
        break;
      }
    }
    i = j;
  }
  for (const c of calls) {
    if (CODE_TEXT_FNS.has(c.bare) && !isLocal(c)) reasons.push(`${c.bare}() runs code the guard cannot read at line ${lineAt(c.start)}`);
    if (c.bare === 'parse' && !isLocal(c) && c.args.some((a) => a.name === 'text')) reasons.push(`parse(text = ) runs code the guard cannot read at line ${lineAt(c.start)}`);
    if (DIR_CHANGE_FNS.has(c.bare) && !isLocal(c)) reasons.push(`${c.bare}() changes the working directory at line ${lineAt(c.start)}`);
  }

  // d. writer targets
  const writeVerdict = (c) => {
    const spec = WRITER_FORMALS[writerKey(c)];
    const left = statementLeft(masked, c.start);
    const ops = [...left.matchAll(/%[^%\n]*%|\|>/g)].map((m) => m[0]);
    const directPipe = /(?:\|>|%>%)\s*$/.test(left) && ops.every((o) => o === '|>' || o === '%>%');
    const argMasked = masked.slice(c.openIdx + 1, c.closeIdx);
    let target;
    let verdict;
    if (ops.length > 0 && !directPipe) {
      target = '(a pipe or %op% earlier in the statement)';
      verdict = 'unknown';
    } else if (/(?<![A-Za-z0-9_.])[._](?![A-Za-z0-9_.])/.test(argMasked)) {
      target = '(a `.` or `_` placeholder)';
      verdict = 'unknown';
    } else if (c.args.some((x) => x.text.trim() === '...' || /^\.\.\d+$/.test(x.text.trim()))) {
      // `...` forwarded from a wrapper can fill any slot, the target included
      target = '(`...` forwarded)';
      verdict = 'unknown';
    } else {
      const piped = directPipe;
      const args = piped ? [{ name: null, text: OPAQUE, start: c.start, piped: true }, ...c.args] : c.args;
      const a = matchArg(args, spec.formals, spec.target, spec.aliases || []);
      const positional = args.filter((x) => x.name === null).length;
      // R matches a shortened name (`fil =`) to a formal it starts: a name that is not an
      // exact listed formal but starts one is not followed (kailot-harris/front-office#494, M3)
      const exactNames = new Set([...spec.formals, ...(spec.aliases || []), ...(spec.also || [])]);
      const unmodelledName = args.some((x) => x.name && !exactNames.has(x.name)
        && (spec.complete === true || spec.formals.some((f) => f !== '...' && f.startsWith(x.name))
          || [spec.target, ...(spec.aliases || []), ...(spec.also || [])].some((f) => f.startsWith(x.name))));
      if (piped && c.args.some((x) => exprTainted(x.text, x.start))) {
        target = 'piped call with a published argument';
        verdict = 'published';
      } else if ((a && a.piped) || (spec.complete && positional > spec.formals.length) || unmodelledName) {
        target = a && a.piped ? '(piped value)' : '(arguments the guard does not model)';
        verdict = 'unknown';
      } else if (!a) {
        target = spec.default ?? '(missing)';
        verdict = spec.default ? 'clean' : 'unknown';
      } else {
        target = a.text.trim();
        verdict = exprTainted(a.text, a.start) ? 'published' : resolve(a.text, a.start, 0, new Set());
        if (verdict === 'cycle') verdict = 'unknown';
      }
      // writers with a second target (write_rds_csv_pair_atomic's csv_path)
      for (const extra of spec.also || []) {
        const b = matchArg(args, spec.formals, extra);
        if (!b || verdict !== 'clean') continue;
        const v = exprTainted(b.text, b.start) ? 'published' : resolve(b.text, b.start, 0, new Set());
        if (v !== 'clean') { target = b.text.trim(); verdict = v === 'cycle' ? 'unknown' : v; }
      }
    }
    return { fn: c.bare, line: lineAt(c.start), target: collapseSnippet(target, 100), verdict };
  };
  const writerCalls = calls.filter(isWriterCall);
  for (const c of writerCalls) result.writes.push(writeVerdict(c));
  // a local writing function used other than by direct calls is safe only when
  // no write in the file turns unclean with its parameters unknown
  for (const { name, line } of indirectLocal) {
    for (const f of fns.filter((g) => g.name === name)) {
      forcedOpaque = f;
      // only writes that were clean before and are not clean with its parameters unknown
      const bad = writerCalls.map(writeVerdict).find((w, k) => w.verdict !== 'clean' && result.writes[k].verdict === 'clean');
      forcedOpaque = null;
      if (bad) { reasons.push(`${name} writes and is used other than by a direct call at line ${line} (with its arguments unknown, ${bad.fn}() at line ${bad.line} is not clean)`); break; }
    }
  }


  // e. sinks: any call the guard does not know (not a reader, path builder,
  //    harmless or pure helper, writer, or local function, whose body is
  //    analysed in place) that receives a published value, or a value that is
  //    neither a clean literal path nor data
  const sinks = [];
  const fileExists = typeof options.fileExists === 'function' ? options.fileExists : () => false;
  for (const c of calls) {
    const fn = c.bare;
    // code from another file runs here: the file must be a literal path to a file in the repo
    if (!isLocal(c) && (fn === 'source' || fn === 'sys.source' || (fn === 'parse' && !c.args.some((a) => a.name === 'text')))) {
      const a = matchArg(c.args, fn === 'sys.source' ? ['file', 'envir'] : ['file'], 'file');
      const vals = a ? litVals(a.text, a.start, 0, new Set()) : null;
      if (!vals || !vals.every((v) => fileExists(v))) {
        sinks.push({ fn: c.name, line: lineAt(c.start), why: `code from ${a ? collapseSnippet(a.text.trim(), 60) : '(no file)'}, not a literal path to a file in the repo, run by` });
      }
      continue;
    }
    // a published value handed to a local function that writes, through `...` or an
    // argument the guard cannot bind to a named parameter (named ones are bound and
    // followed to the writes in its body)
    const dotsArg = (f, arg) => {
      const names = f.params.map((q) => q.name);
      if (arg.name) return !names.includes(arg.name);
      const free = names.filter((n) => !c.args.some((x) => x.name === n));
      return c.args.filter((x) => x.name === null).indexOf(arg) >= free.length;
    };
    if (isLocal(c) && writingFns.has(c.bare)
      && c.args.some((a) => fns.some((f) => f.name === c.bare && dotsArg(f, a)) && exprTainted(a.text, a.start))) {
      sinks.push({ fn: c.name, line: lineAt(c.start), why: 'published path passed to the writing function' });
      continue;
    }
    if (isReader(fn) || isLocal(c) || isWriterCall(c) || transparent(fn)) continue;
    if (fn === 'cat' || fn === 'function' || DIR_CHANGE_FNS.has(fn)) continue;
    // the function an apply call or do.call() runs is judged by name above (indirect
    // writers); here only the values it is given count
    const fnSlot = APPLY_FNS.has(fn) || fn === 'do.call'
      ? (c.args.find((a) => ['FUN', '.f', 'f', 'what'].includes(a.name)) || c.args.filter((a) => a.name === null)[fn === 'do.call' || fn === 'Reduce' || fn === 'Map' || fn === 'mapply' || fn === 'Filter' ? 0 : fn === 'apply' || fn === 'tapply' ? 2 : 1])
      : null;
    for (const a of c.args) {
      // a code block or function literal argument is analysed statement by statement
      if (/^\s*(?:\{|function\b|\\\(|~)/.test(a.text)) continue;
      if (a === fnSlot && new RegExp(`^\\s*(?:(?:${IDENT}:::?)?${IDENT}|\`[^\`]+\`|"[^"]*"|'[^']*')\\s*$`).test(a.text)) continue;
      if (exprTainted(a.text, a.start)) {
        sinks.push({ fn: c.name, line: lineAt(c.start), why: 'published path passed to' });
        break;
      }
      const v = resolve(a.text, a.start, 0, new Set());
      if (v !== 'clean' && mayBePath(a.text, a.start)) {
        sinks.push({ fn: c.name, line: lineAt(c.start), why: `unresolved value ${collapseSnippet(a.text.trim(), 60)} passed to` });
        break;
      }
    }
  }

  // g. the closed world (kailot-harris/front-office#494, round 2). A file is dropped only when every call
  //    and every binding form in it is one the classifier knows and has judged:
  //    - a call is a writer in WRITER_FORMALS (its targets judged in d), a top-level function
  //      of this file (its body is judged here, statement by statement), a function of a
  //      sourced file that passed judgeSourcedText(), or a KNOWN_FNS name that nothing in the
  //      file or its sourced files redefines; do.call() and apply calls must name such a
  //      function or pass a function literal;
  //    - a name is bound only by `<-`, `=`, `->`, a for loop or a function parameter;
  //      `<<-`, `->>`, `.GlobalEnv`, environment objects and any %op% not in KNOWN_OPS
  //      keep the file (assign(), delayedAssign(), with(), within(), eval() are unknown calls);
  //    - every source() runs a file the guard has read and judged by the same rule;
  //    - every match of the entry's writer regex (and cat() with file =) is a call judged in d.
  const knownCallee = (text) => {
    const t = text.trim();
    if (/^(?:function\b|\\\(|~)/.test(t)) return true;
    const u = /^["']/.test(t) ? unquoteLiteral(t) : t;
    if (u === null || !new RegExp(`^(?:${IDENT}:::?)?${IDENT}$`).test(u)) return false;
    const n = bareName(u);
    if (u === n && (localFns.has(n) || judgedFns.has(n))) return true;
    return KNOWN_FNS.has(n) && !redefined(n);
  };
  reasons.push(...sourceReasons);
  for (const c of calls) {
    const at = `at line ${lineAt(c.start)}`;
    if (isWriterCall(c)) continue;
    if (c.member) { reasons.push(`${c.name}() ${at} is a call on an object the guard cannot follow`); continue; }
    const n = c.bare;
    if (isLocal(c) || (c.name === n && judgedFns.has(n))) continue;
    if (!KNOWN_FNS.has(n)) { reasons.push(`${c.name}() ${at} is a function the guard does not know`); continue; }
    if (redefined(n) && !(c.name === n && localFns.has(n))) { reasons.push(`${c.name}() ${at} is redefined in this file or a sourced file`); continue; }
    if (n === 'local' && c.args.some((a) => a.name === 'envir' || a.name === 'e')) { reasons.push(`local(envir =) ${at} runs code in another environment`); continue; }
    if (APPLY_FNS.has(n) || n === 'do.call') {
      const slot = c.args.find((a) => ['FUN', '.f', 'f', 'what'].includes(a.name))
        || c.args.filter((a) => a.name === null)[n === 'do.call' || n === 'Reduce' || n === 'Map' || n === 'mapply' || n === 'Filter' ? 0 : n === 'apply' || n === 'tapply' ? 2 : 1];
      if (!slot || !knownCallee(slot.text)) reasons.push(`${c.name}() ${at} runs a function the guard cannot name`);
    }
  }
  for (const m of masked.matchAll(/<<-|->>|\.GlobalEnv\b|%[^%\n]*%/g)) {
    if (!KNOWN_OPS.has(m[0])) reasons.push(`${m[0]} at line ${lineAt(m.index)} binds or reaches a name the guard does not follow`);
  }
  // B. every writer the entry sees must be a call judged in d (N4)
  for (const m of masked.matchAll(new RegExp(WRITER_CALL_RE.source, 'g'))) {
    const open = m.index + m[0].length - 1;
    if (!calls.some((c) => c.openIdx === open && isWriterCall(c))) reasons.push(`${m[1]}( at line ${lineAt(m.index)} is a writer call the guard cannot judge`);
  }
  for (const m of masked.matchAll(CAT_CALL_RE)) {
    const open = m.index + m[0].length - 1;
    if (!calls.some((c) => c.openIdx === open && writerKey(c) === 'cat')) reasons.push(`cat( at line ${lineAt(m.index)} is a call the guard cannot judge`);
  }

  // f. verdict
  for (const w of result.writes) {
    if (w.verdict === 'published') reasons.push(`${w.fn}() at line ${w.line} writes to the published folder`);
    else if (w.verdict !== 'clean') reasons.push(`${w.fn}() at line ${w.line} has an unresolved target: ${w.target}`);
  }
  for (const s of sinks) reasons.push(`${s.why} ${s.fn}() at line ${s.line}`);
  result.published = reasons.length > 0;
  return result;
}

function collectPipelineStageRefs(rootDir, sport, sportFileSet) {
  const stageRefs = new Set();
  const pipelineFiles = [`${sport}/run_full_pipeline.R`];
  const registryPath = `${sport}/pipeline_stages.R`;
  if (sportFileSet.has(registryPath)) {
    pipelineFiles.push(registryPath);
  }

  for (const relPipeline of pipelineFiles) {
    if (!sportFileSet.has(relPipeline)) continue;
    const absPipeline = join(rootDir, relPipeline);
    let stripped;
    try {
      stripped = stripRCommentsPreserveLines(readFileSync(absPipeline, 'utf8'));
    } catch {
      continue;
    }
    for (const m of stripped.matchAll(R_SCRIPT_REF_RE)) {
      const candidate = `${sport}/${m[1].replace(/^\.\//, '')}`;
      if (sportFileSet.has(candidate)) {
        stageRefs.add(candidate);
      }
    }
  }

  return stageRefs;
}

function collectTargetFiles(rootDir) {
  const collected = [];

  for (const sport of SPORTS) {
    const sportDir = join(rootDir, sport);
    if (!existsSync(sportDir)) continue;

    const allSportRFiles = [];
    function walk(dir) {
      let entries;
      try {
        entries = readdirSync(dir, { withFileTypes: true });
      } catch {
        return;
      }
      for (const entry of entries) {
        if (SKIP_DIRS.has(entry.name)) continue;
        if (entry.isSymbolicLink()) continue;
        const fullPath = join(dir, entry.name);
        if (entry.isDirectory()) {
          walk(fullPath);
        } else if (entry.isFile() && /\.R$/i.test(entry.name)) {
          allSportRFiles.push({
            name: entry.name,
            absPath: fullPath,
            relPath: relative(rootDir, fullPath).replace(/\\/g, '/'),
          });
        }
      }
    }

    walk(sportDir);
    const sportFileSet = new Set(allSportRFiles.map((f) => f.relPath));
    const stageRefs = collectPipelineStageRefs(rootDir, sport, sportFileSet);
    // Base names that other R files of the sport mention as "<name>.R" (sourced,
    // run or listed): those files' functions can be called from outside with
    // any argument, so their parameters are unknown.
    const strippedByPath = new Map();
    const mentionedBy = new Map();
    for (const file of allSportRFiles) {
      let text;
      try {
        text = stripRCommentsPreserveLines(readFileSync(file.absPath, 'utf8'));
      } catch {
        text = '';
      }
      strippedByPath.set(file.relPath, text);
      for (const m of text.matchAll(/['"]([^'"\n]*\.R)['"]/gi)) {
        const base = m[1].replace(/^.*[\\/]/, '').toLowerCase();
        if (!mentionedBy.has(base)) mentionedBy.set(base, new Set());
        mentionedBy.get(base).add(file.relPath);
      }
    }
    const sourcedByOthers = (file) => [...(mentionedBy.get(file.name.toLowerCase()) || [])].some((p) => p !== file.relPath);
    // texts of the files this file names as "<name>.R" (what it may source)
    const sourcedTexts = (file) => allSportRFiles
      .filter((f) => f.relPath !== file.relPath && (mentionedBy.get(f.name.toLowerCase()) || new Set()).has(file.relPath))
      .map((f) => strippedByPath.get(f.relPath) || '');

    // a literal path given to source()/sys.source()/parse(file =): a file of the sport, from the
    // sport folder (where the pipelines run) or the file's own folder
    const existsFor = (file) => (lit) => {
      if (typeof lit !== 'string' || lit === '' || isAbsolute(lit) || /^~/.test(lit)) return false;
      return [sportDir, dirname(file.absPath)].some((base) => {
        const full = resolvePath(base, lit);
        const rel = relative(rootDir, full).replace(/\\/g, '/');
        return sportFileSet.has(rel);
      });
    };
    // the text of a file a literal source() path names, so the classifier can judge it (A3)
    const readSourcedFor = (file) => (lit) => {
      if (typeof lit !== 'string' || lit === '' || isAbsolute(lit) || /^~/.test(lit)) return null;
      for (const base of [sportDir, dirname(file.absPath)]) {
        const rel = relative(rootDir, resolvePath(base, lit)).replace(/\\/g, '/');
        if (strippedByPath.has(rel)) return strippedByPath.get(rel);
      }
      return null;
    };
    for (const file of allSportRFiles) {
      const reasons = [];
      if (TARGET_FILE_RE.test(file.name)) {
        reasons.push('build_or_export_floor');
      }
      if (stageRefs.has(file.relPath)) {
        reasons.push('pipeline_stage');
      }
      const stripped = strippedByPath.get(file.relPath) || '';
      if (hasFileWriterCall(stripped)
        && classifyPublishedWriter(stripped, { sourced: sourcedByOthers(file), sourcedTexts: sourcedTexts(file), fileExists: existsFor(file), readSourced: readSourcedFor(file) }).published) {
        reasons.push('published_writer');
      }
      if (reasons.length > 0) {
        collected.push({
          absPath: file.absPath,
          relPath: file.relPath,
          reasons,
        });
      }
    }
  }

  collected.sort((a, b) => a.relPath.localeCompare(b.relPath));
  return collected;
}

/** Scans the target tree and applies the reviewed allow-list. */
export function scanRepository({ rootDir = DEFAULT_ROOT, allowlistPath = DEFAULT_ALLOWLIST } = {}) {
  const { entries: allowlist, exclusions } = loadAllowlist(allowlistPath);
  const exclusionMap = new Map(exclusions.map((e) => [e.file, e]));
  const files = collectTargetFiles(rootDir);

  if (files.length === 0) {
    throw new Error(`No target R files found under ${SPORTS.join('/, ')}/ in ${rootDir}`);
  }

  const violations = [];
  const scannedFiles = [];
  const excludedFiles = [];
  let allowlistedHits = 0;

  for (const { absPath, relPath, reasons } of files) {
    const excluded = exclusionMap.get(relPath);
    if (excluded) {
      excludedFiles.push({ file: relPath, reasons, justification: excluded.justification });
      continue;
    }

    scannedFiles.push({ file: relPath, reasons });
    const { findings, hasSetSeed } = scanFile(absPath, relPath);
    for (const finding of findings) {
      const matchedAllow = allowlist.find(
        (entry) =>
          entry.file === finding.file &&
          entry.rule === finding.rule &&
          (entry.regex.test(finding.match) || entry.regex.test(finding.context))
      );

      if (matchedAllow) {
        if (finding.rule === RULES.UNREVIEWED_RNG && !hasSetSeed) {
          violations.push({
            ...finding,
            note: 'Allow-listed RNG requires set.seed() in the same file, but none was found.',
          });
        } else {
          allowlistedHits += 1;
        }
      } else {
        violations.push(finding);
      }
    }
  }

  return {
    filesScanned: scannedFiles.length,
    scannedFiles,
    excludedFiles,
    allowlistEntries: allowlist.length,
    allowlistedHits,
    violations,
  };
}

function parseCliArgs(argv) {
  let rootDir = process.env.FABRICATION_GUARD_ROOT || DEFAULT_ROOT;
  let allowlistPath = process.env.FABRICATION_GUARD_ALLOWLIST || DEFAULT_ALLOWLIST;

  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === '--root' && argv[i + 1]) {
      rootDir = resolve(argv[i + 1]);
      i += 1;
    } else if (argv[i] === '--allowlist' && argv[i + 1]) {
      allowlistPath = resolve(argv[i + 1]);
      i += 1;
    } else {
      throw new Error(`Unknown or incomplete argument: ${argv[i]}`);
    }
  }

  return { rootDir, allowlistPath };
}

function main() {
  let opts;
  try {
    opts = parseCliArgs(process.argv.slice(2));
  } catch (err) {
    console.error(`check_fabrication_idioms: ${err.message}`);
    process.exit(1);
  }

  let report;
  try {
    report = scanRepository(opts);
  } catch (err) {
    console.error(`check_fabrication_idioms: ERROR -- ${err.message}`);
    process.exit(1);
  }

  for (const f of report.scannedFiles) {
    console.log(`  [SCAN] ${f.file} (reasons: ${f.reasons.join(', ')})`);
  }
  for (const ex of report.excludedFiles) {
    console.log(`  [EXCLUDED] ${ex.file} (reasons: ${ex.reasons.join(', ')}; justification: ${ex.justification})`);
  }

  if (report.violations.length > 0) {
    console.error(
      `check_fabrication_idioms: FAILED -- ${report.violations.length} unreviewed fabrication idiom(s) detected across ${report.filesScanned} file(s):`
    );
    for (const v of report.violations) {
      const note = v.note ? ` [${v.note}]` : '';
      console.error(`  - ${v.file}:${v.line} [${v.rule}] ${collapseSnippet(v.match, 120)}${note}`);
    }
    console.error('');
    console.error('Fix: remove the fabrication idiom from the R script (preferred), or if it is a');
    console.error('verified structural constant / seeded simulator, add an audited entry to');
    console.error('tools/fabrication_guard_allowlist.json with file, rule, pattern, and a one-line justification.');
    process.exit(1);
  }

  console.log(
    `check_fabrication_idioms: OK -- scanned ${report.filesScanned} R file(s) across ${SPORTS.length} sports (${report.excludedFiles.length} excluded, ${report.allowlistedHits} allow-listed hit(s), 0 violations)`
  );
}

const isMain =
  Boolean(process.argv[1]) &&
  existsSync(resolve(process.argv[1])) &&
  realpathSync(resolve(process.argv[1])) === realpathSync(fileURLToPath(import.meta.url));

if (isMain) {
  main();
}
