import { describe, expect, it } from 'vitest';
import fs from 'fs';
import { archiveToGameFlow } from '@/lib/flow/archiveToGameFlow';
import type { FlowArchive } from '@/lib/flow/nbaFlow';

const readJson = (rel: string) => JSON.parse(fs.readFileSync(`public/data/${rel}`, 'utf8'));
const archive = (id: string) => readJson(`flow/${id}.json`) as FlowArchive;

describe('archiveToGameFlow', () => {
  // Games whose detail file carries the pipeline's own game_flow: the archive adapter must agree.
  it.each(['401910035', '401910116'])('matches the pipeline game_flow for %s', (id) => {
    const d = readJson(`games/${id}.json`);
    expect(archiveToGameFlow(archive(id))).toEqual((d.data ?? d).game_flow);
  });

  it('agrees on linescore and leads for 401910115 (the archive keeps extra mid-run score points)', () => {
    const d = readJson('games/401910115.json');
    const { timeline, times_tied, ...rest } = archiveToGameFlow(archive('401910115'));
    const { timeline: t2, times_tied: tied2, ...rest2 } = (d.data ?? d).game_flow;
    expect(rest).toEqual(rest2);
    // Every pipeline point is present in the adapter's timeline.
    const key = (p: { elapsed_sec: number; home_score: number; away_score: number }) => `${p.elapsed_sec}|${p.home_score}|${p.away_score}`;
    const mine = new Set(timeline.map(key));
    expect(t2.every((p: Parameters<typeof key>[0]) => mine.has(key(p)))).toBe(true);
    expect(times_tied).toBeGreaterThanOrEqual(tied2);
  });

  it('puts overtime on the shared tip-off clock and totals the final score', () => {
    const a = archive('401909299'); // OT game
    const f = archiveToGameFlow(a);
    expect(f.linescore.periods).toEqual(['1', '2', '3', '4', 'OT1']);
    expect(f.timeline[0]).toMatchObject({ elapsed_sec: 0, margin: 0 });
    expect(f.timeline.at(-1)!.elapsed_sec).toBeLessThanOrEqual(2880 + 300);
    expect(f.timeline.at(-1)!.elapsed_sec).toBeGreaterThan(2880);
    const sum = (x: number[]) => x.reduce((s, v) => s + v, 0);
    expect(sum(f.linescore.home_period_pts)).toBe(a.home.score);
    expect(sum(f.linescore.away_period_pts)).toBe(a.away.score);
  });
});
