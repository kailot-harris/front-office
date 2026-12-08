/**
 * #82: the e2e route table must cover every page under app/.
 *
 * Every Playwright spec (smoke, a11y, layout, mobile) iterates ROUTES, so a
 * page missing from it gets no browser coverage at all while the suite stays
 * green. That happened to /passing, /dna and /clutch. These checks read app/
 * from disk and fail when the table and the pages disagree.
 */
import { describe, expect, it } from 'vitest';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { RETIRED_ROUTES, ROUTE_PATHS } from '../e2e/routes';
import { appRoutes, servedRoutes } from '../helpers/app-routes';

const WEB_DIR = path.resolve(import.meta.dirname, '..', '..');

function sourceFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const p = path.join(dir, name);
    if (statSync(p).isDirectory()) return sourceFiles(p);
    return /\.(tsx?|mjs|json)$/.test(name) ? [p] : [];
  });
}

describe('e2e route coverage (#82)', () => {
  it('finds the app routes on disk', () => {
    expect(appRoutes()).toContain('/');
    expect(appRoutes().length).toBeGreaterThan(5);
  });

  it('every page under app/ is in the e2e route table', () => {
    const missing = servedRoutes().filter((r) => !ROUTE_PATHS.includes(r));
    expect(missing, 'add these to ROUTES in tests/e2e/routes.ts').toEqual([]);
  });

  it('every e2e route has a page under app/', () => {
    const onDisk = appRoutes();
    expect(ROUTE_PATHS.filter((r) => !onDisk.includes(r)), 'listed but no app/<route>/page.tsx').toEqual([]);
  });
});

describe('retired stub routes (front-office#267)', () => {
  it('have no page under app/', () => {
    expect(appRoutes().filter((r) => RETIRED_ROUTES.includes(r))).toEqual([]);
  });

  it('are not linked from app/, components/ or lib/', () => {
    const hits: string[] = [];
    for (const dir of ['app', 'components', 'lib']) {
      for (const file of sourceFiles(path.join(WEB_DIR, dir))) {
        const src = readFileSync(file, 'utf8');
        for (const r of RETIRED_ROUTES) {
          if (new RegExp(`['"\`]${r}/?['"\`?#]`).test(src)) hits.push(`${path.relative(WEB_DIR, file)}: ${r}`);
        }
      }
    }
    expect(hits).toEqual([]);
  });
});
