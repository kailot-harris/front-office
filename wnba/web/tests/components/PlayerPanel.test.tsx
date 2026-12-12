/**
 * Shared player detail panel (front-office#285, WNBA copy of NBA_analytics#424), against
 * the real published payloads: which section reads which file, sections left out when a
 * player has no data for them, the team page link (TeamLink, never nested inside a link
 * or button), PlayerName opening the panel in place under a host or linking to
 * /players/?player=<id> otherwise, and the name-to-id resolvers used by the leaders
 * cards and the offseason monitor.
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
import { PlayerDetailPanel, PlayerPanelBody } from '@/components/playerDetail/PlayerPanel';
import { PlayerName, playerPanelHref } from '@/components/playerDetail/PlayerName';
import { PlayerDetailHost } from '@/components/playerDetail/PlayerDetailContext';
import { makeLeaderIdResolver } from '@/components/LeagueLeadersPanel';
import { makeOffseasonPlayerResolver } from '@/components/OffseasonMonitorClient';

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
  const d = buildPlayerDetail(p.player_id, PAYLOADS);
  return d && d.dna && d.clutch && d.defense && d.shots;
})!;
// A published player with no shots file and no clutch attempts: two sections to leave out.
const sparsePlayer = PAYLOADS.projections!.find((p) => {
  const d = buildPlayerDetail(p.player_id, PAYLOADS);
  return d && !shotIds.has(p.player_id) && !d.clutch;
})!;
const FULL_ID = fullPlayer.player_id;
const SPARSE_ID = sparsePlayer.player_id;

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

describe('test fixtures from the published data', () => {
  it('finds a player with every section and one missing shots and clutch', () => {
    expect(fullPlayer).toBeDefined();
    expect(sparsePlayer).toBeDefined();
  });
});

describe('buildPlayerDetail', () => {
  it('reads every section from its payload for a player who has them all', () => {
    const d = buildPlayerDetail(FULL_ID, PAYLOADS)!;
    expect(d.name).toBe(fullPlayer.player_name);
    expect(d.team).toBe(fullPlayer.team);
    expect(d.projection).toBe(fullPlayer);
    expect(d.dna!.playerId).toBe(FULL_ID);
    expect(d.rating).toBe(d.dna!.overallRating);
    expect(d.clutch!.playerId).toBe(FULL_ID);
    expect(d.defense!.playerId).toBe(FULL_ID);
    expect(d.shots!.player_id).toBe(FULL_ID);
  });

  it('returns null for an id no payload knows', () => {
    expect(buildPlayerDetail('no-such-player', PAYLOADS)).toBeNull();
  });

  it('leaves out the shot chart and clutch for a player with no shots file and no clutch attempts', () => {
    const d = buildPlayerDetail(SPARSE_ID, PAYLOADS)!;
    expect(d.shots).toBeNull();
    expect(d.clutch).toBeNull();
    // The clutch row exists, but holds no sample.
    const row = PAYLOADS.clutch!.find((c) => c.playerId === SPARSE_ID);
    if (row) expect(clutchIsEmpty(row)).toBe(true);
    expect(d.projection).not.toBeNull();
  });

  it('leaves out Play Style, Clutch and Defense when the player has no row in those files', () => {
    const id = FULL_ID;
    const without: PlayerPayloads = {
      ...PAYLOADS,
      dna: PAYLOADS.dna!.filter((p) => p.playerId !== id),
      clutch: PAYLOADS.clutch!.filter((p) => p.playerId !== id),
      defense: PAYLOADS.defense!.filter((p) => p.playerId !== id),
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
    expect(d.name).toBe(d.dna!.playerName);
  });

  it('treats an all-null profile as no data', () => {
    const c = PAYLOADS.clutch![0];
    expect(
      clutchIsEmpty({ ...c, clutchFga: 0, clutchPoints: null, clutchFgPct: null, clutchScoringPlays: null, clutchPpp: null }),
    ).toBe(true);
    expect(clutchIsEmpty({ ...c, clutchFga: 6, clutchPoints: 4, clutchFgPct: 33.3, clutchScoringPlays: 2, clutchPpp: 0.67 })).toBe(false);
    const df = PAYLOADS.defense![0];
    expect(
      defenseIsEmpty({
        ...df,
        matchupDist: null,
        defensiveRole: null,
        versatilityScore: null,
        rimDfgDelta: null,
        rimDeterrenceIndex: null,
        dRapm: null,
      } as unknown as typeof df),
    ).toBe(true);
    expect(defenseIsEmpty(df)).toBe(false);
    const dn = PAYLOADS.dna![0];
    const nulls = (o: object) => Object.fromEntries(Object.keys(o).map((k) => [k, null]));
    expect(
      dnaIsEmpty({
        ...dn,
        archetype: null,
        overallRating: null,
        similarPlayers: [],
        categoryScores: nulls(dn.categoryScores),
        skillVector: nulls(dn.skillVector),
      } as unknown as typeof dn),
    ).toBe(true);
    expect(dnaIsEmpty(dn)).toBe(false);
  });
});

describe('PlayerPanelBody', () => {
  it('renders all five sections for a player with full data', () => {
    render(<PlayerPanelBody detail={buildPlayerDetail(FULL_ID, PAYLOADS)!} />);
    expect(sectionIds()).toEqual(['rating', 'dna', 'clutch', 'defense', 'shots']);
    expect(screen.getByTestId('player-panel')).toHaveAttribute('data-player-id', FULL_ID);
  });

  it('omits the shot chart and clutch sections for a player who has neither', () => {
    render(<PlayerPanelBody detail={buildPlayerDetail(SPARSE_ID, PAYLOADS)!} />);
    expect(sectionIds()).not.toContain('shots');
    expect(sectionIds()).not.toContain('clutch');
    expect(sectionIds()).toContain('rating');
  });

  it('omits Play Style, Clutch and Defense for a player missing from those files', () => {
    const d = buildPlayerDetail(FULL_ID, { ...PAYLOADS, dna: null, clutch: null, defense: null })!;
    render(<PlayerPanelBody detail={d} />);
    expect(sectionIds()).toEqual(['rating', 'shots']);
  });

  it('keeps the moved card content: skill percentiles, source badge, clutch sample note, dRAPM', () => {
    render(<PlayerPanelBody detail={buildPlayerDetail(FULL_ID, PAYLOADS)!} />);
    expect(screen.getByTestId('player-skill-percentiles').children.length).toBe(12);
    expect(screen.getByText('12-Dimensional Skill Percentiles')).toBeInTheDocument();
    expect(screen.getByTestId('dna-source-badge')).toBeInTheDocument();
    expect(screen.getByTestId('player-drapm')).toBeInTheDocument();
    expect(screen.getByTestId('player-section-clutch')).toHaveTextContent(/Clutch FG%/);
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
    expect(onOpen).toHaveBeenCalledWith(d.dna!.similarPlayers[0].playerId);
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
        <PlayerName id="3149391" name="A'ja Wilson" />
      </PlayerDetailHost>,
    );
    const btn = screen.getByRole('button', { name: "A'ja Wilson" });
    expect(btn).toHaveAttribute('data-player-open', '3149391');
    await userEvent.click(btn);
    expect(open).toHaveBeenCalledWith({ kind: 'player', id: '3149391' });
  });

  it('links to /players/?player=<id> without a host', () => {
    render(<PlayerName id="3149391" name="A'ja Wilson" />);
    const link = screen.getByRole('link', { name: "A'ja Wilson" });
    expect(link.getAttribute('href')).toMatch(/\/players\/?\?player=3149391$/);
    expect(playerPanelHref('3149391')).toBe('/players/?player=3149391');
  });

  it('is plain text without an id', () => {
    render(<PlayerName id={null} name="Unmatched Player" />);
    expect(screen.queryByRole('link')).toBeNull();
    expect(screen.queryByRole('button')).toBeNull();
    expect(screen.getByText('Unmatched Player')).toBeInTheDocument();
  });
});

describe('name-to-id resolvers', () => {
  const roster = [
    { player_id: '1', player_name: 'Jane Doe', team: 'LV' },
    { player_id: '2', player_name: 'Sam Roe', team: 'NY' },
    { player_id: '3', player_name: 'Sam Roe', team: 'SEA' },
  ];

  it('leaders: id first, then a unique name and team, else no link', () => {
    const resolve = makeLeaderIdResolver(roster);
    expect(resolve({ player_id: '1', player: 'Whoever', team: 'XX' })).toBe('1');
    expect(resolve({ player_id: 'rapm-9', player: 'Sam Roe', team: 'SEA' })).toBe('3');
    expect(resolve({ player_id: 'rapm-9', player: 'Nobody', team: 'LV' })).toBeNull();
    expect(makeLeaderIdResolver(undefined)({ player_id: '7', player: 'X', team: 'LV' })).toBe('7');
  });

  it('offseason: id first, then a unique full name, ambiguous names stay text', () => {
    const resolve = makeOffseasonPlayerResolver(roster);
    expect(resolve('Anyone', '2')).toBe('2');
    expect(resolve('jane doe')).toBe('1');
    expect(resolve('Sam Roe')).toBeNull();
    expect(resolve(null)).toBeNull();
    expect(makeOffseasonPlayerResolver(undefined)('Jane Doe')).toBeNull();
  });
});
