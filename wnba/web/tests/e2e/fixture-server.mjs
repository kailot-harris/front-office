#!/usr/bin/env node
/**
 * Builds and serves the e2e FIXTURE export: the normal app plus its test-only pages
 * (app/**\/page.e2e.tsx), for tests/e2e/standard-scores.spec.ts. Started by
 * playwright.config.ts as a second webServer.
 *
 * - Builds with WNBA_E2E_FIXTURES=1, which makes next.config.mjs treat `.e2e.tsx` files as
 *   pages and export to test-results/e2e-fixture-export/ (gitignored), never to out/.
 *   A normal `next build` has no fixture pages, which the spec checks against the main server.
 * - Then serves that folder under /wnba (or $PAGES_BASE_PATH/wnba), as serve-export.mjs
 *   serves out/.
 *
 * Usage: node tests/e2e/fixture-server.mjs [port]   (default 3101)
 */
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';

const WEB = path.resolve(import.meta.dirname, '..', '..');
const ROOT = path.join(WEB, 'test-results', 'e2e-fixture-export');
const PORT = Number(process.argv[2] ?? process.env.E2E_FIXTURE_PORT ?? 3101);
const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;
const TYPES = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css',
  '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg', '.svg': 'image/svg+xml',
  '.woff2': 'font/woff2', '.ico': 'image/x-icon', '.txt': 'text/plain', '.webp': 'image/webp',
};

const build = spawnSync(
  process.execPath,
  [path.join(WEB, 'node_modules', 'next', 'dist', 'bin', 'next'), 'build', '--no-lint'],
  { cwd: WEB, stdio: ['ignore', 'ignore', 'inherit'], env: { ...process.env, WNBA_E2E_FIXTURES: '1' } },
);
if (build.status !== 0) {
  console.error(`fixture build failed (exit ${build.status})`);
  process.exit(1);
}
if (!fs.existsSync(path.join(ROOT, 'e2e-fixtures', 'standard-scores', 'index.html'))) {
  console.error(`fixture build has no e2e-fixtures/standard-scores page in ${ROOT}`);
  process.exit(1);
}

http
  .createServer((req, res) => {
    const url = decodeURIComponent((req.url ?? '/').split('?')[0]);
    if (!url.startsWith(BASE)) {
      res.writeHead(404).end('not found');
      return;
    }
    let file = path.join(ROOT, url.slice(BASE.length));
    if (!file.startsWith(ROOT)) {
      res.writeHead(403).end();
      return;
    }
    if (fs.existsSync(file) && fs.statSync(file).isDirectory()) file = path.join(file, 'index.html');
    if (!fs.existsSync(file)) {
      res.writeHead(404, { 'Content-Type': TYPES['.html'] });
      fs.createReadStream(path.join(ROOT, '404.html')).pipe(res);
      return;
    }
    res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] ?? 'application/octet-stream' });
    fs.createReadStream(file).pipe(res);
  })
  .listen(PORT, '127.0.0.1', () => console.log(`serving fixture export ${ROOT} at http://127.0.0.1:${PORT}${BASE}/`));
