/**
 * The Hot & cold tab in the live game detail (NFL_analytics#307 phase 2): that it is
 * the sixth tab, that it grades the real KC @ LAR box score against season lines, that
 * it says so rather than failing when either input is missing, and that the note states
 * the denominator and the thresholds it actually uses.
 */
import { describe, expect, it, afterEach, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import fixture from '../fixtures/live/espn_summary_kc_la_final.json';
import seasonFile from '../../public/data/live_season_lines.json';
import { DETAIL_TABS, GameDetail } from '@/components/live/GameDetail';
import { adaptBox, type LiveGame } from '@/lib/live/espnAdapter';
import { COLD_MIN_TOUCHES, HOT_MIN_TOUCHES, MARGIN_YARDS, gameLinesFromBox, seasonLinesFromExport, type SeasonLine } from '@/lib/live/hotCold';

const live: LiveGame = {
  eventId: '401873096', startTime: '2026-12-06T18:00Z', state: 'post', statusName: 'STATUS_FINAL', detail: 'Final',
  period: 4, clockSec: 0, displayClock: '0:00', inBreak: false,
  home: { espnId: '14', abbr: 'LAR', score: 10 }, away: { espnId: '12', abbr: 'KC', score: 17 },
  situation: null, lastPlay: null,
};

/** The real box score's own players, given season lines built from the shipped export. */
const SEASON = seasonLinesFromExport(seasonFile);

afterEach(() => vi.unstubAllGlobals());

async function open(seasonLines: Readonly<Record<string, SeasonLine>> | null) {
  vi.stubGlobal('fetch', vi.fn(async () => ({ ok: true, status: 200, json: async () => fixture })));
  const view = render(
    <GameDetail gameId="g" live={live} homeAbbr="LA" awayAbbr="KC" margin={4.2} sigma={12.6} seasonLines={seasonLines} />,
  );
  await waitFor(() => expect(screen.getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));
  fireEvent.click(screen.getByRole('tab', { name: 'Hot & cold' }));
  return view;
}

describe('Hot & cold tab', () => {
  it('is the sixth tab, after key moments', () => {
    expect(DETAIL_TABS.map((t) => t.id)).toEqual(['flow', 'box', 'team', 'drives', 'moments', 'hotcold']);
    expect(DETAIL_TABS[5]).toEqual({ id: 'hotcold', label: 'Hot & cold' });
  });

  it('shows a table per team, under this site’s team codes, with a row per ball carrier', async () => {
    await open(SEASON);
    // abbrById maps the ESPN team ids to the codes the rest of the page uses.
    const kc = screen.getByTestId('hotcold-KC');
    const la = screen.getByTestId('hotcold-LA');
    const box = adaptBox(fixture.boxscore)!;
    for (const [testid, espnId] of [[kc, '12'], [la, '14']] as const) {
      const team = box.teams.find((t) => t.teamId === espnId)!;
      const expected = gameLinesFromBox(team).filter((l) => l.passAttempts + l.carries + l.targets > 0).length;
      expect(testid.querySelectorAll('tbody tr')).toHaveLength(expected);
    }
    // Every row names the player and gives a yardage figure.
    for (const tr of kc.querySelectorAll('tbody tr')) {
      expect((tr.querySelector('td')?.textContent ?? '').length).toBeGreaterThan(2);
      expect(tr.querySelectorAll('td')).toHaveLength(9);
    }
  });

  it('grades the quarterbacks against their season lines, and labels the outliers', async () => {
    await open(SEASON);
    const kc = screen.getByTestId('hotcold-KC');
    const rows = [...kc.querySelectorAll('tbody tr')];
    const labelled = rows.filter((r) => /Hot|Cold/.test(r.querySelector('td')?.textContent ?? ''));
    // A finished game is a full game's worth of expectation, so some player on one of
    // these two teams was more than max(25, 35%) yards off their own average.
    expect(labelled.length + [...screen.getByTestId('hotcold-LA').querySelectorAll('tbody tr')].filter((r) => /Hot|Cold/.test(r.querySelector('td')?.textContent ?? '')).length).toBeGreaterThan(0);
    // Expected and Diff are filled in for anyone with a season line.
    const graded = rows.filter((r) => !/no season line/.test(r.querySelector('td')?.textContent ?? ''));
    expect(graded.length).toBeGreaterThan(0);
    for (const r of graded) {
      const cells = [...r.querySelectorAll('td')].map((c) => c.textContent ?? '');
      expect(cells[4]).toMatch(/^-?\d+\.\d$/); // Exp.
      expect(cells[5]).toMatch(/^[+-]?\d+\.\d$/); // Diff
    }
  });

  it('marks a player with no season line instead of dropping or grading them', async () => {
    // One real player, kept out of the season map: the row stays, unlabelled.
    const box = adaptBox(fixture.boxscore)!;
    const kcLines = gameLinesFromBox(box.teams.find((t) => t.teamId === '12')!);
    const dropped = kcLines.find((l) => SEASON[l.id])!;
    const thinned = { ...SEASON };
    delete thinned[dropped.id];
    await open(thinned);
    const row = [...screen.getByTestId('hotcold-KC').querySelectorAll('tbody tr')].find((r) => (r.textContent ?? '').includes(dropped.name))!;
    expect(row).toBeTruthy();
    expect(within(row as HTMLElement).getByText('no season line')).toBeTruthy();
    expect([...row.querySelectorAll('td')][4].textContent).toBe('–');
  });

  it('says so, rather than grading against nothing, when the season file is missing', async () => {
    await open(null);
    expect(screen.getByText(/Season lines not available right now/)).toBeTruthy();
    expect(screen.queryByTestId('hotcold-KC')).toBeNull();
  });

  it('states the denominator and the thresholds in the note', async () => {
    await open(SEASON);
    const note = screen.getByText(/Expected yards are the player/);
    expect(note.textContent).toMatch(/share of a full game played so far/);
    expect(note.textContent).toMatch(/no snaps or minutes/);
    expect(note.textContent).toContain(`${HOT_MIN_TOUCHES}+ touches`);
    expect(note.textContent).toContain(`${COLD_MIN_TOUCHES}+ touches`);
    expect(note.textContent).toContain(`${MARGIN_YARDS} yards`);
    // A finished game is the whole game.
    expect(note.textContent).toMatch(/100% complete/);
    expect(note.textContent).toMatch(/so they can include this game/);
  });
});
