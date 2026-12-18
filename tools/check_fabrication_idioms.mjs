#!/usr/bin/env node
/**
 * Static veracity guard for R pipeline builders, stage scripts, and web data
 * writers (front-office#108, front-office#228).
 *
 * Scans R scripts under this repo's four read-only sport subtree mirrors
 * (`mlb/`, `nba/`, `nfl/`, `wnba/`, skipping `node_modules`, `.git`, `renv`,
 * and `archive`) selected by behavior:
 *   1. `published_writer` (front-office#492): a file with a `write_json(`,
 *      `writeLines(` or `saveRDS(` call (WRITER_CALL_RE) that also names the
 *      published data folder (`WEB_DATA_DIR`, `WEB_JSON_*`, `web/public/data`,
 *      PUBLISHED_TARGET_RE) AND whose writes can reach that folder, judged by
 *      classifyPublishedWriter(): some write's target (any writer in
 *      WRITER_FORMALS, followed through in-file variables and local functions)
 *      is published, some target cannot be resolved, or a published path is
 *      handed to a function the guard does not know (fail closed). Merely
 *      reading a published file (fromJSON, readRDS, file.exists, ...) does
 *      not make a file a published writer.
 *   2. `pipeline_stage`: any R script sourced or run by `run_full_pipeline.R`
 *      (including via `pipeline_stages.R`).
 *   3. `build_or_export_floor`: any `build_*.R` or `export_*.R` filename floor.
 *
 * Checks for four classes of synthetic data fabrication idioms:
 *   1. `unreviewed_rng`: RNG calls (`runif(`, `rnorm(`, `sample(`, etc.) outside
 *      reviewed allow-list entries (which must also carry `set.seed(` in-file).
 *   2. `player_name_override`: Player-name literal conditional overrides
 *      (`grepl("<Player Name>"`, `str_detect(..., "<Player Name>")`, or
 *      `player_name == "<Player Name>"`).
 *   3. `affine_clamp_formula`: `clamp(` calls or nested `pmin`/`pmax` clamps
 *      combining arithmetic/weights (excluding pure epsilon log-loss clips and
 *      nonparametric `percent_rank(` scalers).
 *   4. `hardcoded_metric_vector`: Hard-coded `tribble(` tables or numeric
 *      vector literals `c(num, num, num, ...)` (outside `%in% c(...)` filters).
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
export const WRITER_CALL_RE = /(?<![A-Za-z0-9_.])(write_json|writeLines|saveRDS)\s*\(/;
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
const EPS_LOW_RE = /^(?:1e-\d+|eps)$/i;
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

function isPureProbabilityEpsilonClip(outerArgs, innerArgs) {
  const allArgs = [...outerArgs, ...innerArgs];
  const hasLowEps = allArgs.some((a) => EPS_LOW_RE.test(a.trim()));
  const hasHighEps = allArgs.some((a) => EPS_HIGH_RE.test(a.trim()));
  if (!hasLowEps || !hasHighEps) return false;

  const valueArgs = innerArgs.filter((a) => {
    const t = a.trim();
    return !EPS_LOW_RE.test(t) && !EPS_HIGH_RE.test(t);
  });
  return valueArgs.every((a) => !/[+\-*/]/.test(a) || /^pnorm\s*\(/.test(a.trim()));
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
// published_writer classification by write TARGET (front-office#492)
// ---------------------------------------------------------------------------
//
// A file is a published writer when the published data folder can reach a
// place where the file writes. It is decided in four steps, all on the
// comment-stripped source:
//
//   a. Taint. An expression is "published" when its text matches
//      PUBLISHED_TARGET_RE or it uses a variable whose definition is published
//      (including names inside glue "{...}" templates). Definitions are `<-`,
//      `<<-`, `=`, `->`, `assign()`, `for (v in ...)`, the arguments at every
//      in-file call of a local function, the vectors of an apply call that
//      runs a function (anonymous or by name), and parameter defaults when the
//      function's callers are visible. A name sees every definition in its own
//      and all enclosing scopes (a local assignment may be conditional), up to
//      the function whose parameter binds it. Taint is followed to a fixpoint.
//      Text inside a READER call (fromJSON, readRDS, file.exists, ...) does not
//      taint: the value read back is data, not a path.
//   b. Writer targets. For every writer call (WRITER_FORMALS) the target
//      argument is matched as R matches arguments (by name, then position; a
//      missing target falls back to the writer's own default). A piped call
//      (`x |> saveRDS(p)`, `x %>% writeLines(p)`) gets the piped value as its
//      first argument; if any argument of a piped writer is published, the
//      write is published. The target is published when tainted; otherwise
//      EVERY part of it must resolve to a literal: every component of
//      file.path/paste0/paste, every %s value of sprintf (numeric %d/%f
//      conversions cannot carry a folder), every {expr} of glue, tempfile's
//      tmpdir, through variables (at most MAX_RESOLVE_HOPS hops). Anything else
//      is UNRESOLVED: Sys.getenv() (the environment can point anywhere), an
//      unknown function's result, a variable with no in-file definition, a
//      parameter of a function nobody in the file calls (even with a literal
//      default: another file may pass a published path), the piped value as
//      the target, more positional arguments than the writer takes, a chain
//      that is too long.
//   c. Sinks. A published expression handed to any call the guard does not
//      know as a reader, a path builder, a harmless data/printing helper, a
//      writer (judged in b) or a function defined in the same file (followed
//      through its parameters) is a SINK: for example a shared
//      `write_json_atomic(x, file.path(WEB_DATA_DIR, ...))` helper defined in
//      another file. So is a path-like argument (a path-building call or a
//      plain name) that does not resolve, handed to an unknown function whose
//      name has a writing word (WRITERISH_NAME_RE: write, save, export, ...).
//   d. Verdict. A file that never names the published folder is not a
//      published writer. A file that does is one when any writer target is
//      published, any writer target is unresolved, or any sink exists
//      (fail closed). Only a file whose every write resolves to a
//      non-published place and whose published paths reach only readers and
//      harmless helpers leaves the class.
//
// collectTargetFiles() still asks this only of files with a WRITER_CALL_RE
// call, so the class can only shrink against the old rule. Widening that
// entry to every WRITER_FORMALS writer and to sinks is front-office#493.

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
  ggsave: { formals: ['filename', 'plot', 'device', 'path'], target: 'filename' },
};

/** Calls that only read: published paths inside them never taint or sink. */
export const READER_FNS = new Set([
  'fromJSON', 'read_json', 'readRDS', 'read_rds', 'readLines', 'read_lines', 'read_file',
  'read.csv', 'read.csv2', 'read.table', 'read.delim', 'read_csv', 'read_tsv', 'read_delim', 'fread',
  'readBin', 'readChar', 'scan', 'load', 'file.exists', 'dir.exists', 'file.info', 'file.mtime',
  'file.size', 'file.access', 'list.files', 'list.dirs', 'dir', 'md5sum', 'sha256sum', 'digest',
  'validate', 'stream_in', 'parse_json',
]);

/** Path builders: their result is a path, its root is the first component. */
const PATH_BUILDER_FNS = new Set([
  'file.path', 'paste0', 'paste', 'sprintf', 'normalizePath', 'path.expand', 'dirname',
  'file', 'gzfile', 'bzfile', 'xzfile', 'here', 'path', 'tempfile', 'Sys.getenv', 'sub', 'gsub',
  'enc2utf8', 'as.character', 'glue', 'str_c', 'trimws',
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
  'lapply', 'sapply', 'vapply', 'mapply', 'Map', 'Filter', 'map', 'map_chr', 'map_dfr', 'map_lgl',
  'map_int', 'map_dbl', 'walk', 'for_each', 'Reduce', 'walk2', 'map2', 'pwalk', 'pmap', 'iwalk', 'imap',
]);

/** Helper names that look like they write: an unresolved path handed to one keeps a file in the class. */
// matched against each `_`/`.`-separated word of the name (so `compute` is not `put`)
const WRITERISH_NAME_RE = /(?:^|[_.])(?:write|writes|save|saves|export|exports|publish|copy|rename|move|dump|persist|emit|store|upload|sync|put)(?:[_.]|$)/i;

/** Placeholder definition text for a value the guard cannot see (always resolves to unknown). */
const OPAQUE = '\u0000opaque';

const R_KEYWORDS = new Set(['if', 'for', 'while', 'function', 'repeat', 'return', 'else', 'in', 'next', 'break', 'TRUE', 'FALSE', 'NULL', 'NA', 'Inf', 'NaN', 'NA_character_', 'NA_integer_', 'NA_real_']);
const IDENT = '[A-Za-z.][A-Za-z0-9_.]*';
const CALL_NAME = `((?:${IDENT}:::?)?${IDENT}(?:\\$${IDENT})*)`;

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
    calls.push({ name, bare: bareName(name), start: m.index, openIdx, closeIdx, args: callArgs(stripped, masked, openIdx, closeIdx) });
  }
  return calls;
}

/** Function literals with their parameter list, body extent and assigned name. */
function findFunctions(stripped, masked) {
  const fns = [];
  const re = /(?<![A-Za-z0-9_.])(?:function\s*|\\)\(/g;
  const nameRe = new RegExp(`(${IDENT})\\s*(?:<<-|<-|=)\\s*$`);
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
    const nameMatch = masked.slice(Math.max(0, m.index - 200), m.index).match(nameRe);
    fns.push({ start: m.index, bodyStart: b, end: bodyEnd, params, name: nameMatch ? nameMatch[1] : null });
  }
  return fns;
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
function collectDefinitions(stripped, masked, fns, calls) {
  const defs = [];
  const assignRe = new RegExp(`(?<![A-Za-z0-9_.$@:])(${IDENT})\\s*(?:\\[\\[[^\\]\\n]*\\]\\]|\\[[^\\]\\n]*\\]|\\$${IDENT})*\\s*(<<-|<-|=)(?!=)`, 'g');
  for (const m of masked.matchAll(assignRe)) {
    const name = m[1];
    if (R_KEYWORDS.has(name)) continue;
    if (m[2] === '=') {
      // `=` assigns only at statement level, not as a named argument
      const opener = enclosingOpener(masked, m.index);
      if (opener === '(' || opener === '[') continue;
    }
    const rhsStart = m.index + m[0].length;
    // a function definition is not a value: its body is analysed in place
    if (/^\s*(?:function\s*\(|\\\()/.test(masked.slice(rhsStart, rhsStart + 40))) continue;
    const rhsEnd = expressionEnd(masked, rhsStart);
    defs.push({ name, text: stripped.slice(rhsStart, rhsEnd), start: rhsStart, scope: m[2] === '<<-' ? null : innermostScope(fns, m.index) });
  }
  for (const m of masked.matchAll(new RegExp(`->>?\\s*(${IDENT})`, 'g'))) {
    const lineStart = masked.lastIndexOf('\n', m.index) + 1;
    defs.push({ name: m[1], text: stripped.slice(lineStart, m.index), start: lineStart, scope: innermostScope(fns, m.index) });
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
    for (const host of hosts) {
      callersSeen = true;
      const vecs = host.args.filter((a) => a.name === null && !isFnText(a.text) && a.text.trim() !== f.name);
      f.params.forEach((p, i) => {
        const named = host.args.find((a) => a.name === p.name);
        const a = named || vecs[i];
        paramDefs.push(a ? { name: p.name, text: a.text, start: a.start, scope: f } : null);
        if (!a && p.defaultText === null) paramDefs.push({ name: p.name, text: OPAQUE, start: f.start, scope: f });
      });
    }
    if (f.name) {
      for (const c of calls) {
        if (c.name !== f.name) continue;
        callersSeen = true;
        for (const p of f.params) {
          const a = matchArg(c.args, names, p.name);
          if (a) paramDefs.push({ name: p.name, text: a.text, start: a.start, scope: f });
        }
      }
    }
    for (const p of f.params) {
      // a default counts only when the callers are visible; otherwise another file may pass anything
      if (p.defaultText !== null && callersSeen) paramDefs.push({ name: p.name, text: p.defaultText, start: p.defaultStart, scope: f });
      if (!callersSeen) paramDefs.push({ name: p.name, text: OPAQUE, start: f.start, scope: f });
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

/**
 * Classifies one comment-stripped R source. Returns
 * `{ namesFolder, published, reasons: string[], writes: [{fn, line, target, verdict}] }`
 * where verdict is 'published', 'clean' or 'unknown'.
 */
export function classifyPublishedWriter(stripped) {
  const namesFolder = PUBLISHED_TARGET_RE.test(stripped);
  const result = { namesFolder, published: false, reasons: [], writes: [] };
  if (!namesFolder) return result;

  const masked = maskStrings(stripped);
  const fns = findFunctions(stripped, masked);
  const calls = findCalls(stripped, masked);
  const localFns = new Set(fns.map((f) => f.name).filter(Boolean));
  const defs = collectDefinitions(stripped, masked, fns, calls);
  const isReader = (n) => READER_FNS.has(n) && !localFns.has(n);
  const transparent = (n) => PATH_BUILDER_FNS.has(n) || HARMLESS_FNS.has(n);

  // definitions visible from a position, in lexical scope
  const defsByName = new Map();
  for (const d of defs) {
    if (!defsByName.has(d.name)) defsByName.set(d.name, []);
    defsByName.get(d.name).push(d);
  }
  const parentScope = (scope) => innermostScope(fns.filter((f) => f !== scope && f.bodyStart <= scope.start && f.end >= scope.end), scope.start);
  // Every definition in the enclosing scopes counts (a local assignment may be
  // conditional), stopping at the first function whose parameter binds the name.
  const lookup = (name, pos) => {
    const all = defsByName.get(name) || [];
    const first = innermostScope(fns, pos);
    const found = [];
    for (let scope = first; ; scope = parentScope(scope)) {
      found.push(...all.filter((d) => d.scope === scope));
      if (scope === null || scope.params.some((p) => p.name === name)) break;
    }
    return { defs: found, scope: first };
  };
  // a. taint, to a fixpoint, per definition in lexical scope
  const taintedDefs = new Set();
  // Only path builders and plain data constructors carry a path through to
  // their result; any other call's result is data (the call itself is judged
  // as a writer or a sink below).
  const carriesPath = (n, full) => !transparent(n) || localFns.has(n) || localFns.has(full);
  const exprTainted = (text, pos) => {
    const t = blankCalls(text, carriesPath);
    if (PUBLISHED_TARGET_RE.test(t)) return true;
    const ids = valueIdentifiers(t);
    for (const g of glueExpressions(t)) ids.push(...valueIdentifiers(g.expr).map((v) => ({ id: v.id, offset: g.offset })));
    return ids.some(({ id, offset }) => lookup(id, pos + offset).defs.some((d) => taintedDefs.has(d)));
  };
  for (let changed = true, rounds = 0; changed && rounds < 10000; rounds += 1) {
    changed = false;
    for (const d of defs) {
      if (!taintedDefs.has(d) && exprTainted(d.text, d.start)) { taintedDefs.add(d); changed = true; }
    }
  }

  // b. root of a target
  const resolve = (text, pos, hops, seen) => {
    const raw = text.trim();
    if (raw.length === 0 || hops > MAX_RESOLVE_HOPS) return 'unknown';
    const m0 = maskStrings(raw);
    if (/^["']/.test(raw) && unquoteLiteral(raw) !== null && m0.slice(1, -1).trim() === '') return 'clean';
    if (/^-?\d/.test(raw) || /^(?:TRUE|FALSE|NULL|NA)$/.test(raw)) return 'clean';
    if ((raw.startsWith('(') || raw.startsWith('{')) && matchBracket(m0, 0) === m0.length - 1) {
      const inner = raw.slice(1, -1);
      return resolve(raw.startsWith('{') ? lastStatement(inner) : inner, pos + 1, hops + 1, seen);
    }
    const ifm = m0.match(/^if\s*\(/);
    if (ifm) {
      const close = matchBracket(m0, ifm[0].length - 1);
      if (close < 0) return 'unknown';
      const elseIdx = topLevelElse(m0.slice(close + 1));
      const a = elseIdx < 0 ? raw.slice(close + 1) : raw.slice(close + 1, close + 1 + elseIdx);
      const b = elseIdx < 0 ? 'NULL' : raw.slice(close + 1 + elseIdx + 4);
      return combineVerdicts([resolve(a, pos, hops + 1, seen), resolve(b, pos, hops + 1, seen)]);
    }
    const callM = m0.match(new RegExp(`^((?:${IDENT}:::?)?${IDENT})\\s*\\(`));
    if (callM) {
      const open = callM[0].length - 1;
      const close = matchBracket(m0, open);
      if (close !== m0.trimEnd().length - 1) return 'unknown';
      const fn = bareName(callM[1]);
      if (localFns.has(fn)) return 'unknown';
      const args = callArgs(raw, m0, open, close);
      const sub = (a) => (a ? resolve(a.text, pos, hops + 1, seen) : 'unknown');
      const all = (list) => combineVerdicts(list.length ? list.map(sub) : ['clean']);
      if (fn === 'tempdir' || fn === 'stdout' || fn === 'stderr' || fn === 'nullfile') return 'clean';
      if (fn === 'tempfile') {
        const a = matchArg(args, ['pattern', 'tmpdir', 'fileext'], 'tmpdir');
        return a ? sub(a) : 'clean';
      }
      // the environment can point anywhere, whatever the default says
      if (fn === 'Sys.getenv') return 'unknown';
      if (fn === 'sprintf') {
        const fmtArg = matchArg(args, ['fmt'], 'fmt');
        const f = fmtArg ? unquoteLiteral(fmtArg.text) : null;
        if (f === null || /%\d+\$|%\*/.test(f)) return 'unknown';
        const values = args.filter((a) => a !== fmtArg && a.name === null);
        const convs = [...f.matchAll(/%[-+ 0#]*\d*(?:\.\d+)?([a-zA-Z%])/g)].map((m) => m[1]).filter((c) => c !== '%');
        // numeric conversions cannot put a folder into the path; %s and anything else must resolve
        return combineVerdicts(convs.map((c, i) => (/[dioxXfeEgGaA]/.test(c) ? 'clean' : sub(values[i]))));
      }
      if (fn === 'sub' || fn === 'gsub') {
        return combineVerdicts([matchArg(args, ['pattern', 'replacement', 'x'], 'x'), matchArg(args, ['pattern', 'replacement', 'x'], 'replacement')].map(sub));
      }
      if (fn === 'glue' || fn === 'str_glue') {
        const bindings = new Map(args.filter((a) => a.name && !a.name.startsWith('.')).map((a) => [a.name, a]));
        const verdicts = [];
        for (const a of args.filter((x) => x.name === null)) {
          if (unquoteLiteral(a.text) === null) { verdicts.push('unknown'); continue; }
          for (const g of glueExpressions(a.text)) {
            const b = bindings.get(g.expr.trim());
            verdicts.push(b ? sub(b) : resolve(g.expr, a.start + g.offset, hops + 1, seen));
          }
        }
        return combineVerdicts(verdicts.length ? verdicts : ['clean']);
      }
      if (['file', 'gzfile', 'bzfile', 'xzfile'].includes(fn)) return sub(matchArg(args, ['description', 'open'], 'description'));
      if (['file.path', 'paste0', 'paste', 'str_c', 'here', 'path'].includes(fn)) {
        return all(args.filter((a) => !['sep', 'collapse', 'fsep', 'recycle0', 'ext'].includes(a.name)));
      }
      if (PATH_BUILDER_FNS.has(fn)) {
        const first = args.find((a) => a.name === null) || args[0];
        return first ? sub(first) : 'clean';
      }
      return 'unknown';
    }
    const idM = m0.match(new RegExp(`^(${IDENT})(?:\\$${IDENT}|\\[\\[[^\\]]*\\]\\])*$`));
    if (idM) {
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

  const catWritesFile = (c) => c.args.some((a) => a.name === 'file');
  for (const c of calls) {
    const spec = WRITER_FORMALS[c.bare];
    if (!spec || localFns.has(c.bare)) continue;
    if (c.bare === 'cat' && !catWritesFile(c)) continue;
    // `x |> writer(p)` and `x %>% writer(p)` put x in the first slot
    const before = masked.slice(Math.max(0, c.start - 20), c.start).replace(/\s+$/, '');
    const piped = /(?:\|>|%[^%\s]*%)$/.test(before);
    const args = piped ? [{ name: null, text: OPAQUE, start: c.start, piped: true }, ...c.args] : c.args;
    const a = matchArg(args, spec.formals, spec.target, spec.aliases || []);
    const positional = args.filter((x) => x.name === null).length;
    let target;
    let verdict;
    if (piped && c.args.some((x) => exprTainted(x.text, x.start))) {
      target = 'piped call with a published argument';
      verdict = 'published';
    } else if ((a && a.piped) || (spec.complete && positional > spec.formals.length)) {
      target = a && a.piped ? '(piped value)' : '(more arguments than the writer takes)';
      verdict = 'unknown';
    } else if (!a) {
      target = spec.default ?? '(missing)';
      verdict = spec.default ? 'clean' : 'unknown';
    } else {
      target = a.text.trim();
      verdict = exprTainted(a.text, a.start) ? 'published' : resolve(a.text, a.start, 0, new Set());
      if (verdict === 'cycle') verdict = 'unknown';
    }
    result.writes.push({ fn: c.bare, line: lineNumberAt(stripped, c.start), target: collapseSnippet(target, 100), verdict });
  }

  // c. sinks
  const sinks = [];
  for (const c of calls) {
    const fn = c.bare;
    if (isReader(fn) || localFns.has(fn) || localFns.has(c.name)) continue;
    if (WRITER_FORMALS[fn] && (fn !== 'cat' || catWritesFile(c))) continue;
    if (fn === 'cat' || transparent(fn)) continue;
    if (APPLY_FNS.has(fn)) {
      const fnArg = c.args.find((a) => ['FUN', '.f', 'f'].includes(a.name)) || c.args.filter((a) => a.name === null)[1];
      const ft = fnArg ? fnArg.text.trim() : '';
      if (/^(?:function\b|\\\()/.test(ft) || isReader(bareName(ft)) || localFns.has(ft) || transparent(bareName(ft))) continue;
    }
    const writerish = WRITERISH_NAME_RE.test(c.name.replace(/^.*\$/, '').replace(/^[A-Za-z.][A-Za-z0-9_.]*:::?/, ''));
    for (const a of c.args) {
      // a code block or function literal argument is analysed statement by statement
      if (/^\s*(?:\{|function\b|\\\(|~)/.test(a.text)) continue;
      // nested calls that are not path builders or harmless helpers are judged on their own
      if (exprTainted(a.text, a.start)) {
        sinks.push({ fn: c.name, line: lineNumberAt(stripped, c.start), why: 'published path passed to' });
        break;
      }
      // a helper that looks like a writer, given a path the guard cannot resolve (fail closed)
      if (writerish && looksLikePath(a.text) && resolve(a.text, a.start, 0, new Set()) !== 'clean') {
        sinks.push({ fn: c.name, line: lineNumberAt(stripped, c.start), why: 'unresolved path passed to' });
        break;
      }
    }
  }

  // d. verdict
  for (const w of result.writes) {
    if (w.verdict === 'published') result.reasons.push(`${w.fn}() at line ${w.line} writes to the published folder`);
    else if (w.verdict !== 'clean') result.reasons.push(`${w.fn}() at line ${w.line} has an unresolved target: ${w.target}`);
  }
  for (const s of sinks) result.reasons.push(`${s.why} ${s.fn}() at line ${s.line}`);
  result.published = result.reasons.length > 0;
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
      if (WRITER_CALL_RE.test(stripped) && classifyPublishedWriter(stripped).published) {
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
