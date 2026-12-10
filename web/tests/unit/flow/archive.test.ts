/**
 * Producer transform (lib/flow/nflArchive.ts) on captured ESPN summaries:
 * the archive passes its contract and plays[i].order === i, also when ESPN
 * logs a play late (its sequenceNumber out of line with its feed position).
 */
import { describe, expect, it } from 'vitest';
import regFixture from '../../fixtures/flow/espn_summary_car_tb_final.json';
import otFixture from '../../fixtures/flow/espn_summary_ot_final.json';
import { FlowArchiveSchema, FlowStateSchema, emptyFlowState } from '@/lib/flow/archiveSchema';
import {
  athleteIdFromRef,
  corePlaysUrl,
  etDate,
  loadCoreParticipants,
  parseCorePlays,
  summaryToArchive,
  wpInputsForEvent,
  type WpSources,
} from '@/lib/flow/nflArchive';
import { adaptSummary } from '@/lib/live/espnAdapter';
import { playHomeWps } from '@/lib/live/playWp';
import { parseLiveWpModel } from '@/components/fo-shared/live/wp/nflSituationWp';
import stateFile from '@/public/data/flow/_state.json';
import predictionsFile from '@/public/data/flow/_predictions.json';
import liveParams from '@/public/data/live_params.json';
import liveWpModel from '@/public/data/live_wp_model.json';
import syntheticModel from '../../fixtures/live/wp_model_synthetic.json';
import coreFixture from '../../fixtures/flow/espn_core_plays_car_tb_final.json';

const NOW = new Date('2026-12-05T12:00:00Z');
const clone = <T,>(x: T): T => JSON.parse(JSON.stringify(x)) as T;

function archiveOf(raw: unknown) {
  const r = summaryToArchive(raw, NOW);
  if (!r.ok) throw new Error(r.error);
  return r.archive;
}

describe('summaryToArchive', () => {
  it.each([
    ['regulation', regFixture],
    ['overtime', otFixture],
  ])('%s fixture: valid archive, order === index, header fields', (_n, fx) => {
    const a = archiveOf(fx);
    expect(FlowArchiveSchema.safeParse(a).success).toBe(true);
    a.plays.forEach((p, i) => expect(p.order).toBe(i));
    expect(a.schemaVersion).toBe(1);
    expect(a.sport).toBe('nfl');
    expect(a.status).toBe('final');
    expect(a.generatedAt).toBe(NOW.toISOString());
    // Final play's score equals the header's final score.
    const last = a.plays[a.plays.length - 1];
    expect([last.homeScore, last.awayScore]).toEqual([a.home.score, a.away.score]);
    // Every play is in a drive, and every drive of the feed is present.
    const drives = new Set(a.plays.map((p) => p.nfl?.driveId));
    expect(drives.size).toBe(fx.drives.previous.length);
  });

  it('regulation fixture: CAR 38 at TB 20, 4 periods, ET date', () => {
    const a = archiveOf(regFixture);
    expect(a.gameId).toBe('401873094');
    expect([a.away.abbr, a.away.score, a.home.abbr, a.home.score]).toEqual(['CAR', 38, 'TB', 20]);
    expect(a.periods).toBe(4);
    expect(a.plays).toHaveLength(183);
    expect(a.date).toBe('2026-11-30'); // kickoff 01:15Z on Dec 1 is the evening of Nov 30 in ET
    expect(a.season).toBe(2026);
  });

  it('overtime fixture: 5 periods', () => {
    const a = archiveOf(otFixture);
    expect([a.away.abbr, a.away.score, a.home.abbr, a.home.score]).toEqual(['BAL', 23, 'HOU', 26]);
    expect(a.periods).toBe(5);
    expect(a.plays.filter((p) => p.period === 5)).toHaveLength(17);
  });

  it('a late-logged play (sequenceNumber far out of line) keeps its feed position', () => {
    const raw = clone(regFixture);
    const drive = raw.drives.previous[3];
    const target = drive.plays[2];
    const text = target.text;
    target.sequenceNumber = '99999999';
    const a = archiveOf(raw);
    expect(FlowArchiveSchema.safeParse(a).success).toBe(true);
    a.plays.forEach((p, i) => expect(p.order).toBe(i));
    const before = raw.drives.previous.slice(0, 3).reduce((n: number, d: { plays: unknown[] }) => n + d.plays.length, 0);
    expect(a.plays[before + 2].text).toBe(text);
    expect(a.plays[before + 2].nfl?.seq).toBe(99999999);
    expect(a.plays).toHaveLength(183);
  });

  it('a play logged with a lower sequenceNumber than the play before it also keeps its position', () => {
    const raw = clone(otFixture);
    const plays = raw.drives.previous[5].plays;
    plays[3].sequenceNumber = '1';
    const a = archiveOf(raw);
    a.plays.forEach((p, i) => expect(p.order).toBe(i));
    const before = raw.drives.previous.slice(0, 5).reduce((n: number, d: { plays: unknown[] }) => n + d.plays.length, 0);
    expect(a.plays[before + 3].text).toBe(plays[3].text);
  });

  it('a game ESPN does not mark final yields no archive', () => {
    const raw = clone(regFixture);
    raw.header.competitions[0].status.type.completed = false;
    const r = summaryToArchive(raw, NOW);
    expect(r).toMatchObject({ ok: false, final: false });
  });

  it('the contract rejects an out-of-order index', () => {
    const a = archiveOf(regFixture);
    const bad = { ...a, plays: [a.plays[1], a.plays[0], ...a.plays.slice(2)] };
    expect(FlowArchiveSchema.safeParse(bad).success).toBe(false);
  });

  it('etDate uses the America/New_York calendar date', () => {
    expect(etDate('2026-12-01T04:30:00Z')).toBe('2026-11-30');
    expect(etDate('2026-12-01T05:30:00Z')).toBe('2026-12-01');
  });
});

describe('per-play homeWp (stored at archive time)', () => {
  const SIGMA = liveParams.win_probability.margin_sigma;
  const MARGIN = -2.5; // a pre-game home margin; any finite value exercises the path
  const models = [
    ['score-and-clock (no model)', null],
    ['committed live_wp_model.json', parseLiveWpModel(liveWpModel)],
    ['synthetic shipped model', parseLiveWpModel(syntheticModel.model)],
  ] as const;

  it.each(models)('%s: every homeWp is in [0,1] and equals the live function on the fixture', (_n, parsed) => {
    const model = parsed && parsed.ok ? parsed.model : null;
    for (const fx of [regFixture, otFixture]) {
      const r = summaryToArchive(fx, NOW, { margin: MARGIN, sigma: SIGMA, model });
      if (!r.ok) throw new Error(r.error);
      const a = r.archive;
      expect(FlowArchiveSchema.safeParse(a).success).toBe(true);
      expect(a.wpInputs).toEqual({ margin: MARGIN, sigma: SIGMA });
      const s = adaptSummary(fx);
      if (!s.ok) throw new Error(s.error);
      const home = a.home;
      const away = a.away;
      const expected = playHomeWps(s.plays, { homeId: home.id, awayId: away.id, homeAbbr: home.abbr, awayAbbr: away.abbr, margin: MARGIN, sigma: SIGMA, model, current: null });
      expect(expected).toHaveLength(a.plays.length);
      a.plays.forEach((p, i) => {
        expect(p.homeWp).not.toBeNull();
        expect(p.homeWp).toBeGreaterThanOrEqual(0);
        expect(p.homeWp).toBeLessThanOrEqual(1);
        expect(p.homeWp).toBe(expected[i]);
      });
    }
  });

  it('the shipped model changes the stored values relative to score-and-clock', () => {
    const parsed = parseLiveWpModel(syntheticModel.model);
    if (!parsed.ok) throw new Error('model');
    const a = summaryToArchive(regFixture, NOW, { margin: MARGIN, sigma: SIGMA, model: parsed.model });
    const b = summaryToArchive(regFixture, NOW, { margin: MARGIN, sigma: SIGMA, model: null });
    if (!a.ok || !b.ok) throw new Error('archive');
    expect(a.archive.plays.some((p, i) => p.homeWp !== b.archive.plays[i].homeWp)).toBe(true);
  });

  it('without pre-game inputs every homeWp is null and wpInputs is null/null', () => {
    const a = archiveOf(regFixture);
    expect(a.wpInputs).toEqual({ margin: null, sigma: null });
    expect(a.plays.every((p) => p.homeWp === null)).toBe(true);
    expect(FlowArchiveSchema.safeParse(a).success).toBe(true);
  });

  it('the contract rejects mixed cases: half the inputs, values without inputs, inputs without values, out of range', () => {
    const withWp = summaryToArchive(regFixture, NOW, { margin: MARGIN, sigma: SIGMA, model: null });
    if (!withWp.ok) throw new Error(withWp.error);
    const a = withWp.archive;
    const none = archiveOf(regFixture);
    expect(FlowArchiveSchema.safeParse({ ...a, wpInputs: { margin: MARGIN, sigma: null } }).success).toBe(false);
    expect(FlowArchiveSchema.safeParse({ ...a, wpInputs: { margin: null, sigma: null } }).success).toBe(false);
    expect(FlowArchiveSchema.safeParse({ ...none, wpInputs: { margin: MARGIN, sigma: SIGMA } }).success).toBe(false);
    expect(FlowArchiveSchema.safeParse({ ...a, plays: a.plays.map((p, i) => (i === 7 ? { ...p, homeWp: null } : p)) }).success).toBe(false);
    expect(FlowArchiveSchema.safeParse({ ...a, plays: a.plays.map((p, i) => (i === 7 ? { ...p, homeWp: 1.2 } : p)) }).success).toBe(false);
    const { wpInputs: _drop, ...noField } = a;
    expect(FlowArchiveSchema.safeParse(noField).success).toBe(false);
  });
});

describe('wpInputsForEvent', () => {
  const src = (over: Partial<WpSources> = {}): WpSources => ({
    sigma: 12.6,
    model: null,
    crosswalk: [{ game_id: '2026_13_CAR_TB', espn_event_id: 401873094 }, { game_id: '2026_13_X_Y', espn_event_id: '401873095' }],
    matchups: [{ game_id: '2026_13_CAR_TB', projected_margin: 2.5, home_win_prob: 0.57 }, { game_id: '2026_13_X_Y', projected_margin: null, home_win_prob: null }],
    ...over,
  });

  it('maps the event to its game and takes the pre-game margin and sigma', () => {
    const wp = wpInputsForEvent('401873094', src());
    expect(wp).not.toBeNull();
    expect(wp?.sigma).toBe(12.6);
    expect(Number.isFinite(wp?.margin)).toBe(true);
    expect(wp?.model).toBeNull();
  });

  it('is null when the event is unknown, the game has no projection, or sigma is missing', () => {
    expect(wpInputsForEvent('400000000', src())).toBeNull();
    expect(wpInputsForEvent('401873095', src())).toBeNull();
    expect(wpInputsForEvent('401873094', src({ sigma: null }))).toBeNull();
    expect(wpInputsForEvent('401873094', src({ matchups: [] }))).toBeNull();
  });

  describe('fallback to the prediction log export (flow/_predictions.json, #297)', () => {
    const logged = [
      { espn_event_id: '401873094', predicted_home_margin: -3.25, logged_at: '2026-11-16T07:59:29Z' },
      { espn_event_id: '401873095', predicted_home_margin: 4.5, logged_at: '2026-11-16T07:59:29Z' },
      { espn_event_id: '401873096', predicted_home_margin: 1.75, logged_at: '2026-11-16T07:59:29Z' },
    ];

    it('uses the logged margin when the current slate has no entry for the game', () => {
      expect(wpInputsForEvent('401873094', src({ matchups: [], loggedPredictions: logged }))).toEqual({ margin: -3.25, sigma: 12.6, model: null });
      // Not in the crosswalk at all: the export is keyed by event id, so it still applies.
      expect(wpInputsForEvent('401873096', src({ loggedPredictions: logged }))).toEqual({ margin: 1.75, sigma: 12.6, model: null });
      // In the slate but without a projection.
      expect(wpInputsForEvent('401873095', src({ loggedPredictions: logged }))?.margin).toBe(4.5);
    });

    it('is null when the export has no entry for the game either, or sigma is missing', () => {
      expect(wpInputsForEvent('400000000', src({ loggedPredictions: logged }))).toBeNull();
      expect(wpInputsForEvent('401873094', src({ matchups: [], loggedPredictions: [] }))).toBeNull();
      expect(wpInputsForEvent('401873094', src({ matchups: [], loggedPredictions: [{ espn_event_id: '401873094', predicted_home_margin: null }] }))).toBeNull();
      expect(wpInputsForEvent('401873094', src({ matchups: [], sigma: null, loggedPredictions: logged }))).toBeNull();
    });

    it('lets the current slate win when it has the game', () => {
      const fromSlate = wpInputsForEvent('401873094', src());
      expect(wpInputsForEvent('401873094', src({ loggedPredictions: logged }))).toEqual(fromSlate);
      expect(fromSlate?.margin).not.toBe(-3.25);
    });
  });
});

describe('committed flow/_predictions.json', () => {
  it('carries one prediction per ESPN event id and nothing else', () => {
    expect(typeof predictionsFile.generated_at).toBe('string');
    const ids = predictionsFile.predictions.map((p) => p.espn_event_id);
    expect(new Set(ids).size).toBe(ids.length);
    for (const p of predictionsFile.predictions) {
      expect(Object.keys(p).sort()).toEqual(['espn_event_id', 'logged_at', 'predicted_home_margin']);
      expect(p.espn_event_id).toMatch(/^\d+$/);
      expect(Number.isFinite(p.predicted_home_margin)).toBe(true);
      expect(Number.isNaN(Date.parse(p.logged_at))).toBe(false);
    }
  });
});

describe('committed _state.json', () => {
  it('passes the state contract', () => {
    // Was the empty initial state until the season backfill (#297) archived games.
    expect(() => FlowStateSchema.parse(stateFile)).not.toThrow();
    expect(Object.keys(emptyFlowState()).sort()).toEqual(Object.keys(FlowStateSchema.parse(stateFile)).sort());
  });
});

describe('per-play participants (ESPN core API plays feed, joined on play id)', () => {
  const parsed = parseCorePlays(coreFixture);
  if (!parsed.ok) throw new Error(parsed.error);
  const byPlay = parsed.byPlay;
  const withPlayers = () => {
    const r = summaryToArchive(regFixture, NOW, null, byPlay);
    if (!r.ok) throw new Error(r.error);
    return r.archive;
  };
  /** ESPN play id per archived play, read from the raw summary by sequenceNumber (the transform's own join key). */
  const playIdBySeq = new Map<number, string>();
  for (const d of regFixture.drives.previous) for (const p of d.plays as { id: string; sequenceNumber: string }[]) {
    if (!playIdBySeq.has(Number(p.sequenceNumber))) playIdBySeq.set(Number(p.sequenceNumber), p.id);
  }

  it('the core fixture is one full page for event 401873094 and joins every archived play', () => {
    expect(coreFixture.count).toBe(coreFixture.items.length);
    const a = withPlayers();
    expect(a.plays.every((p) => byPlay.has(playIdBySeq.get(p.nfl!.seq)!))).toBe(true);
  });

  it('a known pass play has passer and receiver roles, and athleteIds in listed order', () => {
    const a = withPlayers();
    const p = a.plays.find((x) => x.text.startsWith('(Shotgun) B.Young pass short right to C.Hubbard pushed ob at TB 36'));
    expect(p).toBeDefined();
    // Names and sides come from the summary's own box score (#290): CAR is away, TB home.
    expect(p!.nfl?.participants).toEqual([
      { athleteId: '4685720', role: 'passer', name: 'Bryce Young', side: 'away' },
      { athleteId: '4241416', role: 'receiver', name: 'Chuba Hubbard', side: 'away' },
      { athleteId: '4428522', role: 'tackler', name: 'Tykee Smith', side: 'home' },
    ]);
    expect(p!.athleteIds).toEqual(['4685720', '4241416', '4428522']);
  });

  it('every archived play with core participants has non-empty athleteIds = unique participant ids in order', () => {
    const a = withPlayers();
    expect(FlowArchiveSchema.safeParse(a).success).toBe(true);
    let matched = 0;
    for (const p of a.plays) {
      const core = byPlay.get(playIdBySeq.get(p.nfl!.seq)!) ?? [];
      expect(p.nfl?.participants.map((x) => ({ athleteId: x.athleteId, role: x.role }))).toEqual(core);
      expect(p.athleteIds).toEqual([...new Set(core.map((c) => c.athleteId))]);
      if (core.length > 0) {
        matched += 1;
        expect(p.athleteIds.length).toBeGreaterThan(0);
      }
    }
    expect(matched).toBeGreaterThan(0);
    // Roles are ESPN's participant types verbatim.
    const roles = new Set(a.plays.flatMap((p) => p.nfl!.participants.map((x) => x.role)));
    for (const r of ['passer', 'receiver', 'rusher', 'tackler', 'assistedBy', 'punter', 'returner', 'other']) expect(roles.has(r)).toBe(true);
  });

  it('resolves every credited participant to a team and a name from the box score (#290)', () => {
    const all = withPlayers().plays.flatMap((p) => p.nfl!.participants);
    expect(all.length).toBeGreaterThan(0);

    // A resolved participant has both a side and a name, or neither.
    for (const x of all) expect(x.side == null).toBe(x.name == null);

    // The box score lists everyone who recorded a statistic. The only
    // participants it misses in this game are long snappers and players
    // flagged for a penalty, which the awards do not credit anyway.
    const unresolved = all.filter((x) => x.side == null);
    expect(new Set(unresolved.map((x) => x.role))).toEqual(new Set(['snapper', 'penalized']));

    // Both teams are represented, so the map is not collapsing onto one side.
    const sides = new Set(all.filter((x) => x.side != null).map((x) => x.side));
    expect(sides).toEqual(new Set(['home', 'away']));
  });

  it('leaves a participant unresolved rather than guessing when the summary has no box score', () => {
    const { boxscore: _drop, ...noBox } = regFixture as Record<string, unknown>;
    const r = summaryToArchive(noBox, NOW, null, byPlay);
    if (!r.ok) throw new Error(r.error);
    const all = r.archive.plays.flatMap((p) => p.nfl!.participants);
    expect(all.length).toBeGreaterThan(0);
    expect(all.every((x) => x.side === null && x.name === null)).toBe(true);
  });

  it('a play with no core match, or no feed at all, keeps empty athleteIds and participants', () => {
    const a = withPlayers();
    const target = a.plays[10];
    const missing = new Map(byPlay);
    missing.delete(playIdBySeq.get(target.nfl!.seq)!);
    const r = summaryToArchive(regFixture, NOW, null, missing);
    if (!r.ok) throw new Error(r.error);
    expect(r.archive.plays[10].athleteIds).toEqual([]);
    expect(r.archive.plays[10].nfl?.participants).toEqual([]);
    expect(r.archive.plays[11].athleteIds).toEqual(a.plays[11].athleteIds);
    const none = archiveOf(regFixture);
    expect(none.plays.every((p) => p.athleteIds.length === 0 && p.nfl?.participants.length === 0)).toBe(true);
    expect(FlowArchiveSchema.safeParse(none).success).toBe(true);
  });

  it('the contract rejects a participant missing a field, or with extra fields', () => {
    const a = withPlayers();
    const i = a.plays.findIndex((p) => (p.nfl?.participants.length ?? 0) > 0);
    const withParts = (parts: unknown[]) => ({ ...a, plays: a.plays.map((p, j) => (j === i ? { ...p, nfl: { ...p.nfl, participants: parts } } : p)) });
    // name and side are required but nullable: a player the box score did not list (#290).
    expect(FlowArchiveSchema.safeParse(withParts([{ athleteId: '1', role: 'passer', name: 'Bryce Young', side: 'home' }])).success).toBe(true);
    expect(FlowArchiveSchema.safeParse(withParts([{ athleteId: '1', role: 'snapper', name: null, side: null }])).success).toBe(true);
    expect(FlowArchiveSchema.safeParse(withParts([{ role: 'passer', name: null, side: null }])).success).toBe(false);
    expect(FlowArchiveSchema.safeParse(withParts([{ athleteId: '1', name: null, side: null }])).success).toBe(false);
    expect(FlowArchiveSchema.safeParse(withParts([{ athleteId: '1', role: 'passer' }])).success).toBe(false);
    expect(FlowArchiveSchema.safeParse(withParts([{ athleteId: '', role: 'passer', name: null, side: null }])).success).toBe(false);
    expect(FlowArchiveSchema.safeParse(withParts([{ athleteId: '1', role: 'passer', name: '', side: null }])).success).toBe(false);
    expect(FlowArchiveSchema.safeParse(withParts([{ athleteId: '1', role: 'passer', name: null, side: 'neither' }])).success).toBe(false);
    expect(FlowArchiveSchema.safeParse(withParts([{ athleteId: '1', role: 'passer', name: null, side: null, extra: 1 }])).success).toBe(false);
    const { participants: _drop, ...noField } = a.plays[i].nfl!;
    expect(FlowArchiveSchema.safeParse({ ...a, plays: a.plays.map((p, j) => (j === i ? { ...p, nfl: noField } : p)) }).success).toBe(false);
  });

  it('athleteIdFromRef reads the id after /athletes/ and before the query', () => {
    expect(athleteIdFromRef('http://sports.core.api.espn.com/v2/sports/football/leagues/nfl/seasons/2026/athletes/15928?lang=en&region=us')).toBe('15928');
    expect(athleteIdFromRef('http://sports.core.api.espn.com/v2/sports/football/leagues/nfl/positions/23')).toBeNull();
  });

  it('parseCorePlays rejects a partial page or a bad shape', () => {
    expect(parseCorePlays({ count: coreFixture.count + 1, items: coreFixture.items }).ok).toBe(false);
    expect(parseCorePlays({ items: [] }).ok).toBe(false);
    expect(parseCorePlays(null).ok).toBe(false);
  });

  it('loadCoreParticipants never throws: a failed or bad fetch gives byPlay null with the reason', async () => {
    const urls: string[] = [];
    const ok = await loadCoreParticipants('401873094', async (u) => {
      urls.push(u);
      return coreFixture;
    });
    expect(urls).toEqual([corePlaysUrl('401873094')]);
    expect(urls[0]).toBe('https://sports.core.api.espn.com/v2/sports/football/leagues/nfl/events/401873094/competitions/401873094/plays?limit=1000');
    expect(ok.byPlay?.size).toBe(coreFixture.items.length);
    const failed = await loadCoreParticipants('401873094', async () => {
      throw new Error('HTTP 503');
    });
    expect(failed).toEqual({ byPlay: null, error: 'HTTP 503' });
    const bad = await loadCoreParticipants('401873094', async () => ({ unexpected: true }));
    expect(bad.byPlay).toBeNull();
    expect(bad.error).toMatch(/schema/);
  });
});
