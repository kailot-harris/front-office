import { describe, expect, it } from 'vitest';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import manifest from '../../lib/fo-shared.json';

/**
 * Drift check for the shared UI folder (front-office#274, spec decision 10).
 * web/components/fo-shared/ and this test are byte-identical copies of
 * front-office/fo-shared-ui/, written by front-office/scripts/sync-fo-shared-ui.mjs,
 * which also writes the hashes in lib/fo-shared.json. Editing a copy here fails this
 * test: change the source, then re-run the sync in all four sport repos.
 */
const WEB = path.resolve(__dirname, '../..');
const entries = Object.entries(manifest.files as Record<string, string>);

describe('Front Office shared UI (fo-shared)', () => {
  it('lists every file in components/fo-shared and nothing else', () => {
    const onDisk = readdirSync(path.join(WEB, 'components/fo-shared'))
      .map((f) => `components/fo-shared/${f}`)
      .sort();
    const listed = entries.map(([to]) => to).filter((to) => to.startsWith('components/fo-shared/')).sort();
    expect(listed).toEqual(onDisk);
    expect(onDisk.length).toBeGreaterThan(0);
  });
  for (const [to, sha256] of entries) {
    it(`${to} is an unedited copy of fo-shared-ui`, () => {
      const got = createHash('sha256').update(readFileSync(path.join(WEB, to))).digest('hex');
      expect(got).toBe(sha256);
    });
  }
});
