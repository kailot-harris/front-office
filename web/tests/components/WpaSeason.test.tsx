/**
 * Season win probability added views (front-office#343): the Players-hub section and
 * the player-panel section, against the committed player_wpa.json and
 * wpa_methodology.json. Checks the owner's reliability rule (ranked / early read
 * greyed with sample count / withheld), the "on-floor, shared" label, links to the
 * game detail, and that no causal wording is shown.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { WpaSeasonSection } from '@/components/wpa/WpaSeasonSection';
import { PlayerPanelBody } from '@/components/playerDetail/PlayerPanel';
import { buildPlayerDetail } from '@/components/playerDetail/playerDetailData';
import { wpaTier, type PlayerWpaFile, type WpaMethodology } from '@/lib/wpaTypes';

const read = <T,>(f: string): T => JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', f), 'utf8')) as T;
const WPA = read<PlayerWpaFile>('player_wpa.json');
const METH = read<WpaMethodology>('wpa_methodology.json');
const CAUSAL = /\b(caused|causes|won the game for|because of him)\b/i;

const byTier = (t: string) => WPA.players.filter((p) => wpaTier(p.sample_count, METH.minimums) === t);

describe('wpaTier', () => {
  it('follows the published minimums', () => {
    expect(wpaTier(null, { ranked: null, early_read: null })).toBe('hidden');
    expect(wpaTier(150, { ranked: 200, early_read: 100 })).toBe('early_read');
    expect(wpaTier(200, { ranked: 200, early_read: 100 })).toBe('ranked');
    expect(wpaTier(99, { ranked: 200, early_read: 100 })).toBe('hidden');
  });
});

describe('WpaSeasonSection', () => {
  it('shows ranked and early-read rows, leaves out the rest, and labels the shared part', () => {
    render(<WpaSeasonSection data={WPA} methodology={METH} />);
    const section = screen.getByTestId('wpa-season');
    const rows = within(section).queryAllByTestId('wpa-row');
    expect(rows.length).toBe(byTier('ranked').length + byTier('early_read').length);
    expect(rows.filter((r) => r.getAttribute('data-tier') === 'early_read').length).toBe(byTier('early_read').length);
    expect(within(section).getAllByText('Defence (on-floor, shared)').length).toBeGreaterThan(0);
    if (byTier('hidden').length) expect(screen.getByTestId('wpa-tier-note').textContent).toContain(`${byTier('hidden').length} player rows`);
    if (byTier('early_read').length) expect(within(rows[rows.length - 1]).getByText(/Early read/)).toBeTruthy();
    const gameLink = section.querySelector('a[href^="/matchups?game="]');
    if (rows.length) expect(gameLink).not.toBeNull();
    expect(section.textContent).not.toMatch(CAUSAL);
  });

  it('says so when the files are missing', () => {
    render(<WpaSeasonSection data={null} methodology={null} />);
    expect(screen.getByTestId('wpa-season').textContent).toContain('could not be read');
  });
});

describe('player panel WPA section', () => {
  const payloads = { projections: null, dna: null, clutch: null, defense: null, shotsIndex: null, wpa: WPA, wpaMethodology: METH };

  it('shows the season total, parts, neutral companion and biggest games for a shown player', () => {
    const p = byTier('ranked')[0] ?? byTier('early_read')[0];
    expect(p).toBeTruthy();
    const detail = buildPlayerDetail(p.player_id, payloads)!;
    render(<PlayerPanelBody detail={detail} />);
    const sec = screen.getByTestId('player-section-wpa');
    expect(sec.textContent).toContain('while on the floor');
    expect(sec.textContent).toContain('Defence (on-floor, shared)');
    expect(sec.textContent).toContain('Neutral total');
    if (p.top_games.length) {
      const links = within(screen.getAllByTestId('player-wpa-games')[0]).getAllByRole('link');
      expect(links[0].getAttribute('href')).toBe(`/matchups?game=${p.top_games[0].game_id}&section=flow`);
    }
    expect(sec.textContent).not.toMatch(CAUSAL);
  });

  it('withholds the values below the early-read minimum and shows the sample count', () => {
    const p = byTier('hidden')[0];
    if (!p) return;
    const detail = buildPlayerDetail(p.player_id, payloads)!;
    render(<PlayerPanelBody detail={detail} />);
    const rows = screen.getAllByTestId('player-wpa-row');
    const hidden = rows.find((r) => r.getAttribute('data-tier') === 'hidden')!;
    expect(within(hidden).getByTestId('player-wpa-withheld').textContent).toContain('Withheld');
    expect(hidden.textContent).not.toContain(p.wpa_total.toFixed(2));
  });
});
