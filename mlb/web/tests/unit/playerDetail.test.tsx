/**
 * MLB player panel (front-office#285): the panel view built from published payloads,
 * sections left out when a payload has nothing for the player, the team page link
 * (TeamLink, never inside another link or button), and PlayerName's three forms.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  buildMlbamIndex,
  buildPlayerDetail,
  clearPlayerPayloadCache,
  isPlayerId,
  type PlayerPayloads,
} from '@/components/playerDetail/playerDetailData';
import { PlayerPanelBody } from '@/components/playerDetail/PlayerPanel';
import { PlayerName, playerPanelHref } from '@/components/playerDetail/PlayerName';
import { PlayerDetailHost } from '@/components/playerDetail/PlayerDetailContext';
import type { PlayerProjection, PlayerSpatialIndexEntry } from '@/lib/types';
import type { PlayerDnaCatalog } from '@/lib/playerDnaTypes';
import type { ClutchCatalog } from '@/lib/clutchTypes';

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const dataDir = path.join(__dirname, '..', '..', 'public', 'data');
const read = <T,>(f: string) => JSON.parse(readFileSync(path.join(dataDir, f), 'utf8')) as T;

const payloads: PlayerPayloads = {
  projections: read<PlayerProjection[]>('projections_season_players.json'),
  dna: read<PlayerDnaCatalog>('player_dna_profiles.json'),
  clutch: read<ClutchCatalog>('clutch_leverage_metrics.json'),
  spatialIndex: read<PlayerSpatialIndexEntry[]>('spatial_index.json'),
};
const dnaIds = new Set(payloads.dna!.profiles.map((p) => p.playerId));
const clutchIds = new Set(payloads.clutch!.profiles.map((p) => p.playerId));

const full = payloads.projections!.find(
  (p) => p.team !== 'MLB' && dnaIds.has(p.player_id) && clutchIds.has(p.player_id),
)!;
const noDna = payloads.projections!.find((p) => !dnaIds.has(p.player_id) && p.team !== 'MLB')!;
const noClutch = payloads.projections!.find((p) => !clutchIds.has(p.player_id))!;
const mlbTeam = payloads.projections!.find((p) => p.team === 'MLB');

let host: HTMLDivElement;
let root: Root;
const renderEl = (el: JSX.Element) => {
  act(() => {
    root.render(el);
  });
};

beforeEach(() => {
  // Spatial files are not needed here; a failed fetch shows the section's error line.
  vi.stubGlobal('fetch', vi.fn(async () => ({ ok: false, json: async () => null })));
  clearPlayerPayloadCache();
  host = document.createElement('div');
  document.body.appendChild(host);
  root = createRoot(host);
});

afterEach(() => {
  act(() => root.unmount());
  host.remove();
  document.body.innerHTML = '';
  vi.unstubAllGlobals();
});

describe('player id scheme', () => {
  it('accepts B_<n> and P_<n> and rejects placeholders and MLBAM ids', () => {
    expect(isPlayerId('B_19556')).toBe(true);
    expect(isPlayerId('P_10310')).toBe(true);
    expect(isPlayerId('DEPTH_LAD')).toBe(false);
    expect(isPlayerId('660271')).toBe(false);
    expect(isPlayerId(660271)).toBe(false);
    expect(isPlayerId(null)).toBe(false);
  });

  it('maps MLBAM ids to panel ids by player type', () => {
    const withMlbam = payloads.projections!.find((p) => p.mlbam_id)!;
    const m = buildMlbamIndex(payloads.projections!);
    expect(m.get(`${withMlbam.mlbam_id}:${withMlbam.player_type}`)).toBe(withMlbam.player_id);
  });
});

describe('buildPlayerDetail', () => {
  it('returns null for an id no payload knows', () => {
    expect(buildPlayerDetail('B_999999999', payloads)).toBeNull();
  });

  it('builds every published section for a player in every payload', () => {
    const d = buildPlayerDetail(full.player_id, payloads)!;
    expect(d.name).toBe(full.player_name);
    expect(d.team).toBe(full.team);
    expect(d.projection).not.toBeNull();
    expect(d.dna).not.toBeNull();
    expect(d.clutch).not.toBeNull();
    expect(d.spatial?.player_id).toBe(full.player_id);
  });

  it('leaves out the Play Style section for a player with no play style profile', () => {
    const d = buildPlayerDetail(noDna.player_id, payloads)!;
    expect(d.dna).toBeNull();
    expect(d.rating).toBeNull();
    expect(d.projection).not.toBeNull();
  });

  it('leaves out the Clutch section for a player with no clutch profile', () => {
    expect(buildPlayerDetail(noClutch.player_id, payloads)!.clutch).toBeNull();
  });

  it('leaves out every section whose payload failed to load', () => {
    const d = buildPlayerDetail(full.player_id, { projections: payloads.projections, dna: null, clutch: null, spatialIndex: null })!;
    expect(d.dna).toBeNull();
    expect(d.clutch).toBeNull();
    expect(d.spatial).toBeNull();
    expect(d.projection).not.toBeNull();
  });

  it('names a player from the play style profile when projections are missing', () => {
    const p = payloads.dna!.profiles[0];
    const d = buildPlayerDetail(p.playerId, { projections: null, dna: payloads.dna, clutch: null, spatialIndex: null })!;
    expect(d.name).toBe(p.playerName);
    expect(d.projection).toBeNull();
  });

  it('never treats "MLB" as a club', () => {
    if (!mlbTeam) return;
    const d = buildPlayerDetail(mlbTeam.player_id, payloads)!;
    expect(d.team).not.toBe('MLB');
  });
});

describe('PlayerPanelBody', () => {
  it('renders each section with data and the team page link as a TeamLink outside any button or link', () => {
    renderEl(<PlayerPanelBody detail={buildPlayerDetail(full.player_id, payloads)!} />);
    for (const s of ['rating', 'dna', 'clutch', 'spatial']) {
      expect(host.querySelector(`[data-testid="player-section-${s}"]`), s).not.toBeNull();
    }
    const link = host.querySelector('[data-testid="player-team-link"] a[data-team-link]') as HTMLAnchorElement;
    expect(link).not.toBeNull();
    expect(link.getAttribute('data-team-link')).toBe(full.team);
    expect(link.getAttribute('href')).toMatch(new RegExp(`/teams/${full.team}/?$`));
    expect(link.closest('button')).toBeNull();
    expect(link.parentElement!.closest('a')).toBeNull();
    expect(host.querySelectorAll('a a, a button, button a, button button')).toHaveLength(0);
  });

  it('omits the Play Style section for a player missing it', () => {
    renderEl(<PlayerPanelBody detail={buildPlayerDetail(noDna.player_id, payloads)!} />);
    expect(host.querySelector('[data-testid="player-section-rating"]')).not.toBeNull();
    expect(host.querySelector('[data-testid="player-section-dna"]')).toBeNull();
  });

  it('omits everything but the rating when only projections loaded', () => {
    const d = buildPlayerDetail(full.player_id, { projections: payloads.projections, dna: null, clutch: null, spatialIndex: null })!;
    renderEl(<PlayerPanelBody detail={d} />);
    expect(host.querySelectorAll('section[data-testid^="player-section-"]')).toHaveLength(1);
  });
});

describe('PlayerName', () => {
  it('is a button that opens the panel in place when the page mounts one', () => {
    const open = vi.fn();
    renderEl(
      <PlayerDetailHost detail={{ target: null, open, close: () => {} }}>
        <PlayerName id={full.player_id} name={full.player_name} />
      </PlayerDetailHost>,
    );
    const btn = host.querySelector(`button[data-player-open="${full.player_id}"]`) as HTMLButtonElement;
    expect(btn).not.toBeNull();
    expect(btn.getAttribute('aria-haspopup')).toBe('dialog');
    act(() => btn.click());
    expect(open).toHaveBeenCalledWith({ kind: 'player', id: full.player_id });
  });

  it('links to /players/?player=<id> on a page without a panel', () => {
    renderEl(<PlayerName id={full.player_id} name={full.player_name} />);
    const a = host.querySelector('a[data-player-open]') as HTMLAnchorElement;
    expect(a).not.toBeNull();
    // next/link adds the trailing slash from next.config (trailingSlash) only in the app build.
    expect(a.getAttribute('href')!.replace('/players/?', '/players?')).toBe(`/players?player=${full.player_id}`);
    expect(playerPanelHref('B_1')).toBe('/players/?player=B_1');
  });

  it('stays plain text for a placeholder id', () => {
    renderEl(<PlayerName id="DEPTH_LAD" name="Depth" />);
    expect(host.querySelector('[data-player-open]')).toBeNull();
    expect(host.textContent).toBe('Depth');
  });
});
