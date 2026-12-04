/**
 * Static guard: pages and components carry no typed model-performance figures.
 *
 * Every figure the site publishes about its models has to come from a payload,
 * or read "not available". This test reads every .ts/.tsx file under app/ and
 * components/, strips comments, and fails on typed Brier scores, typed metric
 * properties, numeric fallbacks on payload fields and a typed status.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import ts from 'typescript';

const WEB_ROOT = path.resolve(__dirname, '../..');
const SCAN_DIRS = ['app', 'components'];

/** A legitimate non-model literal: file (relative to web/), exact matched string, one-line reason. */
const ALLOWLIST: { file: string; text: string; reason: string }[] = [];

const RULES: { name: string; pattern: RegExp; onlyLines?: RegExp }[] = [
  { name: 'typed Brier score', pattern: /\b0\.2[0-4]\d{2}\b/ },
  { name: 'typed metric property', pattern: /\b(brier(Score|_score)?|log(Loss|_loss)|accuracy)\s*:\s*['"]?\d/i },
  {
    name: 'numeric fallback',
    pattern: /(\?\?|\|\|)\s*['"]?\d+\.\d+/,
    onlyLines: /diagnostics\.|Payroll|proj_wins|pct_/,
  },
  { name: 'typed status', pattern: /['"]OPTIMAL['"]/ },
];

/** Blank out comments, keeping line numbers and string contents. */
function stripComments(file: string, src: string): string {
  const kind = file.endsWith('.tsx') ? ts.ScriptKind.TSX : ts.ScriptKind.TS;
  const sf = ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true, kind);
  const ranges: ts.CommentRange[] = [];
  // JSX text is page content: a "//" or "/*" there is not a comment.
  const jsxText: ts.Node[] = [];
  const visit = (node: ts.Node) => {
    if (node.kind === ts.SyntaxKind.JsxText) {
      jsxText.push(node);
    } else {
      ranges.push(
        ...(ts.getLeadingCommentRanges(src, node.pos) ?? []),
        ...(ts.getTrailingCommentRanges(src, node.end) ?? []),
      );
    }
    node.getChildren(sf).forEach(visit);
  };
  visit(sf);
  const chars = src.split('');
  // The tokens next to a JSX text node report ranges that start inside it.
  for (const { pos, end } of ranges.filter((r) => !jsxText.some((t) => r.pos >= t.pos && r.pos < t.end))) {
    for (let i = pos; i < end; i++) if (chars[i] !== '\n') chars[i] = ' ';
  }
  return chars.join('');
}

function findOffences(file: string, src: string): string[] {
  const found: string[] = [];
  stripComments(file, src)
    .split('\n')
    .forEach((line, index) => {
      for (const rule of RULES) {
        if (rule.onlyLines && !rule.onlyLines.test(line)) continue;
        for (const m of line.matchAll(new RegExp(rule.pattern.source, `${rule.pattern.flags}g`))) {
          if (ALLOWLIST.some((a) => a.file === file && a.text === m[0])) continue;
          found.push(`${file}:${index + 1} ${rule.name}: ${m[0]}`);
        }
      }
    });
  return found;
}

function sourceFiles(dir: string): string[] {
  return fs.readdirSync(path.join(WEB_ROOT, dir), { withFileTypes: true }).flatMap((entry) => {
    const rel = `${dir}/${entry.name}`;
    if (entry.isDirectory()) return sourceFiles(rel);
    return /\.tsx?$/.test(entry.name) ? [rel] : [];
  });
}

describe('no typed model figures in app/ or components/', () => {
  it('detector flags each guarded pattern and ignores comments and the coin-flip benchmark', () => {
    const bad = [
      "const a = '0.2438';",
      'const b = { accuracy: 56.1 };',
      'const c = diagnostics.logLoss ?? 0.6828;',
      "const d = 'OPTIMAL';",
    ].join('\n');
    expect(findOffences('x.tsx', bad)).toHaveLength(4);
    const fine = [
      '// Brier 0.2438',
      "/* 'OPTIMAL' */",
      'const benchmark = 0.2500;',
      'const width = size || 1.5;',
    ].join('\n');
    expect(findOffences('x.tsx', fine)).toEqual([]);
  });

  it('scans JSX text that starts like a comment', () => {
    const jsx = [
      'const a = <p>// 0.2111</p>;',
      'const b = <p>',
      '  /* 0.2222 */',
      '</p>;',
      'const c = <p><b>x</b>// 0.2333</p>;',
      'const d = <p>{/* 0.2444 */}y</p>;',
    ].join('\n');
    expect(findOffences('x.tsx', jsx)).toHaveLength(3);
  });

  it('finds source files to scan', () => {
    expect(SCAN_DIRS.flatMap(sourceFiles).length).toBeGreaterThan(10);
  });

  it('has zero typed model figures', () => {
    const offences = SCAN_DIRS.flatMap(sourceFiles).flatMap((file) =>
      findOffences(file, fs.readFileSync(path.join(WEB_ROOT, file), 'utf-8')),
    );
    expect(offences, offences.join('\n')).toEqual([]);
  });
});
