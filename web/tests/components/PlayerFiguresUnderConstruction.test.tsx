// @vitest-environment jsdom
// The published clutch file and the per-player spray chart / strike zone files hold numbers
// drawn by a random generator that has since been removed from the R code. No page shows or
// downloads them until they are rebuilt. The spatial charts page drew on two days of April
// 2024 filed as the 2026 season, so it is off too; each surface says it is under construction.
import { readFileSync } from 'node:fs';
import path from 'node:path';
import React, { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { renderToStaticMarkup } from 'react-dom/server';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import ClutchPage, { metadata as clutchMetadata } from '@/app/clutch/page';
import SpatialPage, { metadata as spatialMetadata } from '@/app/spatial/page';
import PlayersPage, { metadata as playersMetadata } from '@/app/players/page';
import MethodologyHubPage from '@/app/methodology/page';
import { PlayersClient } from '@/components/PlayersClient';
import { PlayerDetailPanel } from '@/components/playerDetail/PlayerPanel';
import { clearPlayerPayloadCache } from '@/components/playerDetail/playerDetailData';
import type { ClutchCatalog } from '@/lib/clutchTypes';
import type { PlayerProjection } from '@/lib/types';

vi.mock('next/navigation', () => ({
  usePathname: () => '/players/',
  useRouter: () => ({ push() {}, replace() {}, back() {} }),
  useSearchParams: () => new URLSearchParams(),
}));

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;
(globalThis as { ResizeObserver?: unknown }).ResizeObserver ??= class {
  observe() {}
  unobserve() {}
  disconnect() {}
};

const NOTICE = 'data-testid="player-figures-under-construction"';
const GENERATED = /clutch_leverage_metrics|spatial_index|\/spatial\//;
const dataDir = path.join(process.cwd(), 'public', 'data');
const read = <T,>(f: string) => JSON.parse(readFileSync(path.join(dataDir, f), 'utf8')) as T;
const projections = read<PlayerProjection[]>('projections_season_players.json');
const clutch = read<ClutchCatalog>('clutch_leverage_metrics.json');
const clutchIds = new Set(clutch.profiles.map((p) => p.playerId));
const pick = (type: 'Batter' | 'Pitcher') =>
  projections.find((p) => p.player_type === type && clutchIds.has(p.player_id))!;

const text = (html: string) => {
  const d = document.createElement('div');
  d.innerHTML = html;
  return d.textContent ?? '';
};

describe('generated clutch and spray chart figures are off the site', () => {
  let host: HTMLDivElement;
  let root: Root;
  let fetched: string[];

  beforeEach(() => {
    fetched = [];
    // Serves the real published files, so a section that still reads them would render.
    vi.stubGlobal('fetch', async (url: string) => {
      fetched.push(String(url));
      const file = String(url).split('/data/')[1];
      try {
        return new Response(readFileSync(path.join(dataDir, file), 'utf8'));
      } catch {
        return new Response('null', { status: 404 });
      }
    });
    clearPlayerPayloadCache();
    host = document.createElement('div');
    document.body.appendChild(host);
    root = createRoot(host);
  });

  afterEach(() => {
    act(() => root.unmount());
    document.body.innerHTML = '';
    vi.unstubAllGlobals();
  });

  it('clutch page: the note, and no player or figure', () => {
    const html = renderToStaticMarkup(<ClutchPage />);
    expect(html).toContain(NOTICE);
    expect(text(html)).not.toMatch(/\d/);
    for (const p of clutch.profiles.slice(0, 20)) expect(html).not.toContain(p.playerName);
    expect(JSON.stringify(clutchMetadata)).toMatch(/under construction/i);
  });

  it('spatial page: the note, and no figure from the two-day 2024 sample', () => {
    const html = renderToStaticMarkup(<SpatialPage />);
    expect(html).toContain(NOTICE);
    expect(text(html)).toMatch(/two days of April 2024, not the 2026 season/);
    expect(text(html).replace(/2024|2026/g, '')).not.toMatch(/\d/);
    expect(html).not.toContain('<svg');
    expect(JSON.stringify(spatialMetadata)).toMatch(/under construction/i);
  });

  it.each(['Batter', 'Pitcher'] as const)('player panel (%s): the note, no clutch or map section, no fetch', async (type) => {
    const player = pick(type);
    await act(async () => {
      root.render(<PlayerDetailPanel playerId={player.player_id} onClose={() => {}} />);
    });
    await vi.waitFor(() => {
      expect(document.body.querySelector('[data-testid="player-panel"]')).not.toBeNull();
    });
    const panel = document.body.querySelector('[data-testid="player-panel"]')!;
    expect(panel.querySelector('[data-testid="player-section-rating"]')).not.toBeNull();
    expect(panel.innerHTML).toContain(NOTICE);
    expect(panel.querySelector('[data-testid="player-section-clutch"], [data-testid="player-section-spatial"]')).toBeNull();
    expect(panel.textContent).not.toMatch(/TANGO CLUTCH|pLI|Tracked (Events|Pitches)/);
    expect(fetched.filter((u) => GENERATED.test(u))).toEqual([]);
  });

  it('players table: no map column, tracked dot or fetch', async () => {
    await act(async () => {
      root.render(<PlayersClient players={projections.slice(0, 20)} />);
    });
    expect(host.querySelectorAll('[data-testid="players-row"]').length).toBeGreaterThan(0);
    expect(host.textContent).not.toMatch(/Spatial Map/);
    expect(host.querySelector('[title="Verified Statcast Tracked"]')).toBeNull();
    expect(host.querySelector('[aria-label^="Spray chart for"], [aria-label^="Strike zone for"]')).toBeNull();
    expect(fetched.filter((u) => GENERATED.test(u))).toEqual([]);
  });

  it('page copy does not offer them', () => {
    const copy = text(renderToStaticMarkup(<PlayersPage />)) + JSON.stringify(playersMetadata);
    expect(copy).not.toMatch(/spray|strike.zone|clutch profile/i);
    const d = document.createElement('div');
    d.innerHTML = renderToStaticMarkup(<MethodologyHubPage />);
    expect(d.querySelector('#clutch')?.textContent).toMatch(/under construction/i);
    expect(d.querySelector('#clutch')?.textContent).not.toMatch(/RISP|stranding/);
    expect(d.querySelector('#spatial')?.textContent).toMatch(/under construction.*two days of April 2024/i);
    expect(d.querySelector('#players')?.textContent).toMatch(/strike zone map is under construction/);
  });
});
