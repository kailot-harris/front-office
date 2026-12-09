/**
 * Team page "Model vs reality" section (SB-7, front-office#300).
 *
 * Shows one team's expected wins (the model's win chances added up) against its actual
 * wins, a one-line reading of the games that went against the model's pick, and the
 * biggest of those misses, each linking to the game. Every figure comes from
 * `modelVsReality()` in ledgerStats.ts; this file only formats them.
 *
 * The page passes the section only when `modelVsReality()` returns data (at least
 * MODEL_VS_REALITY_MIN_GAMES finished games); below that the section is absent, so this
 * component never renders an empty or "not enough games" state. Put it in the
 * TeamPageLayout slot with id 'model-vs-reality'.
 *
 * The component is `ModelVsRealitySection` (the figures type `ModelVsReality` is ledgerStats.ts's).
 * No hooks, so it renders in a server component (static export) as well as a client one.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import Link from 'next/link';
import type { ReactNode } from 'react';
import { pickWasWrong, winsAboveExpected, type ModelVsReality as ModelVsRealityStats } from './ledgerStats';

export interface ModelVsRealitySectionProps {
  /** `modelVsReality(ledger, team)`; the page leaves the section out when that is null. */
  stats: ModelVsRealityStats;
  /** Display name, used in the reading line, e.g. "Boston Celtics". */
  teamName: string;
  /** App-relative link to one game's detail (Link adds the basePath), e.g. id => `/matchups?game=${id}`. */
  gameHref: (gameId: string) => string;
  /** How to show an opponent; defaults to its code. */
  teamLabel?: (team: string) => ReactNode;
}

const MVR_CSS = `
.fo-mvr{display:flex;flex-direction:column;gap:var(--fo-space-3);font-size:var(--fo-text-sm);color:var(--fo-text)}
.fo-mvr p{margin:0}
.fo-mvr-kind{align-self:flex-start;border:1px solid var(--fo-border);border-radius:var(--fo-radius-sm);
  padding:2px var(--fo-space-2);font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
.fo-mvr-kind[data-kind="backtest"]{border-color:var(--fo-warning);color:var(--fo-warning)}
.fo-mvr-stats{display:flex;flex-wrap:wrap;gap:var(--fo-space-3);margin:0}
.fo-mvr-stat{min-width:8rem;border:1px solid var(--fo-border);border-radius:var(--fo-radius);background:var(--fo-surface);
  padding:var(--fo-space-2) var(--fo-space-3)}
.fo-mvr-stat dt{font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
.fo-mvr-stat dd{margin:0;font-family:var(--fo-font-mono);font-size:var(--fo-text-lg);font-weight:var(--fo-weight-bold)}
.fo-mvr-muted{color:var(--fo-text-muted)}
.fo-mvr h3{margin:var(--fo-space-2) 0 0;font-size:var(--fo-text-base);font-weight:var(--fo-weight-bold)}
.fo-mvr ol{margin:0;padding:0;list-style:none;display:flex;flex-direction:column;gap:var(--fo-space-1)}
.fo-mvr li{display:flex;flex-wrap:wrap;align-items:baseline;gap:var(--fo-space-2);padding:var(--fo-space-1) 0;
  border-top:1px solid var(--fo-border)}
.fo-mvr-date{font-family:var(--fo-font-mono);font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
.fo-mvr-result{font-weight:var(--fo-weight-bold)}
.fo-mvr-link{margin-left:auto;color:var(--fo-link, var(--fo-accent-text));text-decoration:underline;text-underline-offset:2px}
`;

const plural = (n: number, one: string, many: string): string => `${n} ${n === 1 ? one : many}`;
const pct = (p: number): string => `${Math.round(p * 100)}%`;

/** The line under the totals: expected against actual, in words. */
export function expectedWinsSentence(stats: ModelVsRealityStats, teamName: string): string {
  const diff = winsAboveExpected(stats);
  const size = Math.abs(diff).toFixed(1);
  if (size === '0.0') return `The ${teamName} have won as many games as the model expected.`;
  return `The ${teamName} have won ${size} ${diff > 0 ? 'more' : 'fewer'} ${
    size === '1.0' ? 'game' : 'games'
  } than the model expected.`;
}

/** One-line reading of the games that went against the model's pick. */
export function modelVsRealityReading(stats: ModelVsRealityStats, teamName: string): string {
  const parts: string[] = [];
  if (stats.lostAsFavourite > 0) {
    parts.push(`made the ${teamName} the pick in ${plural(stats.lostAsFavourite, 'game', 'games')} they lost`);
  }
  if (stats.wonAsUnderdog > 0) {
    parts.push(`picked their opponent in ${plural(stats.wonAsUnderdog, 'game', 'games')} they won`);
  }
  if (parts.length === 0) return `The model's pick won all ${stats.games} of these games.`;
  return `The model ${parts.join(', and ')}.`;
}

export function modelVsRealityKindLabel(stats: ModelVsRealityStats): string {
  return stats.kind === 'genuine'
    ? `Forecasts published before each game · ${plural(stats.games, 'finished game', 'finished games')}`
    : `Backtest, rebuilt after the games, so read as hindsight · ${plural(stats.games, 'finished game', 'finished games')}`;
}

export function ModelVsRealitySection({ stats, teamName, gameHref, teamLabel }: ModelVsRealitySectionProps): JSX.Element {
  const misses = stats.biggestMisses.filter(pickWasWrong);
  const label = teamLabel ?? ((t: string) => t);
  return (
    <div className="fo-mvr" data-testid="model-vs-reality" data-kind={stats.kind}>
      <style dangerouslySetInnerHTML={{ __html: MVR_CSS }} />
      <span className="fo-mvr-kind" data-kind={stats.kind} data-testid="model-vs-reality-kind">
        {modelVsRealityKindLabel(stats)}
      </span>
      <dl className="fo-mvr-stats">
        <div className="fo-mvr-stat">
          <dt>Expected wins</dt>
          <dd data-testid="model-vs-reality-expected">{stats.expectedWins.toFixed(1)}</dd>
        </div>
        <div className="fo-mvr-stat">
          <dt>Actual wins</dt>
          <dd data-testid="model-vs-reality-actual">{stats.actualWins}</dd>
        </div>
        <div className="fo-mvr-stat">
          <dt>Games</dt>
          <dd>{stats.games}</dd>
        </div>
      </dl>
      <p>{expectedWinsSentence(stats, teamName)}</p>
      <p data-testid="model-vs-reality-reading">{modelVsRealityReading(stats, teamName)}</p>
      <p className="fo-mvr-muted">
        Expected wins add up the model&rsquo;s win chance for the team in each finished game. The pick is the side
        the model gave a 50% chance or more.
      </p>
      {misses.length > 0 ? (
        <>
          <h3>Biggest misses</h3>
          <ol data-testid="model-vs-reality-misses">
            {misses.map((g) => (
              <li key={g.gameId} data-testid="model-vs-reality-miss" data-game-id={g.gameId}>
                <span className="fo-mvr-date">{g.gameDate}</span>
                <span>
                  {g.home ? 'vs' : 'at'} {label(g.opponent)}
                </span>
                <span className="fo-mvr-muted">Model: {pct(g.teamWinProbability)} win chance</span>
                <span className="fo-mvr-result">{g.won ? 'Won' : 'Lost'}</span>
                <Link
                  className="fo-mvr-link"
                  href={gameHref(g.gameId)}
                  aria-label={`Game details: ${g.home ? 'vs' : 'at'} ${g.opponent}, ${g.gameDate}`}
                >
                  Game details
                </Link>
              </li>
            ))}
          </ol>
        </>
      ) : null}
    </div>
  );
}

export default ModelVsRealitySection;
