/**
 * Module resolve hook for web/scripts/archive-flow.mjs: lets plain Node (22.18+, which
 * strips TypeScript types natively) load the app's TypeScript modules unchanged.
 *   - "@/x/y"  -> <web>/x/y.ts   (the tsconfig "@/*" path alias)
 *   - "./x"    -> ./x.ts          (extensionless relative imports from .ts files)
 */
import { existsSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';
import path from 'node:path';

const WEB_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

function withTsExtension(base) {
  for (const candidate of [base, `${base}.ts`, `${base}.tsx`, path.join(base, 'index.ts')]) {
    if (path.extname(candidate) && existsSync(candidate)) return candidate;
  }
  return null;
}

export async function resolve(specifier, context, nextResolve) {
  if (specifier.startsWith('@/')) {
    const file = withTsExtension(path.join(WEB_DIR, specifier.slice(2)));
    if (file) return nextResolve(pathToFileURL(file).href, context);
  }
  if ((specifier.startsWith('./') || specifier.startsWith('../')) && context.parentURL?.endsWith('.ts') && !path.extname(specifier)) {
    const file = withTsExtension(path.resolve(path.dirname(fileURLToPath(context.parentURL)), specifier));
    if (file) return nextResolve(pathToFileURL(file).href, context);
  }
  return nextResolve(specifier, context);
}
