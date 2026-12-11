import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { resolve, tsFile } from '../../../scripts/ts-hooks.mjs';

/**
 * The archive producer's resolve hook (scripts/ts-hooks.mjs, front-office#407).
 * lib/flow/nflArchive.ts imports the shared live win probability models, which ship as
 * plain .js with a .d.ts beside them (components/fo-shared/live/wp/). The hook must
 * resolve an `@/` import of such a module to the .js file, or Node reads `@/components`
 * as a package name and the archive pass fails.
 */
const WEB_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const SHARED_WP = path.join(WEB_DIR, 'components', 'fo-shared', 'live', 'wp');

describe('tsFile', () => {
  let dir: string;
  beforeAll(() => {
    dir = mkdtempSync(path.join(tmpdir(), 'nfl-ts-hooks-'));
    writeFileSync(path.join(dir, 'jsOnly.js'), 'export const x = 1;\n');
    writeFileSync(path.join(dir, 'jsOnly.d.ts'), 'export declare const x: number;\n');
    writeFileSync(path.join(dir, 'both.ts'), 'export const x = 1;\n');
    writeFileSync(path.join(dir, 'both.js'), 'export const x = 1;\n');
    writeFileSync(path.join(dir, 'esm.mjs'), 'export const x = 1;\n');
    mkdirSync(path.join(dir, 'pkg'));
    writeFileSync(path.join(dir, 'pkg', 'index.js'), 'export const x = 1;\n');
  });
  afterAll(() => rmSync(dir, { recursive: true, force: true }));

  it('picks the .js module, not its .d.ts sibling', () => {
    expect(tsFile(path.join(dir, 'jsOnly'))).toBe(path.join(dir, 'jsOnly.js'));
  });
  it('keeps .ts ahead of .js', () => {
    expect(tsFile(path.join(dir, 'both'))).toBe(path.join(dir, 'both.ts'));
  });
  it('tries .mjs and index.js', () => {
    expect(tsFile(path.join(dir, 'esm'))).toBe(path.join(dir, 'esm.mjs'));
    expect(tsFile(path.join(dir, 'pkg'))).toBe(path.join(dir, 'pkg', 'index.js'));
  });
  it('returns null when nothing matches', () => {
    expect(tsFile(path.join(dir, 'missing'))).toBeNull();
  });
});

describe('ts-hooks resolve', () => {
  it('resolves an @/ import of a shared .js module that has a .d.ts sibling', async () => {
    expect(existsSync(path.join(SHARED_WP, 'nflLiveWp.js'))).toBe(true);
    expect(existsSync(path.join(SHARED_WP, 'nflLiveWp.d.ts'))).toBe(true);
    const next = async () => {
      throw new Error('should not fall through to the default resolver');
    };
    const parentURL = pathToFileURL(path.join(WEB_DIR, 'lib', 'flow', 'nflArchive.ts')).href;
    const r = await resolve('@/components/fo-shared/live/wp/nflLiveWp', { parentURL }, next);
    expect(r).toEqual({ url: pathToFileURL(path.join(SHARED_WP, 'nflLiveWp.js')).href, format: 'module', shortCircuit: true });
  });

  it('lets plain node load lib/flow/nflArchive.ts, which imports the shared .js models', () => {
    // The producer's real path: register the hook, then import the TypeScript module.
    const script = [
      "import { register } from 'node:module';",
      "import { pathToFileURL } from 'node:url';",
      "register('./scripts/ts-hooks.mjs', pathToFileURL('./'));",
      "const m = await import('@/lib/flow/nflArchive');",
      'console.log(typeof m.summaryToArchive);',
    ].join('\n');
    const out = execFileSync(process.execPath, ['--input-type=module', '-e', script], {
      cwd: WEB_DIR,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    expect(out.trim().split('\n').pop()).toBe('function');
  });
});
