/**
 * Hot & cold vs. season (NFL_analytics#307 phase 2): the game-share denominator, the
 * label bands and their volume minimums, reading this game's offensive lines out of
 * ESPN's category-shaped box score, and reading the season lines out of the columnar
 * live_season_lines.json the pipeline writes.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import type { BoxTeam } from '@/lib/live/espnAdapter';
import {
  COLD_MIN_TOUCHES,
  GAME_SHARE_FLOOR,
  HOT_MIN_TOUCHES,
  MARGIN_SHARE,
  MARGIN_YARDS,
  gameLinesFromBox,
  gameShare,
  hotCold,
  hotColdStatus,
  scrimmageYards,
  seasonLinesFromExport,
  touches,
  type GameLine,
  type SeasonLine,
} from '@/lib/live/hotCold';

const gameLine = (over: Partial<GameLine> & { id: string }): GameLine => ({
  name: `Player ${over.id}`,
  passAttempts: 0, completions: 0, passingYards: 0, passingTds: 0,
  carries: 0, rushingYards: 0, rushingTds: 0,
  targets: 0, receptions: 0, receivingYards: 0, receivingTds: 0,
  ...over,
});

const seasonLine = (over: Partial<SeasonLine> = {}): SeasonLine => ({
  games: 10, name: 'Player', position: 'RB', team: 'KC',
  passAttempts: 0, passingYards: 0, passingTds: 0,
  carries: 0, rushingYards: 0, rushingTds: 0,
  targets: 0, receptions: 0, receivingYards: 0, receivingTds: 0,
  ...over,
});

describe('gameShare', () => {
  it('is the share of a full game that has elapsed, not the share of the period', () => {
    expect(gameShare(1, 900)).toBeCloseTo(0, 6); // kickoff
    expect(gameShare(1, 450)).toBeCloseTo(0.125, 6); // halfway through the 1st
    expect(gameShare(3, 900)).toBeCloseTo(0.5, 6); // halftime over
    expect(gameShare(4, 0)).toBeCloseTo(1, 6);
  });

  it('clamps overtime and a finished game to one full game', () => {
    // A fifth quarter has had more than a game's worth of clock, but expecting more
    // than a full season game's production out of it would inflate every row.
    expect(gameShare(5, 300)).toBe(1);
    expect(gameShare(2, 600, true)).toBe(1);
  });

  it('never goes negative on a nonsense period or clock', () => {
    expect(gameShare(0, 900)).toBe(0);
    expect(gameShare(Number.NaN, 100)).toBe(0);
    expect(gameShare(2, -50)).toBeGreaterThanOrEqual(0.25);
  });
});

describe('hotColdStatus', () => {
  it('needs the yardage floor, not just a share of expected, on a small expectation', () => {
    // 35% of 20 is 7 yards; a single catch would clear that, so the floor governs.
    expect(hotColdStatus(10, 20 + MARGIN_YARDS - 1, 20)).toBe('normal');
    expect(hotColdStatus(10, 20 + MARGIN_YARDS, 20)).toBe('hot');
  });

  it('needs the share of expected, not just the floor, on a big expectation', () => {
    const expected = 200;
    const band = MARGIN_SHARE * expected; // 70 yards, well above the 25-yard floor
    expect(hotColdStatus(30, expected + band - 1, expected)).toBe('normal');
    expect(hotColdStatus(30, expected + band, expected)).toBe('hot');
  });

  it('asks more volume of cold than of hot', () => {
    expect(COLD_MIN_TOUCHES).toBeGreaterThan(HOT_MIN_TOUCHES);
    const expected = 60;
    const miss = expected - (MARGIN_SHARE * expected + 10);
    expect(hotColdStatus(HOT_MIN_TOUCHES, miss, expected)).toBe('normal');
    expect(hotColdStatus(COLD_MIN_TOUCHES, miss, expected)).toBe('cold');
    // And one touch is never enough to read hot, however many yards it went for.
    expect(hotColdStatus(1, 400, expected)).toBe('normal');
  });
});

describe('hotCold', () => {
  const season = {
    '1': seasonLine({ position: 'QB', games: 10, passAttempts: 300, passingYards: 2500, carries: 20, rushingYards: 100 }),
    '2': seasonLine({ position: 'WR', games: 10, targets: 80, receptions: 50, receivingYards: 600 }),
  };

  it('prorates by the elapsed share and sorts the biggest overperformance first', () => {
    // Half a game in, the QB's 2600 scrimmage yards over 10 games expects 130.
    const rows = hotCold(
      [
        gameLine({ id: '1', passAttempts: 20, passingYards: 300, rushingYards: 20, carries: 3 }),
        gameLine({ id: '2', targets: 8, receptions: 4, receivingYards: 20 }),
      ],
      season,
      0.5,
    );
    expect(rows.map((r) => r.id)).toEqual(['1', '2']);
    expect(rows[0].expected).toBeCloseTo(130, 6);
    expect(rows[0].yards).toBe(320);
    expect(rows[0].delta).toBeCloseTo(190, 6);
    expect(rows[0].status).toBe('hot');
    // The receiver expects 30 at half time and has 20: inside the 25-yard floor.
    expect(rows[1].expected).toBeCloseTo(30, 6);
    expect(rows[1].status).toBe('normal');
  });

  it('credits a quarterback who runs with both halves of the line', () => {
    const [row] = hotCold([gameLine({ id: '1', passAttempts: 10, passingYards: 90, carries: 4, rushingYards: 35, rushingTds: 1, passingTds: 1 })], season, 0.5);
    expect(row.yards).toBe(125);
    expect(row.touches).toBe(14);
    expect(row.tds).toBe(2);
    expect(row.perTouch).toBeCloseTo(125 / 14, 6);
  });

  it('labels nothing before the game-share floor, but still shows the season figures', () => {
    const [row] = hotCold([gameLine({ id: '2', targets: 10, receptions: 8, receivingYards: 150 })], season, GAME_SHARE_FLOOR - 0.01);
    expect(row.status).toBe('too_early');
    expect(row.expected).toBeNull();
    expect(row.delta).toBeNull();
    expect(row.seasonPerGame).toBeCloseTo(60, 6);
    expect(row.perTouchSeason).toBeCloseTo(600 / 80, 6);
  });

  it('keeps a player with no season line, unlabelled, rather than dropping them', () => {
    const [row] = hotCold([gameLine({ id: '99', carries: 12, rushingYards: 80 })], season, 0.6);
    expect(row.status).toBe('no_data');
    expect(row.expected).toBeNull();
    expect(row.seasonPerGame).toBeNull();
    expect(row.yards).toBe(80);
    // A season line with no games is as useless as none at all.
    const [zero] = hotCold([gameLine({ id: '3', carries: 12, rushingYards: 80 })], { '3': seasonLine({ games: 0 }) }, 0.6);
    expect(zero.status).toBe('no_data');
  });

  it('drops players who neither touched the ball nor gained a yard', () => {
    expect(hotCold([gameLine({ id: '1' })], season, 0.6)).toHaveLength(0);
    // A lost-yardage carry is still a line worth showing.
    expect(hotCold([gameLine({ id: '1', carries: 1, rushingYards: -3 })], season, 0.6)).toHaveLength(1);
  });
});

describe('gameLinesFromBox', () => {
  const box = (categories: BoxTeam['categories']): BoxTeam => ({ teamId: '12', abbr: 'KC', categories });

  it('merges the passing, rushing and receiving categories into one line per player', () => {
    const lines = gameLinesFromBox(
      box([
        { name: 'passing', label: 'Passing', columns: ['C/ATT', 'YDS', 'AVG', 'TD', 'INT', 'SACKS', 'QBR', 'RTG'], rows: [{ id: '7', name: 'A QB', stats: ['21/31', '331', '10.7', '3', '1', '5-30', '78.6', '121.8'] }], totals: null },
        { name: 'rushing', label: 'Rushing', columns: ['CAR', 'YDS', 'AVG', 'TD', 'LONG'], rows: [{ id: '7', name: 'A QB', stats: ['4', '22', '5.5', '1', '9'] }, { id: '8', name: 'A back', stats: ['10', '46', '4.6', '0', '6'] }], totals: null },
        { name: 'receiving', label: 'Receiving', columns: ['REC', 'YDS', 'AVG', 'TD', 'LONG', 'TGTS'], rows: [{ id: '9', name: 'A receiver', stats: ['11', '200', '18.2', '2', '50', '14'] }], totals: null },
      ]),
    );
    const byId = Object.fromEntries(lines.map((l) => [l.id, l]));
    expect(Object.keys(byId).sort()).toEqual(['7', '8', '9']);
    expect(byId['7']).toMatchObject({ completions: 21, passAttempts: 31, passingYards: 331, passingTds: 3, carries: 4, rushingYards: 22, rushingTds: 1 });
    expect(byId['9']).toMatchObject({ receptions: 11, targets: 14, receivingYards: 200, receivingTds: 2 });
    expect(touches(byId['7'])).toBe(35);
    expect(scrimmageYards(byId['7'])).toBe(353);
  });

  it('reads columns by label, so a reordered feed still parses', () => {
    const [line] = gameLinesFromBox(
      box([{ name: 'rushing', label: 'Rushing', columns: ['YDS', 'TD', 'CAR', 'LONG'], rows: [{ id: '8', name: 'A back', stats: ['46', '2', '10', '6'] }], totals: null }]),
    );
    expect(line).toMatchObject({ carries: 10, rushingYards: 46, rushingTds: 2 });
  });

  it('survives the blanks and separators ESPN actually writes', () => {
    const [line] = gameLinesFromBox(
      box([
        { name: 'passing', label: 'Passing', columns: ['C/ATT', 'YDS', 'TD'], rows: [{ id: '7', name: 'A QB', stats: ['--', '1,003', '--'] }], totals: null },
      ]),
    );
    expect(line).toMatchObject({ completions: 0, passAttempts: 0, passingYards: 1003, passingTds: 0 });
  });

  it('ignores the categories #307 does not ask about', () => {
    expect(
      gameLinesFromBox(
        box([
          { name: 'defensive', label: 'Defense', columns: ['TOT', 'SACKS'], rows: [{ id: '50', name: 'A linebacker', stats: ['9', '1'] }], totals: null },
          { name: 'kicking', label: 'Kicking', columns: ['FG', 'PTS'], rows: [{ id: '51', name: 'A kicker', stats: ['2/2', '11'] }], totals: null },
        ]),
      ),
    ).toEqual([]);
  });
});

describe('seasonLinesFromExport', () => {
  const raw = JSON.parse(
    fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'live_season_lines.json'), 'utf-8'),
  ) as { player_count: number; players: Record<string, unknown[]> };

  it('reads the committed live_season_lines.json, keyed by ESPN athlete id', () => {
    const lines = seasonLinesFromExport(raw);
    expect(Object.keys(lines)).toHaveLength(raw.player_count);
    const firstId = String(raw.players.espn_athlete_id[0]);
    const line = lines[firstId];
    expect(line.name).toBe(String(raw.players.name[0]));
    expect(line.games).toBe(Number(raw.players.games[0]));
    expect(line.passingYards).toBe(Number(raw.players.passing_yards[0]));
    expect(line.targets).toBe(Number(raw.players.targets[0]));
    // Every exported player has a per-game denominator and some touches.
    for (const l of Object.values(lines)) {
      expect(l.games).toBeGreaterThan(0);
      expect(touches(l)).toBeGreaterThan(0);
    }
  });

  it('gives an empty map, not a throw, on a file it cannot use', () => {
    expect(seasonLinesFromExport(null)).toEqual({});
    expect(seasonLinesFromExport({})).toEqual({});
    expect(seasonLinesFromExport({ players: { espn_athlete_id: ['1'] } })).toEqual({});
  });

  it('is not filtered by team, because the two sides use different team codes', () => {
    // The export carries nflverse codes (LA, WAS); the box score carries ESPN's (LAR,
    // WSH). Filtering on either would drop real players, so the id is the only key.
    const lines = seasonLinesFromExport(raw);
    const codes = new Set(Object.values(lines).map((l) => l.team));
    expect(codes.size).toBeGreaterThan(20);
    expect(codes.has('LAR') && codes.has('WSH')).toBe(false);
  });

  it('carries the GSIS id, so a live box-score name can open the player panel (front-office#285)', () => {
    const lines = seasonLinesFromExport(raw);
    const firstId = String(raw.players.espn_athlete_id[0]);
    expect(lines[firstId].gsisId).toBe(String(raw.players.gsis_id[0]));
    // Without the column the field is simply absent.
    const { gsis_id: _drop, ...noGsis } = raw.players;
    const plain = seasonLinesFromExport({ players: noGsis });
    expect(plain[firstId].gsisId).toBeUndefined();
  });
});

describe('the thresholds', () => {
  it('are stated once each, in the module the tab reads them from', () => {
    const src = fs.readFileSync(path.join(process.cwd(), 'lib', 'live', 'hotCold.ts'), 'utf-8');
    for (const name of ['HOT_MIN_TOUCHES', 'COLD_MIN_TOUCHES', 'MARGIN_YARDS', 'MARGIN_SHARE', 'GAME_SHARE_FLOOR']) {
      expect(src.match(new RegExp(`^export const ${name} =`, 'gm'))).toHaveLength(1);
    }
    // The tab must read them, never re-type them: a second copy is how the sibling
    // repo's home-court advantage silently drifted (see CLAUDE.md).
    const tab = fs.readFileSync(path.join(process.cwd(), 'components', 'live', 'GameDetail.tsx'), 'utf-8');
    for (const name of ['HOT_MIN_TOUCHES', 'COLD_MIN_TOUCHES', 'MARGIN_YARDS', 'MARGIN_SHARE', 'GAME_SHARE_FLOOR']) {
      expect(tab).toContain(name);
      expect(tab.match(new RegExp(`const ${name}\\s*=`))).toBeNull();
    }
    expect(MARGIN_SHARE).toBeGreaterThan(0);
    expect(MARGIN_SHARE).toBeLessThan(1);
    expect(GAME_SHARE_FLOOR).toBeGreaterThan(0);
    expect(GAME_SHARE_FLOOR).toBeLessThan(1);
    expect(MARGIN_YARDS).toBeGreaterThan(0);
  });
});
