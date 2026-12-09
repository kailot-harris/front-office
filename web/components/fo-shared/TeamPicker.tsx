'use client';

/**
 * Team picker across sports (front-office#312, MT-1).
 *
 * - Lists each sport's teams from its web/public/data/teams_index.json (published by
 *   MT-2..MT-5, #313-#316). A sport whose file is missing or unreadable shows the short
 *   note "No team list yet" and no error; the other sports still work.
 * - One checkbox per team (checked = followed) and a filter box.
 * - "Your teams" lists followed teams in order, with move up / move down / remove.
 * - Followed state comes from useMyTeams(), so it matches every other tab and sport app.
 *
 * Index files are fetched from the site root: `siteBase` is the sport app's
 * PAGES_BASE_PATH (not its /<sport> basePath), '' when served from the domain root.
 *
 * Styles use only the --fo-* design tokens, in a scoped <style> block.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { useEffect, useId, useMemo, useState } from 'react';
import { FO_SPORTS, loadTeamsIndex, type FoSport, type TeamsIndexEntry } from './myTeams';
import { useMyTeams } from './useMyTeams';

export const FO_SPORT_LABELS: Record<FoSport, string> = { mlb: 'MLB', nba: 'NBA', nfl: 'NFL', wnba: 'WNBA' };

export type TeamsIndexLoader = (sport: FoSport) => Promise<TeamsIndexEntry[]>;

export interface TeamPickerProps {
  /** Site root without the sport, e.g. process.env.PAGES_BASE_PATH ?? ''. */
  siteBase?: string;
  /** Sports to offer, in order. Defaults to all four. */
  sports?: readonly FoSport[];
  /** Override how an index is loaded (tests, or a page that already has the data). */
  loadIndex?: TeamsIndexLoader;
  /** Heading level for the picker's own headings. */
  headingLevel?: 2 | 3 | 4;
}

type Indexes = Partial<Record<FoSport, TeamsIndexEntry[]>>;

const PICKER_CSS = `
.fo-picker{display:flex;flex-direction:column;gap:var(--fo-space-4);color:var(--fo-text);font-family:var(--fo-font-sans)}
.fo-picker h2,.fo-picker h3,.fo-picker h4{margin:0 0 var(--fo-space-2);font-size:var(--fo-text-base);font-weight:var(--fo-weight-bold,700)}
.fo-picker-note{color:var(--fo-text-muted);font-size:var(--fo-text-sm);margin:0}
.fo-picker-filter{min-height:44px;padding:0 var(--fo-space-3);border:1px solid var(--fo-border-strong);
  border-radius:var(--fo-radius);background:var(--fo-surface);color:var(--fo-text);font:inherit}
.fo-picker-mine{list-style:none;margin:0;padding:0;display:flex;flex-direction:column;gap:var(--fo-space-1)}
.fo-picker-mine li{display:flex;align-items:center;gap:var(--fo-space-2)}
.fo-picker-mine .fo-picker-name{flex:1}
.fo-picker button{min-width:44px;min-height:44px;border:1px solid var(--fo-border-strong);border-radius:var(--fo-radius);
  background:transparent;color:var(--fo-text);cursor:pointer;font:inherit}
.fo-picker button:disabled{cursor:default;color:var(--fo-text-faint)}
.fo-picker fieldset{border:1px solid var(--fo-border);border-radius:var(--fo-radius-lg);margin:0;padding:var(--fo-space-3)}
.fo-picker legend{padding:0 var(--fo-space-1);font-weight:var(--fo-weight-bold,700)}
.fo-picker-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(12rem,1fr));gap:var(--fo-space-1)}
.fo-picker-grid label{display:flex;align-items:center;gap:var(--fo-space-2);min-height:44px;cursor:pointer}
.fo-picker-grid input{width:1.1rem;height:1.1rem;accent-color:var(--fo-accent)}
.fo-picker :focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-focus);outline-offset:2px}
`;

export function TeamPicker({ siteBase = '', sports = FO_SPORTS, loadIndex, headingLevel = 2 }: TeamPickerProps): JSX.Element {
  const { teams, isFollowed, toggle, move, unfollow } = useMyTeams();
  const [indexes, setIndexes] = useState<Indexes>({});
  const [query, setQuery] = useState('');
  const filterId = useId();
  const H = `h${headingLevel}` as 'h2' | 'h3' | 'h4';
  const sportsKey = sports.join(',');

  useEffect(() => {
    let live = true;
    const load: TeamsIndexLoader = loadIndex ?? ((s) => loadTeamsIndex(s, siteBase));
    for (const sport of sports) {
      // loadTeamsIndex never rejects; the catch covers a custom loader that does.
      load(sport)
        .catch(() => [] as TeamsIndexEntry[])
        .then((rows) => {
          if (live) setIndexes((prev) => ({ ...prev, [sport]: rows }));
        });
    }
    return () => {
      live = false;
    };
    // sportsKey stands in for the sports array so a new array literal does not reload.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [siteBase, sportsKey, loadIndex]);

  const nameOf = useMemo(() => {
    const map = new Map<string, string>();
    for (const sport of sports) for (const t of indexes[sport] ?? []) map.set(`${sport}:${t.team}`, t.name);
    return (sport: FoSport, team: string) => map.get(`${sport}:${team}`) ?? team;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [indexes, sportsKey]);

  const q = query.trim().toLowerCase();
  const matches = (t: TeamsIndexEntry) =>
    !q || [t.team, t.name, t.short_name ?? ''].some((s) => s.toLowerCase().includes(q));

  return (
    <div className="fo-picker" data-testid="team-picker">
      <style dangerouslySetInnerHTML={{ __html: PICKER_CSS }} />

      <section aria-label="Your teams">
        <H>Your teams</H>
        {teams.length === 0 ? (
          <p className="fo-picker-note">You are not following any teams yet.</p>
        ) : (
          <ol className="fo-picker-mine">
            {teams.map((t, i) => {
              const name = `${nameOf(t.sport, t.team)} (${FO_SPORT_LABELS[t.sport]})`;
              return (
                <li key={`${t.sport}:${t.team}`} data-testid="picker-followed">
                  <span className="fo-picker-name">{name}</span>
                  <button type="button" aria-label={`Move ${name} up`} disabled={i === 0} onClick={() => move(i, i - 1)}>
                    <span aria-hidden="true">{'↑'}</span>
                  </button>
                  <button
                    type="button"
                    aria-label={`Move ${name} down`}
                    disabled={i === teams.length - 1}
                    onClick={() => move(i, i + 1)}
                  >
                    <span aria-hidden="true">{'↓'}</span>
                  </button>
                  <button type="button" aria-label={`Stop following ${name}`} onClick={() => unfollow(t.sport, t.team)}>
                    <span aria-hidden="true">{'×'}</span>
                  </button>
                </li>
              );
            })}
          </ol>
        )}
      </section>

      <section aria-label="Choose teams">
        <H>Choose teams</H>
        <label className="fo-picker-note" htmlFor={filterId}>
          Filter teams
        </label>
        <input
          id={filterId}
          className="fo-picker-filter"
          type="search"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          autoComplete="off"
        />
      </section>

      {sports.map((sport) => {
        const rows = indexes[sport];
        const shown = (rows ?? []).filter(matches);
        return (
          <fieldset key={sport} data-testid={`picker-sport-${sport}`}>
            <legend>{FO_SPORT_LABELS[sport]}</legend>
            {rows === undefined ? (
              <p className="fo-picker-note">Loading teams</p>
            ) : rows.length === 0 ? (
              <p className="fo-picker-note">No team list yet</p>
            ) : shown.length === 0 ? (
              <p className="fo-picker-note">No matching teams</p>
            ) : (
              <div className="fo-picker-grid">
                {shown.map((t) => (
                  <label key={t.team}>
                    <input
                      type="checkbox"
                      checked={isFollowed(sport, t.team)}
                      onChange={() => toggle(sport, t.team)}
                    />
                    <span>{t.name}</span>
                  </label>
                ))}
              </div>
            )}
          </fieldset>
        );
      })}
    </div>
  );
}

export default TeamPicker;
