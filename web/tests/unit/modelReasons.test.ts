import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { NFL_REASON_TEXT, nflModelReasons } from '@/lib/modelReasons';
import type { WeeklyAttributionDataset } from '@/lib/gameDetailTypes';

/** NFL adapter for the shared "Why the model said this" block (front-office#320). */
const DIR = join(__dirname, '../../public/data/week_attribution');
const files = readdirSync(DIR).filter((f) => f.endsWith('.json')).sort();
const read = (f: string) => JSON.parse(readFileSync(join(DIR, f), 'utf8')) as WeeklyAttributionDataset;

describe('nflModelReasons', () => {
  it('turns every published waterfall step into a factor, without rounding or zero steps', () => {
    expect(files.length).toBeGreaterThan(0);
    for (const f of files) {
      const ds = read(f);
      for (const g of ds.games) {
        const [away, home] = g.game_id.split('_').slice(2);
        const r = nflModelReasons({ gameId: g.game_id, generatedAt: ds.generated_at, homeTeam: home, awayTeam: away, explainability: g });
        expect(r).not.toBeNull();
        expect(r!.unit).toBe('points');
        expect(r!.generated_at).toBe(ds.generated_at);
        expect(r!.home_win_probability).toBe(g.waterfall.home_win_prob);
        const kept = g.waterfall.steps.filter((s) => s.key !== 'step_rounding' && s.points !== 0);
        expect(r!.factors.map((x) => x.key).sort()).toEqual(kept.map((s) => s.key).sort());
        for (const s of kept) {
          const got = r!.factors.find((x) => x.key === s.key)!;
          expect(got.favors).toBe(s.points > 0 ? 'home' : 'away');
          expect(got.size).toBeCloseTo(Math.abs(s.points), 10);
          expect(got.description.length).toBeGreaterThan(0);
        }
        const sizes = r!.factors.map((x) => x.size);
        expect([...sizes].sort((a, b) => b - a)).toEqual(sizes);
      }
    }
  });

  it('has a plain label for every published step key except rounding', () => {
    const keys = new Set(files.flatMap((f) => read(f).games.flatMap((g) => g.waterfall.steps.map((s) => s.key))));
    for (const k of keys) if (k !== 'step_rounding') expect(NFL_REASON_TEXT[k], k).toBeTruthy();
  });

  it('keeps the file label for an unknown step, and returns null without a waterfall', () => {
    const r = nflModelReasons({
      gameId: 'x', generatedAt: null, homeTeam: 'KC', awayTeam: 'BUF',
      explainability: { waterfall: { projected_margin: -1, home_win_prob: 0.45, steps: [{ key: 'step_new', label: 'New thing', points: -1, description: 'Said so.' }] } as never },
    });
    expect(r!.factors).toEqual([{ key: 'step_new', label: 'New thing', favors: 'away', size: 1, description: 'Said so.' }]);
    expect(nflModelReasons({ gameId: 'x', generatedAt: null, homeTeam: 'KC', awayTeam: 'BUF', explainability: null })).toBeNull();
  });
});
