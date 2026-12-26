/**
 * Guard: no page or component carries a typed model-performance figure. Every
 * published figure is read from a payload, or the page says `not available`.
 */
import { readFileSync, readdirSync } from 'node:fs';
import { join, relative, resolve, sep } from 'node:path';
import ts from 'typescript';
import { describe, expect, it } from 'vitest';

const WEB_ROOT = resolve(__dirname, '..', '..');

const RULES: { name: string; pattern: RegExp; lineScope?: RegExp }[] = [
  { name: 'typed Brier score', pattern: /\b0\.2[0-4]\d{2}\b/ },
  { name: 'typed metric property', pattern: /\b(brier(Score|_score)?|log(Loss|_loss)|accuracy)\s*:\s*['"]?\d/i },
  { name: 'numeric fallback', pattern: /(\?\?|\|\|)\s*['"]?\d+\.\d+/, lineScope: /diagnostics\.|Payroll|proj_wins|pct_/ },
  { name: 'typed status', pattern: /['"]OPTIMAL['"]/ },
];

/** Non-model literals that match a rule: exact string, per file, with the reason. */
const ALLOWLIST: { file: string; text: string; reason: string }[] = [];

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return sourceFiles(path);
    return /\.tsx?$/.test(entry.name) ? [path] : [];
  });
}

/** Source text with comments blanked out and line numbers unchanged. */
function stripComments(path: string, text: string): string {
  const source = ts.createSourceFile(path, text, ts.ScriptTarget.Latest, true);
  const ranges: ts.CommentRange[] = [];
  // JSX text is page content: a "//" or "/*" there is not a comment.
  const jsxText: ts.Node[] = [];
  const visit = (node: ts.Node) => {
    if (node.kind === ts.SyntaxKind.JsxText) {
      jsxText.push(node);
    } else {
      ranges.push(
        ...(ts.getLeadingCommentRanges(text, node.pos) ?? []),
        ...(ts.getTrailingCommentRanges(text, node.end) ?? []),
      );
    }
    node.getChildren(source).forEach(visit);
  };
  visit(source);
  const chars = text.split('');
  // The tokens next to a JSX text node report ranges that start inside it.
  for (const { pos, end } of ranges.filter((r) => !jsxText.some((t) => r.pos >= t.pos && r.pos < t.end))) {
    for (let i = pos; i < end; i++) if (chars[i] !== '\n') chars[i] = ' ';
  }
  return chars.join('');
}

describe('no typed model figures', () => {
  const files = ['app', 'components'].flatMap((d) => sourceFiles(join(WEB_ROOT, d)));

  // Read and strip each file once, for every rule to share. It runs while the file
  // is collected, where the per-test time limit does not apply: on the CI machine one
  // pass can take most of that limit on its own (NFL_analytics#482).
  const sources = files.map((path) => ({
    file: relative(WEB_ROOT, path).split(sep).join('/'),
    code: stripComments(path, readFileSync(path, 'utf8')),
  }));

  it('scans the app and component sources', () => {
    expect(files.length).toBeGreaterThan(10);
  });

  it('blanks comments but keeps code', () => {
    const out = stripComments('x.tsx', "// 0.2111\nconst a = 'u://x'; /* 0.2222 */\nconst b = <p>{/* 0.2333 */}t</p>;\n");
    expect(out).not.toMatch(/0\.2/);
    expect(out).toContain("'u://x'");
  });

  it('keeps JSX text that starts like a comment', () => {
    const out = stripComments(
      'x.tsx',
      'const a = <p>// 0.2111</p>;\nconst b = <p>\n  /* 0.2222 */\n</p>;\nconst c = <p><b>x</b>// 0.2333</p>;\n',
    );
    for (const figure of ['0.2111', '0.2222', '0.2333']) expect(out).toContain(figure);
  });

  it.each(RULES)('has no $name', ({ pattern, lineScope }) => {
    const hits: string[] = [];
    for (const source of sources) {
      const { file } = source;
      let { code } = source;
      for (const allowed of ALLOWLIST.filter((a) => a.file === file)) {
        code = code.split(allowed.text).join('');
      }
      code.split('\n').forEach((line, i) => {
        if (lineScope && !lineScope.test(line)) return;
        if (pattern.test(line)) hits.push(`${file}:${i + 1}: ${line.trim()}`);
      });
    }
    expect(hits).toEqual([]);
  });
});
