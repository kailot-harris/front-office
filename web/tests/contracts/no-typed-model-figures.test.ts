/**
 * Static guard: model-performance figures on a page come from a published
 * payload or read "not available". Typed scores, typed metric properties,
 * numeric fallbacks and a typed status must not appear in web/app or
 * web/components.
 */
import fs from 'fs';
import path from 'path';
import ts from 'typescript';
import { describe, it, expect } from 'vitest';
import { WEB_ROOT } from '../helpers/datasets';

interface Rule {
  label: string;
  pattern: RegExp;
  /** When set, the pattern only applies to lines that also match this. */
  onLines?: RegExp;
}

const RULES: Rule[] = [
  { label: 'typed Brier score', pattern: /\b0\.2[0-4]\d{2}\b/ },
  { label: 'typed metric property', pattern: /\b(brier(Score|_score)?|log(Loss|_loss)|accuracy)\s*:\s*['"]?\d/i },
  { label: 'numeric fallback', pattern: /(\?\?|\|\|)\s*['"]?\d+\.\d+/, onLines: /diagnostics\.|Payroll|proj_wins|pct_/ },
  { label: 'typed status', pattern: /['"]OPTIMAL['"]/ },
];

/** A legitimate non-model literal that matches a rule. Never loosen a rule instead. */
const ALLOWLIST: { file: string; text: string; reason: string }[] = [];

/** Blank out comments, keeping line numbers. */
function stripComments(file: string, src: string): string {
  const kind = file.endsWith('.tsx') ? ts.ScriptKind.TSX : ts.ScriptKind.TS;
  const sf = ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true, kind);
  const chars = src.split('');
  const blank = (ranges: readonly ts.CommentRange[] | undefined) => {
    for (const r of ranges ?? []) {
      for (let i = r.pos; i < r.end; i++) if (chars[i] !== '\n') chars[i] = ' ';
    }
  };
  const visit = (node: ts.Node) => {
    // JSX text is page content: a leading "//" there is not a comment.
    if (node.kind !== ts.SyntaxKind.JsxText) {
      blank(ts.getLeadingCommentRanges(src, node.pos));
      blank(ts.getTrailingCommentRanges(src, node.end));
    }
    node.getChildren(sf).forEach(visit);
  };
  visit(sf);
  return chars.join('');
}

function violations(file: string, src: string): string[] {
  const found: string[] = [];
  stripComments(file, src)
    .split('\n')
    .forEach((line, i) => {
      const scanned = ALLOWLIST.filter((a) => a.file === file).reduce((l, a) => l.split(a.text).join(''), line);
      for (const rule of RULES) {
        if (rule.onLines && !rule.onLines.test(scanned)) continue;
        if (rule.pattern.test(scanned)) found.push(`${file}:${i + 1} ${rule.label}: ${line.trim().slice(0, 140)}`);
      }
    });
  return found;
}

function sourceFiles(dir: string): string[] {
  return fs.readdirSync(path.join(WEB_ROOT, dir), { withFileTypes: true }).flatMap((e) => {
    const rel = `${dir}/${e.name}`;
    if (e.isDirectory()) return sourceFiles(rel);
    return /\.tsx?$/.test(e.name) ? [rel] : [];
  });
}

describe('no typed model figures in web/app and web/components', () => {
  it('flags each kind of typed figure and ignores comments', () => {
    const bad = [
      'const a = 0.2284;',
      'const b = { logLoss: 0.5842 };',
      'const c = diagnostics.homeWinRate ?? 0.55;',
      "const d = 'OPTIMAL';",
    ];
    for (const line of bad) expect(violations('x.ts', line), line).not.toEqual([]);
    expect(violations('x.tsx', "// 0.2284\nconst a = <p>{/* 'OPTIMAL' */}0.2500</p>;")).toEqual([]);
  });

  // Under 1.1 s alone; passed 15 s on a loaded machine and blocked the publish gate on 2026-12-13.
  it('finds none in the source', () => {
    const files = [...sourceFiles('app'), ...sourceFiles('components')];
    expect(files.length).toBeGreaterThan(20);
    const found = files.flatMap((f) => violations(f, fs.readFileSync(path.join(WEB_ROOT, f), 'utf-8')));
    expect(found).toEqual([]);
  }, 90_000);
});
