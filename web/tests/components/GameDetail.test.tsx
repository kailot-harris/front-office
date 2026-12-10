/**
 * GameDetail with and without the situation-aware model: the whole-game curve
 * and the Key moments tab (kind labels, defensive plays). The play-by-play is the
 * real KC @ LAR final; the model is the shipped export.
 */
import { afterEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import fixture from '../fixtures/live/espn_summary_kc_la_final.json';
import shipped from '../../public/data/live_wp_model.json';
import { DrivesTab, GameDetail, KIND_LABEL, formatSwing } from '@/components/live/GameDetail';
import type { LiveDrive, LiveGame, LivePlay } from '@/lib/live/espnAdapter';
import { adaptSummary } from '@/lib/live/espnAdapter';
import { driveHeat } from '@/lib/live/driveHeat';
import { liveHomeWp } from '@/components/fo-shared/live/wp/nflLiveWp';
import { playHomeWps } from '@/lib/live/playWp';
import { parseLiveWpModel, type LiveWpModel } from '@/components/fo-shared/live/wp/nflSituationWp';
import { PLAY_KINDS } from '@/lib/live/keyMoments';

const parsed = parseLiveWpModel(shipped);
if (!parsed.ok) throw new Error(parsed.error);
const MODEL: LiveWpModel = parsed.model;

const live: LiveGame = {
  eventId: '401873096', startTime: '2026-12-06T18:00Z', state: 'post', statusName: 'STATUS_FINAL', detail: 'Final', period: 4, clockSec: 0,
  displayClock: '0:00', inBreak: false, home: { espnId: '14', abbr: 'LAR', score: 10 }, away: { espnId: '12', abbr: 'KC', score: 17 }, situation: null, lastPlay: null,
};

afterEach(() => vi.unstubAllGlobals());

async function open(wpModel: LiveWpModel | null | undefined) {
  vi.stubGlobal('fetch', vi.fn(async () => ({ ok: true, status: 200, json: async () => fixture })));
  const view = render(<GameDetail gameId="g" live={live} homeAbbr="LA" awayAbbr="KC" margin={4.2} sigma={12.6} situationModel={wpModel != null} wpModel={wpModel} />);
  await waitFor(() => expect(screen.getByTestId('recent-plays').querySelectorAll('li').length).toBeGreaterThan(0));
  return view;
}
const curvePath = () => screen.getByRole('img', { name: /win probability over the whole game/ }).querySelector('path')!.getAttribute('d');

describe('GameDetail whole-game curve and key moments', () => {
  it('has a label for every swing kind', () => {
    for (const k of PLAY_KINDS) expect(KIND_LABEL[k]).toBeTruthy();
  });

  it('without the model: score-and-clock curve, scoring swings with kind labels, no defensive plays', async () => {
    const view = await open(undefined);
    const plain = curvePath();
    expect(screen.queryByTestId('flow-curve-note')).toBeNull();
    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    const items = screen.getByTestId('key-swings').querySelectorAll('li');
    expect(items.length).toBeGreaterThan(0);
    for (const li of items) expect(within(li as HTMLElement).getByTestId('swing-kind').textContent).toBeTruthy();
    expect(screen.queryByTestId('key-defensive')).toBeNull();
    expect(screen.queryByText('Defensive plays')).toBeNull();
    expect(screen.getByTestId('moments-note').textContent).toMatch(/score and the time left only/);
    view.unmount();

    // A not-shipped model changes nothing.
    const notShipped = parseLiveWpModel({ ...shipped, status: 'not_shipped' });
    if (!notShipped.ok) throw new Error(notShipped.error);
    await open(notShipped.model);
    expect(curvePath()).toBe(plain);
  });

  it('with the shipped model: situation-aware curve and note, every-play swings with labels, and a defensive plays row', async () => {
    const plainView = await open(null);
    const plain = curvePath();
    plainView.unmount();

    await open(MODEL);
    expect(curvePath()).not.toBe(plain);
    expect(screen.getByTestId('flow-curve-note').textContent).toMatch(/down, distance, field position and possession at each snap/);
    fireEvent.click(screen.getByRole('tab', { name: 'Key moments' }));
    const swings = [...screen.getByTestId('key-swings').querySelectorAll('li')];
    expect(swings).toHaveLength(5);
    const kinds = swings.map((li) => li.getAttribute('data-kind'));
    expect(kinds.some((k) => !['td_pass', 'td_run', 'field_goal'].includes(k!))).toBe(true);
    for (const li of swings) expect(within(li as HTMLElement).getByTestId('swing-kind').textContent).toBe(KIND_LABEL[li.getAttribute('data-kind') as keyof typeof KIND_LABEL]);
    expect(screen.getByText('Defensive plays')).toBeInTheDocument();
    const defensive = [...screen.getByTestId('key-defensive').querySelectorAll('li')];
    expect(defensive.length).toBeGreaterThan(0);
    const pick = defensive.find((li) => li.getAttribute('data-kind') === 'interception')!;
    expect(pick.textContent).toMatch(/^Interception LA \+\d+\.\d% win probability/);
    expect(defensive.some((li) => li.getAttribute('data-kind') === 'sack' && /KC \+\d/.test(li.textContent ?? ''))).toBe(true);
    expect(screen.getByTestId('moments-note').textContent).toMatch(/down, distance, field position and possession at each snap/);
  });
});

const HOME = 'h';
const AWAY = 'a';
function drive(id: string, teamId: string, extra: Partial<LiveDrive> = {}): LiveDrive {
  return { id, teamId, abbr: teamId === HOME ? 'HOM' : 'AWY', period: 1, startClock: '15:00', startText: 'AWY 25', endText: '', plays: 3, yards: 20, time: '2:00', result: 'Punt', isScore: false, inProgress: false, ...extra };
}
function play(seq: number, driveId: string, period: number, clockSec: number): LivePlay {
  return { seq, order: seq, period, clockSec, homeScore: 0, awayScore: 0, text: '', scoring: false, type: 'Rush', teamId: null, driveId, downDistance: null, ballOn: null, yards: null, turnover: false, penalty: false };
}
const drives = [drive('d1', AWAY), drive('d2', HOME, { result: 'Touchdown', isScore: true }), drive('d3', AWAY, { inProgress: true, result: '' }), drive('ghost', HOME)];
const plays = [play(1, 'd1', 1, 900), play(2, 'd1', 1, 780), play(3, 'd2', 1, 600), play(4, 'd2', 1, 300), play(5, 'd3', 2, 850)];
const wps = [0.58, 0.5, 0.55, 0.7, 0.65]; // kickoff 0.6: d1 away +10, d2 home +20, d3 away +5 (so far)

const rows = () => Array.from(screen.getByTestId('drives').querySelectorAll('tbody tr'));

describe('GameDetail Drives tab: drive heat', () => {
  it('formats swings as whole signed percentages', () => {
    expect(formatSwing(0.123)).toBe('+12%');
    expect(formatSwing(-0.05)).toBe('-5%');
    expect(formatSwing(0)).toBe('0%');
  });

  it('adds a WP +/- column, offense-signed, latest drive first, with no number for a drive whose plays are missing', () => {
    render(<DrivesTab drives={drives} plays={plays} homeId={HOME} awayId={AWAY} homeWps={wps} kickoffHomeWp={0.6} />);
    expect(within(screen.getByTestId('drives')).getByText('WP +/-')).toBeInTheDocument();
    expect(screen.getAllByTestId('drive-swing').map((c) => c.textContent)).toEqual(['–', '+5%', '+20%', '+10%']);
  });

  it('tints rows green for gains, deeper for bigger swings, and leaves a missing-plays row neutral', () => {
    render(<DrivesTab drives={drives} plays={plays} homeId={HOME} awayId={AWAY} homeWps={wps} kickoffHomeWp={0.6} />);
    const [ghost, d3, d2, d1] = rows() as HTMLElement[];
    expect(ghost.style.backgroundColor).toBe('');
    expect(ghost.getAttribute('data-swing')).toBe('');
    expect(d2.style.backgroundColor).toMatch(/52.*211.*153/);
    const alpha = (el: HTMLElement) => Number(el.style.backgroundColor.match(/[\d.]+\)$/)?.[0].replace(')', '') ?? 'NaN');
    expect(alpha(d2)).toBeGreaterThan(alpha(d1));
    expect(alpha(d1)).toBeGreaterThan(alpha(d3));
  });

  it('tints a lost drive red', () => {
    render(<DrivesTab drives={[drive('x', HOME)]} plays={[play(1, 'x', 1, 900)]} homeId={HOME} awayId={AWAY} homeWps={[0.4]} kickoffHomeWp={0.5} />);
    expect((rows()[0] as HTMLElement).style.backgroundColor).toMatch(/251.*113.*133/);
    expect(screen.getByTestId('drive-swing').textContent).toBe('-10%');
  });

  it('draws a per-team heat strip, away then home, with tooltips, a legend and a footnote, and marks the in-progress drive', () => {
    render(<DrivesTab drives={drives} plays={plays} homeId={HOME} awayId={AWAY} homeWps={wps} kickoffHomeWp={0.6} />);
    const strip = screen.getByTestId('drive-heat-strip');
    const away = within(strip).getByTestId('drive-heat-AWY');
    const home = within(strip).getByTestId('drive-heat-HOM');
    expect(away.compareDocumentPosition(home) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(away.querySelectorAll('rect').length).toBe(2);
    expect(home.querySelectorAll('rect').length).toBe(1); // the missing-plays drive has no bar
    const td = home.querySelector('rect')!;
    expect(td.querySelector('title')!.textContent).toBe('HOM Touchdown, Q1 10:00 to Q1 5:00: WP +20%');
    const live = away.querySelector('rect[data-in-progress]')!;
    expect(live.getAttribute('data-drive')).toBe('d3');
    expect(live.getAttribute('stroke-dasharray')).toBe('2 2');
    expect(live.querySelector('title')!.textContent).toContain('In progress, Q2 14:10');
    expect(screen.getByTestId('drive-heat-legend').textContent).toBe('-20%0+20%');
    expect(screen.getByTestId('drive-heat-note').textContent).toMatch(/green gained, red lost/);
    expect(screen.getByTestId('drive-heat-note').textContent).toMatch(/score and the time left only/);
  });

  it('without a WP series shows the plain table and no strip', () => {
    render(<DrivesTab drives={drives} plays={plays} homeId={HOME} awayId={AWAY} kickoffHomeWp={0.6} />);
    expect(rows().length).toBe(4);
    expect(screen.queryByTestId('drive-heat-strip')).toBeNull();
    expect(screen.getAllByTestId('drive-swing').every((c) => c.textContent === '–')).toBe(true);
  });

  describe('inside GameDetail with a real summary', () => {
    afterEach(() => vi.unstubAllGlobals());

    it('falls back to the score-and-clock series and colors every drive found in the play list', async () => {
      vi.stubGlobal('fetch', vi.fn(async () => ({ ok: true, status: 200, json: async () => fixture })));
      const s = adaptSummary(fixture);
      if (!s.ok) throw new Error('fixture failed');
      const live: LiveGame = {
        eventId: '401873096', startTime: '2026-12-06T18:00Z', state: 'post', statusName: 'STATUS_FINAL', detail: 'Final', period: 4, clockSec: 0, displayClock: '0:00', inBreak: false,
        home: { espnId: '14', abbr: 'LAR', score: 10 }, away: { espnId: '12', abbr: 'KC', score: 17 }, situation: null, lastPlay: null,
      };
      render(<GameDetail gameId="g" live={live} homeAbbr="LA" awayAbbr="KC" margin={4.2} sigma={12.6} />);
      fireEvent.click(screen.getByRole('tab', { name: 'Drives' }));
      await waitFor(() => expect(rows().length).toBe(18));
      const withPlays = new Set(s.plays.map((p) => p.driveId));
      const expected = s.drives.filter((d) => withPlays.has(d.id)).length;
      expect(expected).toBeGreaterThan(0);
      expect(rows().filter((r) => r.getAttribute('data-swing') !== '').length).toBe(expected);
      const strip = screen.getByTestId('drive-heat-strip');
      expect(within(strip).getByTestId('drive-heat-KC').compareDocumentPosition(within(strip).getByTestId('drive-heat-LAR')) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
      expect(strip.querySelectorAll('rect[data-drive]').length).toBe(expected);
    });

    it('with the shipped model uses the situation-aware series, the same one as the Game flow curve', async () => {
      await open(MODEL);
      fireEvent.click(screen.getByRole('tab', { name: 'Drives' }));
      await waitFor(() => expect(rows().length).toBe(18));
      expect(screen.getByTestId('drive-heat-note').textContent).toMatch(/down, distance, field position and possession at each snap/);
      const s = adaptSummary(fixture);
      if (!s.ok) throw new Error('fixture failed');
      const series = playHomeWps(s.plays, {
        homeId: '14', awayId: '12', homeAbbr: 'LAR', awayAbbr: 'KC', margin: 4.2, sigma: 12.6, model: MODEL, current: null,
      });
      const heat = driveHeat(s.drives, s.plays, series, '14', liveHomeWp({ state: 'pre', lead: 0, period: 1, clockSec: 0, margin: 4.2, sigma: 12.6 }));
      // The table lists the newest drive first.
      const shown = rows().map((r) => r.getAttribute('data-swing'));
      const want = [...heat.drives].reverse().map((h) => (h.swing == null ? '' : h.swing));
      expect(shown.length).toBe(want.length);
      shown.forEach((v, i) => (want[i] === '' ? expect(v).toBe('') : expect(Number(v)).toBeCloseTo(want[i] as number, 9)));
      // and it is not the score-and-clock series
      expect(heat.drives.some((h) => h.swing != null && Math.abs(h.swing) > 0)).toBe(true);
    });
  });
});
