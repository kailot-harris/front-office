/**
 * Node module hooks so a plain `node` script can import the app's TypeScript
 * modules (lib/live/espnAdapter.ts, lib/flow/*.ts) without a build step:
 *   - `@/x` resolves to `<web>/x.ts` (the tsconfig path alias),
 *   - extensionless relative imports from a .ts file resolve to `.ts`,
 *   - .ts files load as ES modules with Node's built-in type stripping
 *     (Node 22.18+ / 23.6+; older 22.x needs --experimental-strip-types).
 * Registered by scripts/archive-flow.mjs.
 */
import { existsSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';
import path from 'node:path';

const WEB_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

function tsFile(base) {
  for (const cand of [`${base}.ts`, path.join(base, 'index.ts')]) if (existsSync(cand)) return cand;
  return null;
}

export async function resolve(specifier, context, next) {
  let target = null;
  if (specifier.startsWith('@/')) target = tsFile(path.join(WEB_ROOT, specifier.slice(2)));
  else if ((specifier.startsWith('./') || specifier.startsWith('../')) && context.parentURL?.endsWith('.ts') && !path.extname(specifier)) {
    target = tsFile(path.resolve(path.dirname(fileURLToPath(context.parentURL)), specifier));
  }
  if (target) return { url: pathToFileURL(target).href, format: 'module-typescript', shortCircuit: true };
  const r = await next(specifier, context);
  if (r.url.endsWith('.ts')) return { ...r, format: 'module-typescript' };
  return r;
}
