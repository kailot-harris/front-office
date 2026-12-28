#!/usr/bin/env node
// Finds every browser-storage key used under assets/ and shared-ui/ (and in the three landing
// pages) and reports the ones missing from shared-ui/settingsKeys.js (NBA_analytics#643).
//
// It looks at getItem / setItem / removeItem on any object, direct use of localStorage and
// sessionStorage, foSettings.get / set, and useFoSetting. A key may be a literal, a constant in
// the same file, or a template or helper function that starts with one of those. Anything it
// cannot read is reported too, so a new key cannot slip past by being built in a new way.
//
// Run: node tools/check_settings_keys.mjs
import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { SETTINGS_KEYS } from '../shared-ui/settingsKeys.js';

const PAGES = ['index.html', 'guide/index.html', 'how-it-works/index.html'];
// The store and the hook take the key as an argument; the store refuses an unlisted one itself.
const GENERIC = new Set(['assets/fo-settings.js', 'shared-ui/useFoSetting.ts']);
// Third-party code, and tests (which use fake storage).
const SKIP_DIRS = new Set(['katex', '_test']);

const stripComments = (code) => code
  .replace(/(^|[\s{(;,])\/\*[\s\S]*?\*\//g, (m, lead) => lead + m.slice(lead.length).replace(/[^\n]/g, ''))
  .replace(/(^|\s)\/\/.*$/gm, '$1');

/** The first argument of a call whose text starts right after its "(". */
function firstArg(text) {
  let depth = 0;
  let quote = '';
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quote) { if (c === '\\') i++; else if (c === quote) quote = ''; continue; }
    if (c === "'" || c === '"' || c === '`') quote = c;
    else if ('([{'.includes(c)) depth++;
    else if (depth === 0 && (c === ',' || c === ')')) return text.slice(0, i).trim();
    else if (')]}'.includes(c)) depth--;
  }
  return text.trim();
}

/** The key an expression stands for, or null when the scan cannot tell. */
function resolveKey(expr, code, depth = 0) {
  if (depth > 5) return null;
  const literal = /^(['"])([^'"\\]*)\1$/.exec(expr) || /^(`)([^`$\\]*)`$/.exec(expr);
  if (literal) return literal[2];
  const template = /^`(?:([^`$\\:]+)|\$\{([\w$]+)\}):/.exec(expr); // `prefix:...` or `${PREFIX}:...`
  if (template) return template[1] ?? resolveKey(template[2], code, depth + 1);
  const name = /^([\w$]+)(\(.*\))?$/s.exec(expr);
  if (!name) return null;
  const id = name[1].replace(/\$/g, '\\$');
  const body = name[2]
    ? new RegExp(`\\b(?:const|let|var)\\s+${id}\\s*=\\s*\\([^)]*\\)[^=\\n]*=>\\s*([^\\n;]+)`).exec(code)
    : new RegExp(`\\b(?:const|let|var)\\s+${id}\\s*(?::[^=\\n]+)?=\\s*([^\\n;]+)`).exec(code);
  return body ? resolveKey(firstArg(body[1]), code, depth + 1) : null;
}

/** { problems, keys } for one file's source. */
export function findKeyProblems(source, file) {
  const code = stripComments(source);
  const problems = [];
  const keys = new Set();
  const at = (i) => `${file}:${code.slice(0, i).split('\n').length}`;
  for (const m of code.matchAll(/(?:\.\s*(?:getItem|setItem|removeItem)|\bfoSettings\s*\??\.\s*(?:get|set)|\buseFoSetting)\s*\(/g)) {
    const arg = firstArg(code.slice(m.index + m[0].length));
    const key = resolveKey(arg, code);
    if (key === null) problems.push(`${at(m.index)}: cannot tell which key "${arg}" is`);
    else if (!Object.hasOwn(SETTINGS_KEYS, key)) problems.push(`${at(m.index)}: "${key}" is not in shared-ui/settingsKeys.js`);
    else keys.add(key);
  }
  for (const m of code.matchAll(/\b(?:local|session)Storage\s*(?:\??\.\s*(?!(?:getItem|setItem|removeItem)\b)([\w$]+)|\[)/g)) {
    problems.push(m[1] === 'clear'
      ? `${at(m.index)}: clears all storage, which other sites on the same origin share`
      : `${at(m.index)}: use getItem, setItem or removeItem, so the key can be checked`);
  }
  return { problems, keys };
}

function listFiles(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    if (e.isDirectory()) return SKIP_DIRS.has(e.name) ? [] : listFiles(join(dir, e.name));
    return /\.(?:js|mjs|cjs|ts|tsx|jsx)$/.test(e.name) && !e.name.endsWith('.d.ts') ? [join(dir, e.name)] : [];
  });
}

export function scanRepo(root) {
  const files = [...listFiles(join(root, 'assets')), ...listFiles(join(root, 'shared-ui')), ...PAGES.map((p) => join(root, p))];
  const problems = [];
  const keys = new Set();
  for (const f of files) {
    const name = relative(root, f).replace(/\\/g, '/');
    if (GENERIC.has(name)) continue;
    const found = findKeyProblems(readFileSync(f, 'utf8'), name);
    problems.push(...found.problems);
    for (const k of found.keys) keys.add(k);
  }
  return { problems, keys, files: files.length };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { problems, files } = scanRepo(join(dirname(fileURLToPath(import.meta.url)), '..'));
  for (const p of problems) console.error(p);
  console.log(`check_settings_keys: ${files} files, ${problems.length} problem(s)`);
  process.exit(problems.length ? 1 : 0);
}
