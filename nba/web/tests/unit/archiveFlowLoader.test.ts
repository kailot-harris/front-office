import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { resolve, withTsExtension } from '../../scripts/archive-flow-loader.mjs';

/**
 * The archive producer's resolve hook (scripts/archive-flow-loader.mjs, front-office#407).
 * lib/flow imports the shared live win probability models, which ship as plain .js with a
 * .d.ts beside them (components/fo-shared/live/wp/). The hook must resolve an `@/` import
 * of such a module to the .js file; before #407 it tried only .ts/.tsx/index.ts and Node
 * then read `@/components` as a package name.
 */
const WEB_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const SHARED_WP = path.join(WEB_DIR, 'components', 'fo-shared', 'live', 'wp');

describe('withTsExtension', () => {
  let dir: string;
  beforeAll(() => {
    dir = mkdtempSync(path.join(tmpdir(), 'archive-flow-loader-'));
    writeFileSync(path.join(dir, 'jsOnly.js'), 'export const x = 1;\n');
    writeFileSync(path.join(dir, 'jsOnly.d.ts'), 'export declare const x: number;\n');
    writeFileSync(path.join(dir, 'both.ts'), 'export const x = 1;\n');
    writeFileSync(path.join(dir, 'both.js'), 'export const x = 1;\n');
    writeFileSync(path.join(dir, 'esm.mjs'), 'export const x = 1;\n');
  });
  afterAll(() => rmSync(dir, { recursive: true, force: true }));

  it('picks the .js module, not its .d.ts sibling', () => {
    expect(withTsExtension(path.join(dir, 'jsOnly'))).toBe(path.join(dir, 'jsOnly.js'));
  });
  it('keeps .ts ahead of .js', () => {
    expect(withTsExtension(path.join(dir, 'both'))).toBe(path.join(dir, 'both.ts'));
  });
  it('tries .mjs', () => {
    expect(withTsExtension(path.join(dir, 'esm'))).toBe(path.join(dir, 'esm.mjs'));
  });
  it('returns null when nothing matches', () => {
    expect(withTsExtension(path.join(dir, 'missing'))).toBeNull();
  });
});

describe('archive-flow-loader resolve', () => {
  it('resolves an @/ import of a shared .js module that has a .d.ts sibling', async () => {
    expect(existsSync(path.join(SHARED_WP, 'nbaLiveWp.js'))).toBe(true);
    expect(existsSync(path.join(SHARED_WP, 'nbaLiveWp.d.ts'))).toBe(true);
    let seen: string | null = null;
    const next = async (spec: string) => {
      seen = spec;
      return { url: spec };
    };
    const parentURL = pathToFileURL(path.join(WEB_DIR, 'lib', 'flow', 'wpInputs.ts')).href;
    await resolve('@/components/fo-shared/live/wp/nbaLiveWp', { parentURL }, next);
    expect(seen).toBe(pathToFileURL(path.join(SHARED_WP, 'nbaLiveWp.js')).href);
  });

  it('lets plain node load lib/flow/wpInputs.ts, which imports the shared .js model', () => {
    // The producer's real path: register the hook, then import the TypeScript module.
    const script = [
      "import { register } from 'node:module';",
      "import { pathToFileURL } from 'node:url';",
      "register('./scripts/archive-flow-loader.mjs', pathToFileURL('./'));",
      "const m = await import('@/lib/flow/wpInputs');",
      "console.log(typeof m.loadWpContext);",
    ].join('\n');
    const out = execFileSync(process.execPath, ['--input-type=module', '-e', script], {
      cwd: WEB_DIR,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    expect(out.trim().split('\n').pop()).toBe('function');
  });
});
