// The static export must not carry the payroll sheet or chart (MLB-Analytics#351) or the raw clutch
// and spatial files (front-office#334), nor list them in the data manifest llms.txt is built from.
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { stripUnpublished, UNPUBLISHED } from '@/scripts/strip-unpublished.mjs';

let out: string;

const put = (rel: string, body: string) => {
  fs.mkdirSync(path.dirname(path.join(out, rel)), { recursive: true });
  fs.writeFileSync(path.join(out, rel), body);
};

beforeEach(() => {
  out = fs.mkdtempSync(path.join(os.tmpdir(), 'strip-'));
});
afterEach(() => {
  fs.rmSync(out, { recursive: true, force: true });
});

describe('stripUnpublished', () => {
  it('names the payroll, clutch and spatial files', () => {
    expect([...UNPUBLISHED].sort()).toEqual([
      'data/cbt_payroll_sheet.json',
      'data/clutch_leverage_metrics.json',
      'data/spatial',
      'data/spatial_index.json',
      'data/statcast_spatial_analytics.json',
      'media/gif_payroll_efficiency_bubble.gif',
      'media/gif_payroll_efficiency_bubble.png',
    ]);
  });

  it('removes the unpublished files and leaves the rest', () => {
    for (const rel of UNPUBLISHED) put(rel, 'x');
    put('data/offseason_monitor.json', '{}');
    stripUnpublished(out);
    for (const rel of UNPUBLISHED) expect(fs.existsSync(path.join(out, rel))).toBe(false);
    expect(fs.existsSync(path.join(out, 'data/offseason_monitor.json'))).toBe(true);
  });

  it('removes the whole player map folder', () => {
    put('data/spatial/10155.json', '{}');
    put('data/spatial/10950.json', '{}');
    stripUnpublished(out);
    expect(fs.existsSync(path.join(out, 'data/spatial'))).toBe(false);
  });

  it('drops their data manifest entries and keeps the other entries and fields', () => {
    put(
      'data/data_manifest.json',
      JSON.stringify({ sport: 'mlb', datasets: [...UNPUBLISHED.filter((rel) => rel.startsWith('data/')).map((rel) => ({ file: rel.slice(5) })), { file: 'offseason_monitor.json' }] }),
    );
    stripUnpublished(out);
    const manifest = JSON.parse(fs.readFileSync(path.join(out, 'data/data_manifest.json'), 'utf-8'));
    expect(manifest).toEqual({ sport: 'mlb', datasets: [{ file: 'offseason_monitor.json' }] });
  });

  it('does nothing to an export that has neither', () => {
    expect(() => stripUnpublished(out)).not.toThrow();
  });

  it('throws when the export folder is missing, so a build cannot silently skip the step', () => {
    expect(() => stripUnpublished(path.join(out, 'nope'))).toThrow(/export folder/);
  });

  it('runs as part of the build script the deploy calls', () => {
    const pkg = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'package.json'), 'utf-8'));
    expect(pkg.scripts.build).toBe('next build && node scripts/strip-unpublished.mjs');
  });
});
