/**
 * Node module hooks so a plain `node` script can import the app's TypeScript
 * modules (lib/live/espnAdapter.ts, lib/flow/*.ts) without a build step:
 *   - `@/x` resolves to `<web>/x.ts` (the tsconfig path alias), or to `<web>/x.js` for the
 *     plain-JS shared modules (components/fo-shared/live/wp/*.js, front-office#352),
 *   - extensionless relative imports from a .ts file resolve to `.ts`,
 *   - .ts files load as ES modules with Node's built-in type stripping
 *     (Node 22.18+ / 23.6+; older 22.x needs --experimental-strip-types).
 * Registered by scripts/archive-flow.mjs.
 */
import { existsSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';
import path from 'node:path';

const WEB_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

// TypeScript first, then plain JavaScript (.js, .mjs, index.js) for the shared modules that
// ship as .js with a .d.ts beside them (front-office#407). Exported for tests/unit/flow/tsHooks.test.ts.
export function tsFile(base) {
  for (const cand of [`${base}.ts`, path.join(base, 'index.ts'), `${base}.js`, `${base}.mjs`, path.join(base, 'index.js')]) {
    if (existsSync(cand)) return cand;
  }
  return null;
}

export async function resolve(specifier, context, next) {
  let target = null;
  if (specifier.startsWith('@/')) target = tsFile(path.join(WEB_ROOT, specifier.slice(2)));
  else if ((specifier.startsWith('./') || specifier.startsWith('../')) && context.parentURL?.endsWith('.ts') && !path.extname(specifier)) {
    target = tsFile(path.resolve(path.dirname(fileURLToPath(context.parentURL)), specifier));
  }
  if (target) return { url: pathToFileURL(target).href, format: /\.m?js$/.test(target) ? 'module' : 'module-typescript', shortCircuit: true };
  const r = await next(specifier, context);
  if (r.url.endsWith('.ts')) return { ...r, format: 'module-typescript' };
  // The shared live models import each other by relative '.js' paths; they are ES modules.
  if (r.url.endsWith('.js') && r.url.includes('/components/fo-shared/')) return { ...r, format: 'module' };
  return r;
}
