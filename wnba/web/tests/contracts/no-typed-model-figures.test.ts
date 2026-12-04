/**
 * Guard: model-performance figures are never typed into the UI. They come from a
 * payload or read `not available`.
 *
 * Scans every .ts/.tsx file under web/app and web/components with comments
 * removed. A legitimate non-model literal that matches goes into ALLOWLIST
 * (file + exact string + reason); never loosen a pattern.
 */
import fs from 'fs';
import path from 'path';
import ts from 'typescript';
import { describe, it, expect } from 'vitest';

const WEB_ROOT = path.resolve(import.meta.dirname, '..', '..');
const SCAN_DIRS = ['app', 'components'];

interface Rule {
  name: string;
  pattern: RegExp;
  /** When set, only lines naming one of these are checked. */
  lineFilter?: RegExp;
}

const RULES: Rule[] = [
  { name: 'typed Brier score', pattern: /\b0\.2[0-4]\d{2}\b/ },
  { name: 'typed metric property', pattern: /\b(brier(Score|_score)?|log(Loss|_loss)|accuracy)\s*:\s*['"]?\d/i },
  {
    name: 'numeric fallback',
    pattern: /(\?\?|\|\|)\s*['"]?\d+\.\d+/,
    lineFilter: /diagnostics\.|Payroll|proj_wins|pct_/,
  },
  { name: 'typed status', pattern: /['"]OPTIMAL['"]/ },
];

const ALLOWLIST: { file: string; text: string; reason: string }[] = [];

function listSources(dir: string): string[] {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) return listSources(full);
    return /\.tsx?$/.test(entry.name) ? [full] : [];
  });
}

/** Blanks comments in place (line numbers are preserved), using the TS parser. */
function stripComments(fileName: string, text: string): string {
  const kind = fileName.endsWith('.tsx') ? ts.ScriptKind.TSX : ts.ScriptKind.TS;
  const source = ts.createSourceFile(fileName, text, ts.ScriptTarget.Latest, true, kind);
  const ranges: ts.CommentRange[] = [];
  // JSX text is page content: a "//" or "/*" there is not a comment.
  const jsxText: ts.Node[] = [];
  const visit = (node: ts.Node) => {
    if (node.kind === ts.SyntaxKind.JsxText) {
      jsxText.push(node);
    } else {
      ranges.push(...(ts.getLeadingCommentRanges(text, node.pos) ?? []));
      ranges.push(...(ts.getTrailingCommentRanges(text, node.end) ?? []));
    }
    node.getChildren(source).forEach(visit);
  };
  visit(source);
  const chars = text.split('');
  // The tokens next to a JSX text node report ranges that start inside it.
  for (const { pos, end } of ranges.filter((r) => !jsxText.some((t) => r.pos >= t.pos && r.pos < t.end))) {
    for (let i = pos; i < end; i++) {
      if (chars[i] !== '\n' && chars[i] !== '\r') chars[i] = ' ';
    }
  }
  return chars.join('');
}

function findViolations(file: string, text: string): string[] {
  const lines = stripComments(file, text).split(/\r?\n/);
  const found: string[] = [];
  lines.forEach((line, index) => {
    let checked = line;
    for (const allowed of ALLOWLIST) {
      if (allowed.file === file) checked = checked.split(allowed.text).join('');
    }
    for (const rule of RULES) {
      if (rule.lineFilter && !rule.lineFilter.test(checked)) continue;
      if (rule.pattern.test(checked)) found.push(`${file}:${index + 1} ${rule.name}: ${line.trim()}`);
    }
  });
  return found;
}

describe('no typed model figures in web/app or web/components', () => {
  it('detects typed figures and ignores comments and the coin-flip benchmark', () => {
    const sample = [
      "const a = { brierScore: 0.1 };",
      "const b = diagnostics.logLoss ?? 0.5;",
      "const c = 'OPTIMAL';",
      "const d = <p>Brier 0.2210</p>;",
      "// brierScore: 0.2210",
      "const e = <p>{/* 0.2210 */}Benchmark 0.2500</p>;",
    ].join('\n');
    const lines = findViolations('sample.tsx', sample).map((v) => v.split(' ')[0]);
    expect([...new Set(lines)]).toEqual(['sample.tsx:1', 'sample.tsx:2', 'sample.tsx:3', 'sample.tsx:4']);
  });

  it('scans JSX text that starts like a comment', () => {
    const sample = [
      'const a = <p>// 0.2111</p>;',
      'const b = <p>',
      '  /* 0.2222 */',
      '</p>;',
      'const c = <p><b>x</b>// 0.2333</p>;',
      'const d = <p>{/* 0.2444 */}y</p>;',
    ].join('\n');
    expect(findViolations('sample.tsx', sample)).toHaveLength(3);
  });

  it('finds no typed model figures', () => {
    const files = SCAN_DIRS.flatMap((dir) => listSources(path.join(WEB_ROOT, dir)));
    expect(files.length).toBeGreaterThan(20);
    const violations = files.flatMap((full) =>
      findViolations(path.relative(WEB_ROOT, full).replace(/\\/g, '/'), fs.readFileSync(full, 'utf-8'))
    );
    expect(violations).toEqual([]);
  });
});
