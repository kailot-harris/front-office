// Every flow archive must carry textVersion, an integer from 1 up to the shared library's
// PLAY_TEXT_VERSION (WNBA_analytics#431, after #417). An archive without it still holds the
// provider's play text, which the site no longer publishes. Reads only the folder it is given.
// Usage: node scripts/check-flow-text.mjs [public/data/flow]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { PLAY_TEXT_VERSION } from '../components/fo-shared/live/flow/playText.js';

const HERE = path.dirname(fileURLToPath(import.meta.url));

export function checkFlowText(dir, current = PLAY_TEXT_VERSION) {
  const files = fs.readdirSync(dir).filter((f) => /^\d+\.json$/.test(f)).sort();
  const missing = [], invalid = [], notCurrent = [];
  for (const f of files) {
    let v;
    try { v = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8')).textVersion; } catch { invalid.push(f); continue; }
    if (v === undefined) missing.push(f);
    else if (!Number.isInteger(v) || v < 1 || v > current) invalid.push(f);
    else if (v !== current) notCurrent.push(f);
  }
  return { files: files.length, missing, invalid, notCurrent, ok: files.length > 0 && !missing.length && !invalid.length };
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const dir = path.resolve(process.argv[2] ?? path.join(HERE, '..', 'public', 'data', 'flow'));
  const r = checkFlowText(dir);
  console.log(JSON.stringify({ files: r.files, missing: r.missing.length, invalid: r.invalid.length, notCurrent: r.notCurrent.length, ok: r.ok }));
  if (r.missing.length) console.log('without textVersion:', r.missing.join(' '));
  if (r.invalid.length) console.log('unreadable or out of range:', r.invalid.join(' '));
  process.exitCode = r.ok ? 0 : 1;
}
