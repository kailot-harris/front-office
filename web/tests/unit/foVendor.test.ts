import { describe, expect, it } from 'vitest';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import manifest from '../../lib/fo-vendor.json';

/**
 * The Front Office theme files (fo-themes.css, fo-ramps.json, fo-site.css, the footer
 * switcher, the icon sets and the self-hosted theme fonts) are byte-for-byte copies of the
 * aggregator's files, made by scripts/sync-fo-theme.mjs, which also writes these hashes.
 * Never edit a copy here: change the aggregator's file, then re-run the sync.
 */
const WEB = path.resolve(__dirname, '../..');

describe('Front Office theme files', () => {
  const entries = Object.entries(manifest as Record<string, { from: string; sha256: string }>);
  it('lists the theme files', () => {
    expect(entries.map(([to]) => to)).toEqual(expect.arrayContaining([
      'app/fo-themes.css', 'app/fo-site.css', 'lib/fo-ramps.json', 'public/fo/fo-settings.js',
      'public/fo/fo-switcher.js',
    ]));
  });
  for (const [to, { from, sha256 }] of entries) {
    it(`${to} is an unedited copy of the aggregator's ${from}`, () => {
      const got = createHash('sha256').update(readFileSync(path.join(WEB, to))).digest('hex');
      expect(got).toBe(sha256);
    });
  }
});
