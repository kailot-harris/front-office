/**
 * Shared player detail panel (front-office#285), against the real published payloads:
 * which section reads which file, sections left out when a player has no data for them,
 * the team page link (TeamLink, never nested inside a link or button), and PlayerName
 * opening the panel in place under a host or linking to /players/?player=<id> otherwise.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import {
  PLAYER_PAYLOADS,
  buildPlayerDetail,
  clearPlayerPayloadCache,
  clutchIsEmpty,
  defenseIsEmpty,
  dnaIsEmpty,
  type PlayerPayloads,
} from '@/components/playerDetail/playerDetailData';
import { ScoreViewProvider } from '@/components/fo-shared/ScoreViewContext';
import { PlayerDetailPanel, PlayerPanelBody } from '@/components/playerDetail/PlayerPanel';
import { PlayerName, playerPanelHref } from '@/components/playerDetail/PlayerName';
import { PlayerDetailHost } from '@/components/playerDetail/PlayerDetailContext';

const read = (file: string) =>
  JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', file), 'utf8'));

const PAYLOADS: PlayerPayloads = {
  projections: read(PLAYER_PAYLOADS.projections),
  dna: read(PLAYER_PAYLOADS.dna),
  clutch: read(PLAYER_PAYLOADS.clutch),
  defense: read(PLAYER_PAYLOADS.defense),
  shotsIndex: read(PLAYER_PAYLOADS.shotsIndex),
};

const shotIds = new Set(PAYLOADS.shotsIndex!.map((s) => s.player_id));
const fullPlayer = PAYLOADS.projections!.find((p) => {
  const d = p.player_id ? buildPlayerDetail(p.player_id, PAYLOADS) : null;
  return d && d.dna && d.clutch && d.defense && d.shots;
})!;
const noShotsPlayer = PAYLOADS.projections!.find((p) => p.player_id && !shotIds.has(p.player_id))!;
const FULL_ID = fullPlayer.player_id!;
const NO_SHOTS_ID = noShotsPlayer.player_id!;

const sectionIds = () =>
  screen.queryAllByTestId(/^player-section-/).map((el) => el.getAttribute('data-testid')!.replace('player-section-', ''));

/** Fetch stub: /data/<file> from public/data; shot files 404 so the shot section shows its error state. */
function stubFetch() {
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) => {
      const file = String(url).split('/data/')[1];
      const p = path.join(process.cwd(), 'public', 'data', file ?? '');
      if (!file || file.startsWith('shots/') || !fs.existsSync(p)) return { ok: false, json: async () => null };
      return { ok: true, json: async () => JSON.parse(fs.readFileSync(p, 'utf8')) };
    }),
  );
}

beforeEach(() => {
  clearPlayerPayloadCache();
  stubFetch();
});
afterEach(() => {
  vi.unstubAllGlobals();
});

describe('buildPlayerDetail', () => {
  it('reads every section from its payload for a player who has them all', () => {
    const d = buildPlayerDetail(FULL_ID, PAYLOADS)!;
    expect(d.name).toBe(fullPlayer.player_name);
    expect(d.team).toBe(fullPlayer.team);
    expect(d.projection).toBe(fullPlayer);
    expect(d.dna!.profile.playerId).toBe(FULL_ID);
    expect(d.rating).toBe(d.dna!.profile.overallRating);
    expect(d.clutch!.profile.playerId).toBe(FULL_ID);
    expect(d.clutch!.usciRangeText).toMatch(/USCI is not a 0-100 scale/);
    expect(d.defense!.profile.playerId).toBe(FULL_ID);
    expect(d.shots!.player_id).toBe(FULL_ID);
  });

  it('returns null for an id no payload knows', () => {
    expect(buildPlayerDetail('no-such-player', PAYLOADS)).toBeNull();
  });

  it('leaves out the shot chart for a player with no shots file', () => {
    const d = buildPlayerDetail(NO_SHOTS_ID, PAYLOADS)!;
    expect(d.shots).toBeNull();
  });

  it('leaves out Play Style, Clutch and Defense when the player has no row in those files', () => {
    const id = FULL_ID;
    const without: PlayerPayloads = {
      ...PAYLOADS,
      dna: { ...PAYLOADS.dna!, profiles: PAYLOADS.dna!.profiles.filter((p) => p.playerId !== id) },
      clutch: { ...PAYLOADS.clutch!, profiles: PAYLOADS.clutch!.profiles.filter((p) => p.playerId !== id) },
      defense: { ...PAYLOADS.defense!, profiles: PAYLOADS.defense!.profiles.filter((p) => p.playerId !== id) },
    };
    const d = buildPlayerDetail(id, without)!;
    expect(d.dna).toBeNull();
    expect(d.clutch).toBeNull();
    expect(d.defense).toBeNull();
    expect(d.rating).toBeNull();
    expect(d.projection).not.toBeNull();
  });

  it('names the player from another payload when the projection row is missing', () => {
    const d = buildPlayerDetail(FULL_ID, { ...PAYLOADS, projections: null })!;
    expect(d.projection).toBeNull();
    expect(d.name).toBe(d.dna!.profile.playerName);
  });

  it('treats an all-null profile as no data', () => {
    const c = PAYLOADS.clutch!.profiles[0];
    expect(
      clutchIsEmpty({
        ...c,
        clutchFga: 0,
        clutchMpg: null,
        clutchUsgPct: null,
        clutchTsPct: null,
        tsDelta: null,
        usciScore: null,
        cDwpa: null,
        unassistedFgmPct: null,
        tovFragility: null,
      } as unknown as typeof c),
    ).toBe(true);
    const df = PAYLOADS.defense!.profiles[0];
    expect(
      defenseIsEmpty({
        ...df,
        matchupDist: null,
        defensiveRole: null,
        versatilityScore: null,
        rimDeterrenceIndex: null,
        poaNavigation: null,
        dRapm: null,
      } as unknown as typeof df),
    ).toBe(true);
    const dn = PAYLOADS.dna!.profiles[0];
    const nulls = (o: Record<string, unknown>) => Object.fromEntries(Object.keys(o).map((k) => [k, null]));
    expect(
      dnaIsEmpty({
        ...dn,
        archetype: null,
        overallRating: null,
        peerComps: [],
        categoryScores: nulls(dn.categoryScores as unknown as Record<string, unknown>),
        skillVector: nulls(dn.skillVector as unknown as Record<string, unknown>),
      } as unknown as typeof dn),
    ).toBe(true);
    expect(dnaIsEmpty(dn)).toBe(false);
  });
});

describe('PlayerPanelBody', () => {
  it('Defense: a hidden rim shift and D-RAPM read "Not enough data yet this season", never a number (front-office#336)', () => {
    const d = buildPlayerDetail(FULL_ID, PAYLOADS)!;
    expect(d.defense).not.toBeNull();
    const hiddenProfile = {
      ...d.defense!.profile,
      rimDeterrenceIndex: null,
      rimDeterrenceIndexStatus: 'hidden' as const,
      dRapm: null,
      dRapmStatus: 'hidden' as const,
    };
    render(
      <ScoreViewProvider>
        <PlayerPanelBody detail={{ ...d, defense: { ...d.defense!, profile: hiddenProfile } }} />
      </ScoreViewProvider>,
    );
    const rim = screen.getByTestId('player-panel-defense-rim');
    expect(rim).toHaveTextContent('Rim shot share shift');
    expect(rim).toHaveTextContent('Not enough data yet this season');
    expect(rim).toHaveAttribute('data-reliability', 'hidden');
    expect(rim.textContent).not.toMatch(/\d/);
    expect(screen.getByTestId('player-panel-defense-drapm')).toHaveTextContent('Not enough data yet this season');
    expect(screen.getByTestId('player-section-defense').textContent).not.toMatch(/RIM DFG/);
  });

  it('Defense: an early-read rim shift is greyed, unranked and carries its sample count', () => {
    const d = buildPlayerDetail(FULL_ID, PAYLOADS)!;
    const early = {
      ...d.defense!.profile,
      rimDeterrenceIndex: -3.2,
      rimDeterrenceIndexStatus: 'early_read' as const,
      rimDeterrenceIndexSample: 1234,
    };
    render(
      <ScoreViewProvider>
        <PlayerPanelBody detail={{ ...d, defense: { ...d.defense!, profile: early } }} />
      </ScoreViewProvider>,
    );
    const rim = screen.getByTestId('player-panel-defense-rim');
    expect(rim).toHaveAttribute('data-reliability', 'early_read');
    expect(rim).toHaveTextContent('-3.2 pp');
    expect(rim).toHaveTextContent('early read, 1,234 opponent shots faced on the floor');
  });

  it('shows the projected position percentiles with the shared cell, and no old outlier pill or z-score row', () => {
    const scores = read(PLAYER_PAYLOADS.projectionScores).standard_scores;
    const luka = PAYLOADS.projections!.find((p) => p.player_name === 'Luka Doncic')!;
    const d = buildPlayerDetail(luka.player_id!, { ...PAYLOADS, projectionScores: scores })!;
    expect(d.projectionScores).toBe(scores);
    render(
      <ScoreViewProvider initialView="percentile">
        <PlayerPanelBody detail={d} />
      </ScoreViewProvider>,
    );
    const rating = screen.getByTestId('player-section-rating');
    expect(rating.textContent).not.toMatch(/OUTLIER|PRA z-score|\|z\| > 2\.0|Normal/);
    const table = within(rating).getByTestId('player-projection-percentiles');
    expect(table).toHaveTextContent(`Projected percentile among players at the same position (G, F or C), ${scores.season}`);
    for (const key of ['proj_pts', 'proj_reb', 'proj_ast', 'proj_pra']) {
      const cell = within(table).getByTestId(`player-panel-${key}`);
      expect(cell).toHaveAttribute('data-state', 'ranked');
      expect(cell).toHaveTextContent('projected');
    }
    const guardPeers = scores.stats.proj_pra.peer_groups.position?.G;
    expect(guardPeers).toBeGreaterThan(0);
    const pra = within(table).getByTestId('player-panel-proj_pra-tooltip');
    expect(pra).toHaveTextContent(`${luka.proj_pra!.toFixed(1)} points + rebounds + assists per game (projected)`);
    expect(pra).toHaveTextContent(
      new RegExp(`Projected: higher than \\d+% of guards \\(${guardPeers} qualified, ${scores.season}\\)\\.`),
    );
    // Luka's projected PRA is a per-position outlier in the published file.
    expect(within(table).getByTestId('player-panel-proj_pra').querySelector('[data-testid="outlier-marker"]')).toHaveAttribute(
      'aria-label',
      expect.stringMatching(/^Outlier: \d\.\d standard deviations above other guards$/),
    );
  });

  it('without the block the projected values show alone', () => {
    const d = buildPlayerDetail(FULL_ID, PAYLOADS)!;
    expect(d.projectionScores).toBeNull();
    render(
      <ScoreViewProvider initialView="percentile">
        <PlayerPanelBody detail={d} />
      </ScoreViewProvider>,
    );
    const table = screen.getByTestId('player-projection-percentiles');
    expect(within(table).getByTestId('player-panel-proj_pts')).toHaveAttribute('data-state', 'value');
    expect(within(table).queryAllByTestId('outlier-marker')).toHaveLength(0);
  });

  it('raw view (default, and outside the Players hub): PRA z-score and Status rows as before, the marker instead of the pill', () => {
    const scores = read(PLAYER_PAYLOADS.projectionScores).standard_scores;
    const luka = PAYLOADS.projections!.find((p) => p.player_name === 'Luka Doncic')!;
    const d = buildPlayerDetail(luka.player_id!, { ...PAYLOADS, projectionScores: scores })!;
    render(<PlayerPanelBody detail={d} />);
    const rating = screen.getByTestId('player-section-rating');
    expect(rating).toHaveTextContent(`PRA z-score+${luka.pra_zscore.toFixed(2)}`);
    expect(rating.textContent).not.toMatch(/OUTLIER|\|z\| > 2\.0/);
    expect(within(rating).queryByTestId('player-projection-percentiles')).toBeNull();
    expect(within(rating).queryAllByRole('button')).toHaveLength(0);
    const status = within(rating).getByTestId('player-panel-status');
    expect(within(status).getByRole('img', { name: /^Outlier: \d\.\d standard deviations (above|below) other players league-wide in projected (points|rebounds|assists)$/ })).toBeInTheDocument();
    // Two markers: the projected line (where the pill was) and the Status row.
    expect(within(rating).getAllByTestId('outlier-marker')).toHaveLength(2);
  });

  it('z view: projected values with their position z beside them', () => {
    const scores = read(PLAYER_PAYLOADS.projectionScores).standard_scores;
    const luka = PAYLOADS.projections!.find((p) => p.player_name === 'Luka Doncic')!;
    const d = buildPlayerDetail(luka.player_id!, { ...PAYLOADS, projectionScores: scores })!;
    render(
      <ScoreViewProvider initialView="z">
        <PlayerPanelBody detail={d} />
      </ScoreViewProvider>,
    );
    const table = screen.getByTestId('player-projection-percentiles');
    expect(table).toHaveTextContent('Projected z-score among players at the same position (G, F or C)');
    const pra = within(table).getByTestId('player-panel-proj_pra');
    expect(pra).toHaveAttribute('data-view', 'z');
    expect(pra).toHaveTextContent(`${luka.proj_pra!.toFixed(1)} · z +${luka.proj_pra_z_position!.toFixed(2)}`);
    expect(within(table).queryAllByTestId('player-panel-proj_pra-ordinal')).toHaveLength(0);
  });

  it('renders all five sections for a player with full data', () => {
    render(<PlayerPanelBody detail={buildPlayerDetail(FULL_ID, PAYLOADS)!} />);
    expect(sectionIds()).toEqual(['rating', 'dna', 'clutch', 'defense', 'shots']);
    expect(screen.getByTestId('player-panel')).toHaveAttribute('data-player-id', FULL_ID);
  });

  it('omits the shot chart section for a player who has none', () => {
    render(<PlayerPanelBody detail={buildPlayerDetail(NO_SHOTS_ID, PAYLOADS)!} />);
    expect(sectionIds()).not.toContain('shots');
    expect(sectionIds()).toContain('rating');
  });

  it('omits Play Style, Clutch and Defense for a player missing from those files', () => {
    const id = FULL_ID;
    const d = buildPlayerDetail(id, { ...PAYLOADS, dna: null, clutch: null, defense: null })!;
    render(<PlayerPanelBody detail={d} />);
    expect(sectionIds()).toEqual(['rating', 'shots']);
  });

  it('links to the team page with TeamLink, and nests no link or button in another', () => {
    const { container } = render(
      <PlayerPanelBody detail={buildPlayerDetail(FULL_ID, PAYLOADS)!} onOpenPlayer={() => {}} />,
    );
    const teamLink = within(screen.getByTestId('player-team-link')).getByRole('link');
    expect(teamLink).toHaveAttribute('data-team-link', fullPlayer.team);
    expect(teamLink.getAttribute('href')).toMatch(new RegExp(`/teams/${fullPlayer.team}/?$`));
    expect(container.querySelectorAll('a a, a button, button a, button button')).toHaveLength(0);
  });

  it('peer names open the panel for that peer', async () => {
    const onOpen = vi.fn();
    const d = buildPlayerDetail(FULL_ID, PAYLOADS)!;
    render(<PlayerPanelBody detail={d} onOpenPlayer={onOpen} />);
    const peers = within(screen.getByTestId('player-peers')).getAllByRole('button');
    await userEvent.click(peers[0]);
    expect(onOpen).toHaveBeenCalledWith(d.dna!.profile.peerComps[0].playerId);
  });
});

describe('PlayerDetailPanel', () => {
  it('loads the published files and titles the dialog with the player name', async () => {
    render(<PlayerDetailPanel playerId={FULL_ID} onClose={() => {}} />);
    const dialog = await screen.findByRole('dialog');
    await waitFor(() => expect(within(dialog).getByTestId('player-panel')).toBeInTheDocument());
    expect(document.getElementById('fo-detail-panel-title')).toHaveTextContent(fullPlayer.player_name);
  });

  it('shows an error for an id with no published data', async () => {
    render(<PlayerDetailPanel playerId="no-such-player" onClose={() => {}} />);
    expect(await screen.findByTestId('player-panel-error')).toHaveTextContent('No published data for player id no-such-player.');
  });

  it('renders nothing when no player is open', () => {
    render(<PlayerDetailPanel playerId={null} onClose={() => {}} />);
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
  });
});

describe('PlayerName', () => {
  it('is a button that opens the panel under a host', async () => {
    const open = vi.fn();
    render(
      <PlayerDetailHost detail={{ target: null, open, close: () => {} }}>
        <PlayerName id="3945274" name="Luka Doncic" />
      </PlayerDetailHost>,
    );
    const btn = screen.getByRole('button', { name: 'Luka Doncic' });
    expect(btn).toHaveAttribute('data-player-open', '3945274');
    await userEvent.click(btn);
    expect(open).toHaveBeenCalledWith({ kind: 'player', id: '3945274' });
  });

  it('links to /players/?player=<id> without a host', () => {
    render(<PlayerName id="3945274" name="Luka Doncic" />);
    const link = screen.getByRole('link', { name: 'Luka Doncic' });
    expect(link.getAttribute('href')).toMatch(/\/players\/?\?player=3945274$/);
    expect(playerPanelHref('3945274')).toBe('/players/?player=3945274');
  });

  it('is plain text without an id', () => {
    render(<PlayerName id={null} name="Unmatched Player" />);
    expect(screen.queryByRole('link')).toBeNull();
    expect(screen.queryByRole('button')).toBeNull();
    expect(screen.getByText('Unmatched Player')).toBeInTheDocument();
  });
});
