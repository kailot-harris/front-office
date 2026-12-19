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
 *      into `raw()`, in a file referencing `WEB_DATA_DIR`, `WEB_JSON_*`, or
 *      `web/public/data` (front-office#493).
 *   2. `pipeline_stage`: any R script sourced or run by `run_full_pipeline.R`
 *      (including via `pipeline_stages.R`).
 *   3. `build_or_export_floor`: any `build_*.R` or `export_*.R` filename floor.
 *
 * Checks for four classes of synthetic data fabrication idioms:
 *   1. `unreviewed_rng`: RNG calls (`runif(`, `rnorm(`, `sample(`, etc.) outside
 *      reviewed allow-list entries (which must also carry `set.seed(` in-file).
 *   2. `player_name_override`: Player-name literal conditional overrides
 *      (`grepl("<Player Name>"`, `str_detect(..., "<Player Name>")`, or
 *      `player_name == "<Player Name>"`), not a fixed header searched in log
 *      output or a message field (`out`, `$detail`, `$notes_headline`).
 *   3. `affine_clamp_formula`: `clamp(` calls or nested `pmin`/`pmax` clamps
 *      combining arithmetic/weights (excluding pure epsilon clips, by literal or
 *      a clip/eps-named constant, of a value or a whole pnorm/plogis call, and
 *      nonparametric `percent_rank(` scalers).
 *   4. `hardcoded_metric_vector`: Hard-coded `tribble(` tables or numeric
 *      vector literals `c(num, num, num, ...)` (outside `%in% c(...)` filters,
 *      all-zero named counters, and direct `identical()`/`expect_identical()`
 *      arguments).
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
import { join, dirname, relative, resolve } from 'node:path';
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
export const WRITER_CALL_RE = new RegExp(
  `(?<![A-Za-z0-9_.$@])(${[...WRITER_NAMES].sort((a, b) => b.length - a.length).map(escapeRe).join('|')})\\s*\\(`
);
// cat() writes a file only with a file = argument.
const CAT_CALL_RE = /(?<![A-Za-z0-9_.$@])cat\s*\(/g;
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
// Last name in a target such as `out`, `F4$detail`, `x[["notes"]]`.
const MESSAGE_TARGET_RE = /(?:^|[$@\[\s"'])(?:out|output|stdout|stderr|log|detail|details|notes|notes_headline|message|messages|msg)["'\]]*$/;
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

    // A fixed header or message searched in log output or a free-text field
    // (`out`, `F4$detail`, `sc$notes_headline`) is not a player name (#493).
    if (!PLAYER_VAR_HINT_RE.test(targetArg) && MESSAGE_TARGET_RE.test(targetArg.trim())) {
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

// A clip through a named constant (#493): low bound `NAME`, high bound
// `1 - NAME`, where NAME says clip/eps (`clip`, `LIVE_WP_PROB_CLIP`, `eps`).
const EPS_NAME_RE = /^[A-Za-z_.][A-Za-z0-9_.]*$/;
const EPS_NAME_HINT_RE = /clip|eps/i;
const EPS_NAME_HIGH_RE = /^1\s*-\s*([A-Za-z_.][A-Za-z0-9_.]*)$/;
// A probability link call as the whole clipped value: pnorm(...), stats::plogis(...).
const PROB_LINK_CALL_RE = /^(?:stats::)?(?:pnorm|plogis)\s*\(/;

function isWholeCall(text) {
  const open = text.indexOf('(');
  const call = open >= 0 ? extractBalancedParens(text, open) : null;
  return Boolean(call) && call.endIndex === text.length;
}

function isPureProbabilityEpsilonClip(outerArgs, innerArgs) {
  const allArgs = [...outerArgs, ...innerArgs].map((a) => a.trim());
  const hasLowEps = allArgs.some((t) => EPS_LOW_RE.test(t));
  const hasHighEps = allArgs.some((t) => EPS_HIGH_RE.test(t));
  const lowNames = new Set(allArgs.filter((t) => EPS_NAME_RE.test(t) && EPS_NAME_HINT_RE.test(t)));
  const names = new Set(
    allArgs.map((t) => EPS_NAME_HIGH_RE.exec(t)?.[1]).filter((n) => n && lowNames.has(n))
  );
  if (!(hasLowEps && hasHighEps) && names.size === 0) return false;

  const isBound = (t) =>
    EPS_LOW_RE.test(t) || EPS_HIGH_RE.test(t) || names.has(t) || names.has(EPS_NAME_HIGH_RE.exec(t)?.[1]);
  const valueArgs = innerArgs.map((a) => a.trim()).filter((t) => !isBound(t));
  return valueArgs.every((t) => !/[+\-*/]/.test(t) || (PROB_LINK_CALL_RE.test(t) && isWholeCall(t)));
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
    if (isPureProbabilityEpsilonClip(outerArgs, innerArgs)) continue;

    // Strip epsilon upper-bound pattern `1 - 1e-6` and unary minus on numeric
    // literals (e.g. `pmax(-4, pmin(4, x))`) before testing for arithmetic.
    const bodyForArith = call.text
      .slice(1, -1)
      .replace(/1\s*-\s*(?:1e-\d+|eps)\b/gi, '')
      .replace(/(^|[(\[,=+\-*/])\s*-(?=\s*(?:\d|\.\d))/g, '$1');
    if (!/[+\-*/]/.test(bodyForArith)) continue;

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

// `c(live = 0L, season_final = 0L, archived = 0L)`: every element named and zero (#493).
function isZeroCounterInit(args) {
  return args.length > 0 && args.every((a) => /^[A-Za-z_.][A-Za-z0-9_.]*\s*=\s*0(?:\.0*)?L?$/.test(a.trim()));
}

// The vector is itself a top-level argument of identical() or expect_identical():
// a contract check or test expectation, compared and never published (#493).
function isDirectIdenticalArg(text, cIndex) {
  let depth = 0;
  let i = cIndex - 1;
  for (; i >= 0; i -= 1) {
    const ch = text[i];
    if (ch === ')' || ch === ']') depth += 1;
    else if (ch === '(' || ch === '[') {
      if (depth === 0) break;
      depth -= 1;
    }
  }
  if (i < 0 || text[i] !== '(') return false;
  const before = text.slice(i + 1, cIndex);
  if (!/^\s*$/.test(before) && !/,\s*$/.test(before)) return false;
  return /(?<![A-Za-z0-9_.])(?:testthat::)?(?:identical|expect_identical)\s*$/.test(text.slice(Math.max(0, i - 40), i));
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
    if (isZeroCounterInit(args)) continue;
    if (isDirectIdenticalArg(stripped, m.index)) continue;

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
  return target !== undefined && IN_MEMORY_TARGET_RE.test(target.trim());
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

    for (const file of allSportRFiles) {
      const reasons = [];
      if (TARGET_FILE_RE.test(file.name)) {
        reasons.push('build_or_export_floor');
      }
      if (stageRefs.has(file.relPath)) {
        reasons.push('pipeline_stage');
      }
      let raw;
      try {
        raw = readFileSync(file.absPath, 'utf8');
      } catch {
        raw = '';
      }
      const stripped = stripRCommentsPreserveLines(raw);
      if (hasFileWriterCall(stripped) && PUBLISHED_TARGET_RE.test(stripped)) {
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
