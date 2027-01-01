import fs from 'fs';
import path from 'path';
import { describe, expect, it, vi } from 'vitest';
import type { MatchupGame } from '@/lib/matchupTypes';
import type { MomentumPayload } from '@/lib/momentumTypes';
import type { TeamShotDefenceFile } from '@/lib/teamShotDefenceTypes';
import { signedPoints } from '@/lib/teamShotDefenceTypes';
import {
  getTeamPageData,
  readCrosswalkTeams,
  type TeamScheduleGame,
  type TeamStanding,
} from '@/lib/teamPageData';
import { STANDOUT_FIGURES } from '@/lib/teamReportConfig';
import {
  buildTeamReport,
  rankStandouts,
  readTeamReport,
  type ReportFigureKey,
  type StandoutCandidate,
} from '@/lib/teamReport';

const KEYS: ReportFigureKey[] = [
  'ortg',
  'drtg',
  'net',
  'point_diff',
  'clutch_record',
  'clutch_games',
  'corner3_share',
  'above_break3_share',
  'mid_range_share',
];

const c = (key: ReportFigureKey, position: number, of = 30): StandoutCandidate => ({
  key,
  label: key,
  value: 'x',
  sample: 's',
  position,
  of,
});

const readData = <T>(file: string): T =>
  JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', file), 'utf-8')) as T;

describe('rankStandouts', () => {
  it('keeps only the top and bottom three, counting from the nearer end', () => {
    expect(rankStandouts([c('ortg', 4), c('corner3_share', 27)])).toEqual([]);
    expect(rankStandouts([c('ortg', 28)])[0]).toMatchObject({ end: 'lowest', position: 3, of: 30 });
    expect(rankStandouts([c('ortg', 3)])[0]).toMatchObject({ end: 'highest', position: 3, of: 30 });
  });

  it('lists the most extreme first, ties in the order given, three at most', () => {
    const out = rankStandouts([c('ortg', 2), c('drtg', 30), c('net', 1), c('corner3_share', 3)]);
    expect(out.map((s) => s.key)).toEqual(['drtg', 'net', 'ortg']);
  });

  it('gives nothing when fewer than six teams are ordered', () => {
    expect(rankStandouts([c('corner3_share', 1, 5)])).toEqual([]);
  });

  it('draws only on the two approved figures, each at or above 0.7', () => {
    expect(STANDOUT_FIGURES.map((f) => f.key)).toEqual(['ortg', 'corner3_share']);
    for (const f of STANDOUT_FIGURES) expect(f.reliability).toBeGreaterThanOrEqual(0.7);
  });
});

/** Made-up payloads: `codes` teams, with the same shape as the published files. */
function madeUp(opts: { gamesInWindow?: number; heldTeam?: string } = {}) {
  const codes = ['AAA', 'BBB', 'CCC', 'DDD', 'EEE', 'FFF', 'GGG'];
  const rating = (value: number, rank: number) => ({ value, rank, season: 2027, change: null });
  const momentum = {
    through_date: '2026-12-30',
    boards: {
      '18': {
        window: 18,
        ranked_count: codes.length,
        team_count: codes.length,
        rows: codes.map((team, i) => ({
          team,
          ranked: true,
          games_in_window: opts.gamesInWindow ?? 18,
          ratings: { ortg: rating(120 - i, i + 1), drtg: rating(110, 1), net: rating(-4.1, 1) },
        })),
      },
    },
    team_clutch: {
      by_window: {
        season: {
          rows: codes.map((team) => ({
            team,
            games_played: 34,
            clutch_games: 0,
            clutch_wins: 0,
            clutch_losses: 0,
          })),
        },
      },
    },
  } as unknown as MomentumPayload;
  const defence = Object.fromEntries(
    codes.map((team, i) => {
      const held = team === opts.heldTeam;
      const share = {
        tier: held ? 'hidden' : 'ranked',
        value: held ? null : (codes.length - i) / 100,
        attempts: 2000,
        hold: null,
      };
      const file = {
        team,
        through_date: '2026-12-29',
        opponent_shots: 2000,
        zones: ['corner_3', 'above_break_3', 'mid_range'].map((zone) => ({ zone, share })),
      };
      return [team, file as unknown as TeamShotDefenceFile];
    }),
  );
  return { momentum, defence };
}

const fromMadeUp = (team: string, opts?: Parameters<typeof madeUp>[0]) =>
  buildTeamReport({ team, standing: null, schedule: null, ...madeUp(opts) });

const figure = (r: ReturnType<typeof buildTeamReport>, key: ReportFigureKey) => {
  const f = r.figures.find((x) => x.key === key);
  if (!f) throw new Error(`no figure ${key}`);
  return f;
};

describe('buildTeamReport', () => {
  it('gives nine rows with a reason each, and no standouts, when a team is in no payload', () => {
    const r = buildTeamReport({ team: 'ZZZ', standing: null, schedule: null, momentum: null, defence: {} });
    expect(r.figures.map((f) => f.key)).toEqual(KEYS);
    expect(r.figures.every((f) => f.value === null && !!f.note)).toBe(true);
    expect(r.record).toBeNull();
    expect(r.standouts).toEqual([]);
    expect(r.dates).toEqual([]);
  });

  it('positions offensive rating and corner-three share only, and picks them as standouts', () => {
    const r = fromMadeUp('AAA');
    expect(r.figures.filter((f) => f.position).map((f) => f.key)).toEqual(['ortg', 'corner3_share']);
    expect(figure(r, 'corner3_share').position).toEqual({ position: 1, of: 7 });
    expect(r.standouts.map((s) => [s.key, s.end, s.position, s.of])).toEqual([
      ['ortg', 'highest', 1, 7],
      ['corner3_share', 'highest', 1, 7],
    ]);
    expect(figure(r, 'net').value).toBe('−4.1');
    expect(figure(r, 'drtg').note).toBe('Early read, not ranked');
  });

  it('shows a short window without a position or a standout', () => {
    const r = fromMadeUp('AAA', { gamesInWindow: 12 });
    expect(figure(r, 'ortg')).toMatchObject({ value: '120.0', sample: 'last 12 games', position: null });
    expect(r.standouts.map((s) => s.key)).toEqual(['corner3_share']);
  });

  it('leaves a held corner share out of the ordering', () => {
    const r = fromMadeUp('AAA', { heldTeam: 'GGG' });
    expect(figure(r, 'corner3_share').position).toEqual({ position: 1, of: 6 });
    const held = fromMadeUp('GGG', { heldTeam: 'GGG' });
    expect(figure(held, 'corner3_share')).toMatchObject({ value: null, position: null });
    expect(figure(held, 'corner3_share').note).toBeTruthy();
  });

  it('says so when a team has no clutch games yet', () => {
    const r = fromMadeUp('AAA');
    expect(figure(r, 'clutch_record')).toMatchObject({ value: null, note: 'No clutch games yet' });
    expect(figure(r, 'clutch_games').value).toBe('0 of 34');
  });

  // A record of null has two causes, and only one of them means no games were played.
  const played = [{ game_date: '2026-12-29', is_completed: true }] as unknown as TeamScheduleGame[];
  const toCome = [{ game_date: '2027-01-02', is_completed: false }] as unknown as TeamScheduleGame[];
  const noRecord = { record: null } as unknown as TeamStanding;

  it.each([
    ['the record file lacks a team that has played', null, played, 'Not published'],
    ['the games file is missing', noRecord, null, 'Not published'],
    ['a played game has no score', noRecord, played, 'Not published'],
    ['no game has been played', noRecord, toCome, 'No games played yet'],
  ])('says why there is no record when %s', (_, standing, schedule, note) => {
    const src = madeUp();
    // The made-up ratings file has games for every team unless the case is an unplayed one.
    if (note === 'No games played yet') src.momentum.team_clutch!.by_window.season!.rows[0].games_played = 0;
    const r = buildTeamReport({ team: 'AAA', standing, schedule, ...src });
    expect(r.recordNote).toBe(note);
    expect(figure(r, 'point_diff').note).toBe(note);
  });

  // The games file can trail the ratings file, so it alone cannot show that nothing was played.
  it('does not say no games were played when the ratings file has some', () => {
    const src = madeUp();
    src.momentum.team_clutch!.by_window.season!.rows[0].games_played = 1;
    const r = buildTeamReport({ team: 'AAA', standing: noRecord, schedule: toCome, ...src });
    expect(r.recordNote).toBe('Not published');
  });

  it('notes an uncounted game once the ratings file reaches its date, however the counts compare', () => {
    const standing = (wins: number) =>
      ({ record: { wins, losses: 13, pointsFor: 100, pointsAgainst: 90 } }) as unknown as TeamStanding;
    const build = (wins: number, uncountedDates: string[]) =>
      buildTeamReport({ team: 'AAA', standing: standing(wins), schedule: null, uncountedDates, ...madeUp() });
    expect(build(20, ['2026-12-11']).uncountedGameNote).toBe(true);
    // The record file two games ahead of the ratings file.
    expect(build(23, ['2026-12-11']).uncountedGameNote).toBe(true);
    expect(build(20, []).uncountedGameNote).toBe(false);
    expect(build(20, ['2026-12-31']).uncountedGameNote).toBe(false);
  });

  it('says Not published for an empty rating instead of failing the build', () => {
    const src = madeUp();
    const row = src.momentum.boards['18'].rows[0];
    (row.ratings.net as { value: number | null }).value = null;
    const r = buildTeamReport({ team: 'AAA', standing: null, schedule: null, ...src });
    expect(figure(r, 'net')).toMatchObject({ value: null, note: 'Not published' });
    expect(figure(r, 'ortg').value).toBe('120.0');
  });

  it('dates each source separately', () => {
    expect(fromMadeUp('AAA').dates).toEqual([
      { label: 'Ratings and clutch games', date: '2026-12-30' },
      { label: 'Opponent shots', date: '2026-12-29' },
    ]);
  });
});

/**
 * Runs `body` with each file read from disk once. readTeamReport reads its files
 * again for every team, which over 30 teams can pass the test's time limit on a
 * busy machine (kailot-harris/NBA_analytics#725). Each call still parses its own
 * copy, and the site build reads as before.
 */
function readingEachFileOnce(body: () => void): void {
  const read = fs.readFileSync;
  const seen = new Map<string, ReturnType<typeof read>>();
  const spy = vi.spyOn(fs, 'readFileSync').mockImplementation((file, options) => {
    const key = `${String(file)}|${JSON.stringify(options)}`;
    let content = seen.get(key);
    if (content === undefined) {
      content = read(file, options);
      seen.set(key, content);
    }
    return content;
  });
  try {
    body();
  } finally {
    spy.mockRestore();
  }
}

describe('readTeamReport on the published files', () => {
  const momentum = readData<MomentumPayload>('momentum_board.json');
  const teams = readCrosswalkTeams().map((t) => t.team);

  const slates = readData<{ matchups: MatchupGame[] }>('matchups_slates.json');

  it('matches the source files for every team', () => {
    readingEachFileOnce(() => {
      expect(teams).toHaveLength(30);
      for (const team of teams) {
        const r = readTeamReport(team);
        expect(r.figures.map((f) => f.key), team).toEqual(KEYS);

        const row = momentum.boards['18'].rows.find((x) => x.team === team);
        expect(row, team).toBeDefined();
        if (!row) continue;
        expect(figure(r, 'ortg').value, team).toBe(row.ratings.ortg.value.toFixed(1));
        expect(figure(r, 'drtg').value, team).toBe(row.ratings.drtg.value.toFixed(1));
        const net = row.ratings.net.value;
        const size = Math.abs(net).toFixed(1);
        expect(figure(r, 'net').value, team).toBe(Number(size) === 0 ? size : `${net < 0 ? '−' : '+'}${size}`);

        const { standing } = getTeamPageData(team, []);
        // A missing projections file would otherwise make every record comparison null against null.
        expect(standing, team).not.toBeNull();
        const record = standing?.record ?? null;
        expect(r.record, team).toEqual(record && { wins: record.wins, losses: record.losses });
        if (record) {
          const diff = Number(figure(r, 'point_diff').value?.replace('−', '-'));
          expect(diff, team).toBe(record.pointsFor - record.pointsAgainst);
        }

        const clutch = momentum.team_clutch?.by_window.season.rows.find((x) => x.team === team);
        expect(clutch, team).toBeDefined();
        if (!clutch) continue;
        expect(figure(r, 'clutch_record').value, team).toBe(
          clutch.clutch_games ? `${clutch.clutch_wins}-${clutch.clutch_losses}` : null,
        );
        expect(figure(r, 'clutch_games').value, team).toBe(`${clutch.clutch_games} of ${clutch.games_played}`);
        const uncounted = slates.matchups.some(
          (g) =>
            g.counts_in_standings === false &&
            (g.home_team === team || g.away_team === team) &&
            g.game_date <= momentum.through_date,
        );
        expect(r.uncountedGameNote, team).toBe(!!record && uncounted);

        const file = readData<TeamShotDefenceFile>(`team_shot_defence/${team.toLowerCase()}.json`);
        for (const [key, zone] of [
          ['corner3_share', 'corner_3'],
          ['above_break3_share', 'above_break_3'],
          ['mid_range_share', 'mid_range'],
        ] as const) {
          const value = file.zones.find((z) => z.zone === zone)?.share.value ?? null;
          expect(figure(r, key).value, `${team} ${zone}`).toBe(value === null ? null : signedPoints(value));
        }

        const corner = (code: string) =>
          readData<TeamShotDefenceFile>(`team_shot_defence/${code.toLowerCase()}.json`).zones.find(
            (z) => z.zone === 'corner_3',
          )?.share;
        const ordered = teams.map(corner).flatMap((s) => (s?.tier === 'ranked' && s.value !== null && !s.hold ? [s.value] : []));
        const own = corner(team);
        expect(figure(r, 'corner3_share').position, team).toEqual(
          own?.tier === 'ranked' && own.value !== null && !own.hold
            ? { position: 1 + ordered.filter((v) => v > (own.value as number)).length, of: ordered.length }
            : null,
        );

        expect(figure(r, 'ortg').position?.position ?? null, team).toBe(
          row.ranked && row.games_in_window >= 18 ? row.ratings.ortg.rank : null,
        );
        expect(r.standouts.length, team).toBeLessThanOrEqual(3);
      }
    });
  });
});
