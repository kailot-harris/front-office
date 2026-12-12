import { describe, expect, it } from 'vitest';
import { parseNbaArchive } from '@/lib/flow/nbaFlow';
import { buildNbaArchive, etDate, summaryIsFinal } from '@/lib/flow/nbaArchive';
import { loadWpContext, parseWpContext, wpInputsFor, type GameWpInputs } from '@/lib/flow/wpInputs';
import { adaptSummary } from '@/lib/live/espnAdapter';
import { playWps } from '@/lib/live/keyMoments';
import { liveHomeWp, pregameMargin } from '@/components/fo-shared/live/wp/nbaLiveWp';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { GENERATED_AT, archiveOf, loadSummary } from './fixtures';

const DATA_DIR = path.resolve(import.meta.dirname, '../../../public/data');
const liveParams = JSON.parse(readFileSync(path.join(DATA_DIR, 'live_params.json'), 'utf8'));

type RawPlay = { sequenceNumber: string; text: string; homeScore: number; awayScore: number; wallclock?: string };

describe('buildNbaArchive (ESPN summary -> flow archive)', () => {
  it('builds a schema-valid archive with order === index for every play', () => {
    for (const f of ['summary_401909088.json', 'summary_401909299_ot.json'] as const) {
      const raw = loadSummary(f);
      const a = archiveOf(f);
      expect(parseNbaArchive(a).ok).toBe(true);
      expect(a.plays.length).toBe((raw.plays as unknown[]).length);
      a.plays.forEach((p, i) => expect(p.order).toBe(i));
      expect(a.schemaVersion).toBe(2);
      expect((a as { modelVersion?: string }).modelVersion).toBe('nbaLiveWp+live_params@unknown');
      expect(a.sport).toBe('nba');
      expect(a.status).toBe('final');
      expect(a.generatedAt).toBe(GENERATED_AT);
    }
  });

  it('reads the header: teams, final score, ET date, season end year, periods', () => {
    const a = archiveOf('summary_401909088.json');
    expect(a.gameId).toBe('401909088');
    expect(a.date).toBe('2026-10-20');
    expect(a.season).toBe(2027);
    expect(a.periods).toBe(4);
    expect([a.home.abbr, a.home.score, a.away.abbr, a.away.score]).toEqual(['DET', 121, 'BOS', 113]);
    const last = a.plays[a.plays.length - 1];
    expect([last.homeScore, last.awayScore]).toEqual([a.home.score, a.away.score]);
    expect(archiveOf('summary_401909299_ot.json').periods).toBe(5);
  });

  it('keeps feed (game) order for late-logged plays whose sequenceNumber is out of order', () => {
    const raw = loadSummary('summary_401909088.json');
    const rawPlays = raw.plays as RawPlay[];
    // Real case in the fixture: the play at feed index 23 was logged late (sequenceNumber 40 after 81).
    expect(Number(rawPlays[23].sequenceNumber)).toBeLessThan(Number(rawPlays[22].sequenceNumber));
    const a = archiveOf('summary_401909088.json');
    expect(a.plays[23].order).toBe(23);
    expect(a.plays[23].text).toBe(rawPlays[23].text);
    expect(a.plays[22].text).toBe(rawPlays[22].text);

    // Synthetic case: give two plays swapped log numbers; the archive still follows the feed.
    const swapped = structuredClone(raw) as { plays: RawPlay[] };
    const [s10, s11] = [swapped.plays[10].sequenceNumber, swapped.plays[11].sequenceNumber];
    swapped.plays[10].sequenceNumber = s11;
    swapped.plays[11].sequenceNumber = s10;
    const r = buildNbaArchive(swapped, GENERATED_AT);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.archive.plays.map((p) => p.text)).toEqual(swapped.plays.map((p) => p.text));
    r.archive.plays.forEach((p, i) => expect(p.order).toBe(i));
  });

  it('normalizes wallclock to ISO UTC and fills the NBA block', () => {
    const a = archiveOf('summary_401909088.json');
    const timed = a.plays.filter((p) => p.wallclock != null);
    expect(timed.length).toBeGreaterThan(0);
    for (const p of timed) expect(p.wallclock).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/);
    for (const p of a.plays) {
      expect(p.nba).toBeDefined();
      expect(p.nba!.athleteNames.length).toBe(p.athleteIds.length);
      expect(p.nba!.athleteSides.length).toBe(p.athleteIds.length);
    }
    const three = a.plays.find((p) => p.scoring && p.nba!.points === 3);
    expect(three?.nba!.pointsAttempted).toBe(3);
  });

  it('refuses a game that is not final', () => {
    const raw = loadSummary('summary_401909088.json') as { header: { competitions: { status: { type: { state: string; completed: boolean } } }[] } };
    raw.header.competitions[0].status.type.state = 'in';
    raw.header.competitions[0].status.type.completed = false;
    expect(summaryIsFinal(raw)).toBe(false);
    expect(buildNbaArchive(raw, GENERATED_AT)).toEqual({ ok: false, error: 'game is not final' });
  });

  it('dates games by their America/New_York calendar day', () => {
    expect(etDate('2026-10-21T02:30:00Z')).toBe('2026-10-20');
    expect(etDate('2026-10-20T23:00:00Z')).toBe('2026-10-20');
  });

  it('stores homeWp equal to the live companion playWps output, with the inputs used', () => {
    const raw = loadSummary('summary_401909088.json');
    // Pre-game row as matchups_slates.json logs it for this game; sigma and possession terms from live_params.json.
    const ctx = parseWpContext(liveParams, { matchups: [{ game_id: '401909088', has_projection: true, predicted_margin: -2.5, predicted_home_win_prob: 0.416 }] });
    const wp = wpInputsFor(ctx, '401909088') as GameWpInputs;
    expect(wp).not.toBeNull();
    expect(wp.sigma).toBe(liveParams.win_probability.margin_sigma);
    expect(wp.margin).toBe(pregameMargin({ predicted_margin: -2.5, predicted_home_win_prob: 0.416 }, wp.sigma)!.margin);
    const r = buildNbaArchive(raw, GENERATED_AT, wp);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    const a = r.archive;
    expect(a.wpInputs).toEqual({ margin: wp.margin, sigma: wp.sigma });
    const summary = adaptSummary(raw);
    if (!summary.ok) throw new Error(summary.error);
    // Same call the live game detail panel makes (components/live/GameDetail.tsx).
    const live = playWps([...summary.plays].sort((x, y) => x.order - y.order), wp.margin, wp.sigma, { params: wp.possession, homeId: a.home.id, awayId: a.away.id })!.wps;
    expect(a.plays.map((p) => p.homeWp)).toEqual(live);
    for (const p of a.plays) {
      expect(p.homeWp).not.toBeNull();
      expect(p.homeWp!).toBeGreaterThanOrEqual(0);
      expect(p.homeWp!).toBeLessThanOrEqual(1);
    }
    // The final play (0.0 in Q4, home ahead) is settled.
    expect(a.plays[a.plays.length - 1].homeWp).toBe(1);
    expect(a.plays[0].homeWp).toBeCloseTo(liveHomeWp({ state: 'in', lead: 0, period: 1, clockSec: 720, margin: wp.margin, sigma: wp.sigma })!, 1);
    expect(parseNbaArchive(a).ok).toBe(true);
  });

  it('stores null homeWp and null wpInputs when the game has no pre-game inputs (never a substitute)', () => {
    const a = archiveOf('summary_401909088.json');
    expect(a.wpInputs).toEqual({ margin: null, sigma: null });
    expect(a.plays.every((p) => p.homeWp === null)).toBe(true);
    expect(wpInputsFor(parseWpContext(liveParams, { matchups: [] }), '401909088')).toBeNull();
    expect(wpInputsFor(parseWpContext(liveParams, { matchups: [{ game_id: '401909088', has_projection: false, predicted_margin: null, predicted_home_win_prob: null }] }), '401909088')).toBeNull();
    expect(wpInputsFor(null, '401909088')).toBeNull();
    // Mixing stored values with missing inputs fails the contract.
    const bad = structuredClone(a);
    bad.plays[0].homeWp = 0.5;
    expect(parseNbaArchive(bad).ok).toBe(false);
  });

  it('reads the published live_params.json and matchups_slates.json', () => {
    const ctx = loadWpContext(DATA_DIR);
    expect(ctx).not.toBeNull();
    expect(ctx!.sigma).toBe(liveParams.win_probability.margin_sigma);
    expect(ctx!.pregame.size).toBeGreaterThan(0);
  });
});
