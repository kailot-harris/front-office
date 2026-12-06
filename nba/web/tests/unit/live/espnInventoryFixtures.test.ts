import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { adaptScoreboard, adaptSummary } from '@/lib/live/espnAdapter';

// Real ESPN payloads captured for front-office#249 (see docs/espn_live_feed_inventory.md).
// Provider pricing fields were stripped before the files were committed; this suite keeps it that way.
const DIR = path.resolve(import.meta.dirname, '../../fixtures/live/espn_inventory');
const files = readdirSync(DIR).filter((f) => f.endsWith('.json')).sort();
const load = (f: string): unknown => JSON.parse(readFileSync(path.join(DIR, f), 'utf8'));

// Key fragments of the provider pricing blocks ESPN ships (top level, header and scoreboard competitions,
// plus the pre-game projection block). Fragments, so this file itself never spells the block names out.
const PRICING_KEY = /odds|pick|against|dictor|provider/i;

function pricingKeys(x: unknown, at = ''): string[] {
  if (Array.isArray(x)) return x.flatMap((v, i) => pricingKeys(v, `${at}[${i}]`));
  if (x && typeof x === 'object') {
    return Object.entries(x).flatMap(([k, v]) => [...(PRICING_KEY.test(k) ? [`${at}.${k}`] : []), ...pricingKeys(v, `${at}.${k}`)]);
  }
  return [];
}

const scoreboards = files.filter((f) => f.endsWith('_scoreboard.json'));
const summaries = files.filter((f) => f.endsWith('_summary.json'));
const isPre = (f: string) => f.includes('_pre_');

describe('ESPN inventory fixtures (front-office#249)', () => {
  it('has pre-game and live scoreboard and summary fixtures for both captured events', () => {
    expect(scoreboards.some(isPre)).toBe(true);
    expect(scoreboards.some((f) => !isPre(f))).toBe(true);
    expect(summaries.some(isPre)).toBe(true);
    expect(summaries.some((f) => !isPre(f))).toBe(true);
    expect(files.some((f) => f.startsWith('nba_401909452_'))).toBe(true);
    expect(files.some((f) => f.startsWith('nba_401909453_'))).toBe(true);
  });

  it.each(files)('%s carries no provider pricing keys', (f) => {
    expect(pricingKeys(load(f))).toEqual([]);
  });

  it.each(scoreboards)('%s parses with adaptScoreboard', (f) => {
    const r = adaptScoreboard(load(f));
    expect(r.ok).toBe(true);
    if (r.ok) {
      expect(r.events.length).toBeGreaterThan(0);
      for (const e of r.events) expect(e.ok).toBe(true);
    }
  });

  // A pre-game summary has no `plays` key at all, so the adapter reports "no plays list" (the app then
  // shows no play-by-play); from tip-off on, every summary must parse with no skipped plays.
  it.each(summaries)('%s is handled by adaptSummary', (f) => {
    const raw = load(f);
    const r = adaptSummary(raw);
    if (isPre(f)) {
      expect((raw as Record<string, unknown>).plays).toBeUndefined();
      expect(r).toEqual({ ok: false, error: 'summary has no plays list' });
    } else {
      expect(r.ok).toBe(true);
      if (r.ok) {
        expect(r.skipped).toBe(0);
        expect(r.plays.length).toBeGreaterThan(0);
        expect(r.box).not.toBeNull();
      }
    }
  });
});
