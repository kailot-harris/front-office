import { describe, expect, it } from 'vitest';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import manifest from '../../lib/fo-shared.json';

/**
 * Drift check for the shared UI folder (front-office#274, spec decision 10).
 * web/components/fo-shared/ and this test are byte-identical copies of
 * front-office/fo-shared-ui/, written by front-office/scripts/sync-fo-shared-ui.mjs,
 * which also writes the hashes in lib/fo-shared.json. Editing a copy here fails this
 * test: change the source, then re-run the sync in all four sport repos.
 */
const WEB = path.resolve(__dirname, '../..');
const entries = Object.entries(manifest.files as Record<string, string>);

describe('Front Office shared UI (fo-shared)', () => {
  it('lists every file in components/fo-shared (subfolders included) and nothing else', () => {
    const onDisk = (readdirSync(path.join(WEB, 'components/fo-shared'), { recursive: true }) as string[])
      .filter((f) => statSync(path.join(WEB, 'components/fo-shared', f)).isFile())
      .map((f) => `components/fo-shared/${f.split(path.sep).join('/')}`)
      .sort();
    const listed = entries.map(([to]) => to).filter((to) => to.startsWith('components/fo-shared/')).sort();
    expect(listed).toEqual(onDisk);
    expect(onDisk.length).toBeGreaterThan(0);
  });
  for (const [to, sha256] of entries) {
    it(`${to} is an unedited copy of fo-shared-ui`, () => {
      const got = createHash('sha256').update(readFileSync(path.join(WEB, to))).digest('hex');
      expect(got).toBe(sha256);
    });
  }
});

/**
 * My Teams (front-office#312, MT-1). Behaviour checks that run in node: storage through a
 * fake Storage, and the components rendered to static markup (what the export ships).
 * The plain-JS twin is checked against the same format in front-office
 * tools/test_fo_my_teams.mjs.
 */
// Hydration (#313): React's server render HTML-escapes text inside <style>
// (" becomes &quot;, > becomes &gt;), so the client text no longer matches and
// React throws #418/#425 on static-export pages. Shared CSS must go in through
// dangerouslySetInnerHTML, which is never escaped.
describe('Front Office shared UI: style blocks', () => {
  it('no shared component renders CSS as <style> text children', () => {
    const dir = path.join(WEB, 'components/fo-shared');
    for (const f of readdirSync(dir).filter((n) => n.endsWith('.tsx'))) {
      const src = readFileSync(path.join(dir, f), 'utf8');
      expect(src, `${f} renders <style>{...}</style>`).not.toMatch(/<style>\s*\{/);
    }
  });
});

describe('Front Office shared UI: My Teams', () => {
  class FakeStorage {
    map = new Map<string, string>();
    failGet = false;
    failSet = false;
    getItem(k: string) {
      if (this.failGet) throw new Error('blocked');
      return this.map.get(k) ?? null;
    }
    setItem(k: string, v: string) {
      if (this.failSet) throw new Error('full');
      this.map.set(k, v);
    }
  }

  it('stores one versioned fo-teams value and reads it back', async () => {
    const mt = await import('../../components/fo-shared/myTeams');
    const s = new FakeStorage();
    expect(mt.writeMyTeams([{ sport: 'nba', team: 'BOS' }, { sport: 'nfl', team: 'KC' }], s)).toBe(true);
    expect(s.getItem('fo-teams')).toBe(
      '{"v":1,"teams":[{"sport":"nba","team":"BOS"},{"sport":"nfl","team":"KC"}]}',
    );
    expect(mt.readMyTeams(s)).toEqual([{ sport: 'nba', team: 'BOS' }, { sport: 'nfl', team: 'KC' }]);
  });

  it('tolerates missing, corrupt, other-version and blocked storage', async () => {
    const mt = await import('../../components/fo-shared/myTeams');
    for (const raw of [null, '', '{', '[]', '{"v":2,"teams":[{"sport":"nba","team":"BOS"}]}']) {
      expect(mt.parseMyTeams(raw)).toEqual([]);
    }
    expect(
      mt.parseMyTeams('{"v":1,"teams":[{"sport":"nhl","team":"X"},{"sport":"nba","team":"BOS"},{"sport":"nba","team":"BOS"}]}'),
    ).toEqual([{ sport: 'nba', team: 'BOS' }]);
    const s = new FakeStorage();
    s.failGet = true;
    s.failSet = true;
    expect(() => mt.readMyTeams(s)).not.toThrow();
    expect(mt.writeMyTeams([{ sport: 'mlb', team: 'NYY' }], s)).toBe(false);
    expect(mt.readMyTeams(s)).toEqual([{ sport: 'mlb', team: 'NYY' }]);
  });

  it('follows, unfollows and reorders without duplicates', async () => {
    const mt = await import('../../components/fo-shared/myTeams');
    let list = mt.withTeam([], 'nba', 'BOS');
    list = mt.withTeam(list, 'wnba', 'LV');
    list = mt.withTeam(list, 'nba', 'BOS');
    expect(list).toHaveLength(2);
    expect(mt.moveTeam(list, 1, 0)).toEqual([{ sport: 'wnba', team: 'LV' }, { sport: 'nba', team: 'BOS' }]);
    expect(mt.withoutTeam(list, 'nba', 'BOS')).toEqual([{ sport: 'wnba', team: 'LV' }]);
    expect(mt.isFollowed(list, 'wnba', 'LV')).toBe(true);
  });

  it('a missing teams_index.json means no teams for that sport, never an error', async () => {
    const mt = await import('../../components/fo-shared/myTeams');
    const notFound = (async () => ({ ok: false, json: async () => ({}) })) as unknown as typeof fetch;
    const offline = (async () => {
      throw new TypeError('Failed to fetch');
    }) as unknown as typeof fetch;
    await expect(mt.loadTeamsIndex('nba', '', notFound)).resolves.toEqual([]);
    await expect(mt.loadTeamsIndex('nba', '', offline)).resolves.toEqual([]);
    expect(mt.teamsIndexUrl('wnba', '/front-office')).toBe('/front-office/wnba/data/teams_index.json');
  });

  it('renders the follow button as a named toggle, and the highlight with a non-colour cue', async () => {
    const React = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const ui = await import('../../components/fo-shared');
    const button = renderToStaticMarkup(
      React.createElement(ui.FollowButton, { sport: 'nba', team: 'BOS', teamName: 'Boston Celtics' }),
    );
    expect(button).toContain('aria-pressed="false"');
    expect(button).toContain('aria-label="Follow Boston Celtics"');
    expect(ui.followButtonLabel(true, 'Boston Celtics')).toBe('Following');
    const mark = renderToStaticMarkup(React.createElement(ui.FollowedMark));
    expect(mark).toContain('Followed');
    expect(mark).toContain('aria-hidden="true"');
    expect(ui.followedRowProps(true)).toEqual({ className: 'fo-followed', 'data-followed': 'true' });
    expect(ui.followedRowProps(false)).toEqual({});
    expect(ui.FO_FOLLOWED_CSS).toMatch(/var\(--fo-accent\)/);
    expect(ui.FO_FOLLOWED_CSS).not.toMatch(/#[0-9a-f]{3,6}\b|rgb\(/i);
    expect(ui.followedPoint(true).radiusScale).toBeGreaterThan(1);
    const picker = renderToStaticMarkup(React.createElement(ui.TeamPicker, { sports: ['nba', 'nfl'] }));
    expect(picker).toContain('Your teams');
    expect(picker).toContain('<legend>NBA</legend>');
  });

  it('renders the detail panel narrow by default with a named widen toggle', async () => {
    const React = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const ui = await import('../../components/fo-shared');
    const html = renderToStaticMarkup(
      React.createElement(ui.DetailPanel, {
        target: { kind: 'game', id: 'g1' },
        onClose: () => {},
        title: 'BOS @ NYK',
      }),
    );
    expect(html).toContain('data-wide="false"');
    expect(html).toContain('data-testid="detail-panel-expand"');
    expect(html).toContain('aria-label="Widen the panel"');
    expect(html).toContain('aria-pressed="false"');
    expect(html).toMatch(/\[data-wide="true"\]\{width:min\(1400px,88vw\)\}/);
  });
});

/**
 * Team page "Model vs reality" (front-office#300, SB-7) and the TeamPageLayout section
 * slot. Hand-made ledger, rendered to static markup (what the export ships).
 */
describe('Front Office shared UI: Model vs reality', () => {
  const row = (id: number, home: string, away: string, p: number, homeWon: boolean | null, kind = 'genuine') => ({
    game_id: `g${id}`,
    game_date: `2026-11-${String(1 + (id % 28)).padStart(2, '0')}`,
    game_start: '2026-11-01T23:00:00Z',
    home_team: home,
    away_team: away,
    kind,
    forecast_generated_at: '2026-10-31T12:00:00Z',
    home_win_probability: p,
    baseline_coin_flip: 0.5,
    baseline_home_record: 0.55,
    home_won: homeWon,
  });
  // AAA: 10 finished genuine games (expected 0.9 + 0.62 + 0.25 + 7 * 0.7 = 6.67, actual 8).
  // Lost 2 as the pick (g1 at 0.9, g2 at 0.62), won 1 when the opponent was the pick
  // (g3, AAA away at 0.25), and 7 games the pick won. CCC: 9 finished games, so hidden.
  const rows = [
    row(1, 'AAA', 'BBB', 0.9, false),
    row(2, 'AAA', 'CCC', 0.62, false),
    row(3, 'DDD', 'AAA', 0.75, false),
    ...Array.from({ length: 7 }, (_, i) => row(10 + i, 'AAA', 'BBB', 0.7, true)),
    row(30, 'AAA', 'BBB', 0.7, null),
    ...Array.from({ length: 8 }, (_, i) => row(40 + i, 'CCC', 'BBB', 0.5, true)),
  ];
  const ledger = { schema_version: 1 as const, sport: 'nba', season: '2026-27', generated_at: '2026-12-09T00:00:00Z', rows } as never;

  it('is hidden below the minimum and shown at it', async () => {
    const ui = await import('../../components/fo-shared');
    expect(ui.MODEL_VS_REALITY_MIN_GAMES).toBe(10);
    expect(ui.modelVsReality(ledger, 'AAA')?.games).toBe(10);
    expect(ui.modelVsReality(ledger, 'CCC')).toBeNull();
  });

  it('renders totals, the reading, the kind label and linked misses', async () => {
    const React = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const ui = await import('../../components/fo-shared');
    const stats = ui.modelVsReality(ledger, 'AAA')!;
    const html = renderToStaticMarkup(
      React.createElement(ui.ModelVsRealitySection, {
        stats,
        teamName: 'Test Hawks',
        gameHref: (id: string) => `/matchups?game=${id}`,
      }),
    );
    expect(html).toContain('data-testid="model-vs-reality-expected">6.7<');
    expect(html).toContain('data-testid="model-vs-reality-actual">8<');
    expect(html).toContain(
      'The model made the Test Hawks the pick in 2 games they lost, and picked their opponent in 1 game they won.',
    );
    expect(html).toContain('Forecasts published before each game · 10 finished games');
    const misses = [...html.matchAll(/data-testid="model-vs-reality-miss" data-game-id="([^"]+)"/g)].map((m) => m[1]);
    expect(misses).toEqual(['g1', 'g3', 'g2']);
    expect(html).toContain('href="/matchups?game=g1"');
    expect(html).not.toMatch(/\b(bet|bets|betting|wager|odds|underdog|favou?rite)\b/i);
  });

  it('labels backtest figures as hindsight and handles a perfect record', async () => {
    const ui = await import('../../components/fo-shared');
    const bt = Array.from({ length: 10 }, (_, i) => row(100 + i, 'EEE', 'FFF', 0.8, true, 'backtest'));
    const stats = ui.modelVsReality({ ...(ledger as object), rows: bt } as never, 'EEE')!;
    expect(stats.kind).toBe('backtest');
    expect(ui.modelVsRealityKindLabel(stats)).toMatch(/^Backtest, rebuilt after the games, so read as hindsight/);
    expect(ui.modelVsRealityReading(stats, 'Test Elks')).toBe("The model's pick won all 10 of these games.");
    expect(ui.expectedWinsSentence(stats, 'Test Elks')).toBe('The Test Elks have won 2.0 more games than the model expected.');
  });

  it('TeamPageLayout keeps the fixed order and renders other ids after it, in the order given', async () => {
    const React = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const ui = await import('../../components/fo-shared');
    const s = (id: string) => ({ id, title: id, content: React.createElement('p', null, id) });
    const html = renderToStaticMarkup(
      React.createElement(ui.TeamPageLayout, {
        team: 'AAA',
        teamName: 'Test Hawks',
        sections: [s('shot-defence'), s('model-vs-reality'), s('clutch'), s('rotations'), s('standing'),
          { id: 'cap', title: 'cap', content: null }],
      }),
    );
    const ids = [...html.matchAll(/data-testid="team-section-([a-z-]+)"/g)].map((m) => m[1]);
    expect(ids).toEqual(['standing', 'rotations', 'model-vs-reality', 'shot-defence', 'clutch']);
  });
});
