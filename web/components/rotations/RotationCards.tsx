/**
 * Insight cards slot of /rotations/<team> (NBA_analytics#301, W4). Reads the
 * team's cards file (loaded at build time by lib/rotationsData.ts): up to 9
 * cards in rank order, an "Also passed" list, and, when there are fewer than 9
 * cards, the bar a finding has to clear plus the pairs that are close to the
 * minutes floor (in a drawer that starts closed). A missing file shows
 * ROTATION_DATA_MISSING_MESSAGE.
 *
 * Every card is an Impact finding (NBA_analytics#317): only stats with a better
 * direction are tested and carded. One plain line says so and points to the
 * explorer for the Style stats (usage, shot mix, assist rate). There is no
 * section heading: with a single kind of card, a lone "Impact" heading would
 * only add a level.
 *
 * Every card and list line links to the explorer (W3) on the card's exact
 * split via rotationExplorerHref; next/link adds the basePath.
 */
import React from 'react';
import Link from 'next/link';
import { ChevronDown } from 'lucide-react';
import type {
  RotationCard,
  RotationCardsFile,
  RotationNearQualifying,
  RotationStatKey,
} from '@/lib/types';
import {
  ROTATION_DATA_MISSING_MESSAGE,
  ROTATION_MAX_CARDS,
  ROTATION_STAT_META,
  rotationExplorerHref,
} from '@/lib/rotationsConfig';

export interface RotationCardsProps {
  /** Upper-case team code, e.g. "NYK". */
  team: string;
  /** This team's cards file, or null when it has not been published. */
  cards: RotationCardsFile | null;
}

const linkClass = 'font-medium text-indigo-400 hover:underline';

const round1 = (value: number): number => Math.round(value * 10) / 10;

/** One decimal with an explicit sign: +4.1, -0.9, 0.0. */
export function formatSigned(value: number): string {
  const rounded = round1(value);
  if (rounded === 0) return '0.0';
  return `${rounded > 0 ? '+' : '-'}${Math.abs(rounded).toFixed(1)}`;
}

const formatCount = (value: number): string => Math.round(value).toLocaleString('en-US');

const formatPercent = (q: number): string => `${Math.round(q * 1000) / 10}%`;

const pairLabel = (p: { player_a_name: string; player_b_name: string }): string =>
  `${p.player_a_name} and ${p.player_b_name}`;

/**
 * One plain-language clause per stat, written by hand so each reads naturally.
 * `x` is the absolute adjusted value to one decimal; `up` is true when the
 * adjusted value is positive. Every clause compares the pair together with the
 * minutes when they are not on the floor together (the contract's split).
 */
type StatClause = (team: string, x: string, up: boolean) => string;

/** The one line that says which stats get cards (#317). */
export const ROTATION_CARDS_SCOPE_LINE =
  'Cards cover stats where higher or lower is clearly better. Style stats (usage, shot mix, assist rate) are in the explorer.';

const PP = 'percentage points';
const PER100 = 'points per 100 possessions';

export const ROTATION_STAT_CLAUSES: Record<RotationStatKey, StatClause> = {
  net_rating: (t, x, up) => `${t}'s scoring margin is ${x} ${PER100} ${up ? 'better' : 'worse'}`,
  off_rating: (t, x, up) => `${t} scores ${x} ${up ? 'more' : 'fewer'} ${PER100}`,
  def_rating: (t, x, up) => `${t} allows ${x} ${up ? 'more' : 'fewer'} ${PER100}`,
  ast_rate: (t, x, up) => `${t} assists on ${x} ${PP} ${up ? 'more' : 'fewer'} of its made field goals`,
  ts_pct: (t, x, up) => `${t}'s true shooting % is ${x} ${PP} ${up ? 'higher' : 'lower'}`,
  shot_mix: (t, x, up) => `${t} takes ${x} ${PP} ${up ? 'more' : 'fewer'} of its shots at the rim or from three`,
  tov_rate: (t, x, up) => `${t} turns the ball over on ${x} ${PP} ${up ? 'more' : 'fewer'} of its plays`,
  oreb_rate: (t, x, up) => `${t} grabs ${x} ${PP} ${up ? 'more' : 'fewer'} of its own misses`,
  dreb_rate: (t, x, up) => `${t} grabs ${x} ${PP} ${up ? 'more' : 'fewer'} of its opponents' misses`,
  usage: (t, x, up) => `the two players' combined share of ${t}'s plays is ${x} ${PP} ${up ? 'higher' : 'lower'}`,
  opp_efg_pct: (t, x, up) =>
    `${t}'s opponents' effective field goal % is ${x} ${PP} ${up ? 'higher' : 'lower'}`,
};

/**
 * The card's plain-language sentence, from the per-stat clause above:
 * "With A and B on the floor together, <clause> than when they aren't (adjusted)."
 * A value that rounds to zero reads "about the same".
 */
export function rotationCardSentence(team: string, card: RotationCard): string {
  const lead = `With ${pairLabel(card)} on the floor together,`;
  const rounded = round1(card.adjusted);
  if (rounded === 0) {
    return `${lead} ${team}'s ${ROTATION_STAT_META[card.stat].name} is about the same as when they aren't (adjusted).`;
  }
  const clause = ROTATION_STAT_CLAUSES[card.stat](team, Math.abs(rounded).toFixed(1), rounded > 0);
  return `${lead} ${clause} than when they aren't (adjusted).`;
}

/** "adjusted +x (raw +y) <unit>" */
export function adjustedRawText(card: RotationCard): string {
  return `adjusted ${formatSigned(card.adjusted)} (raw ${formatSigned(card.raw)}) ${ROTATION_STAT_META[card.stat].unit}`;
}

/** The floors of the stats that can become cards (Impact only, #317). */
function floorText(floors: RotationCardsFile['floors']): string {
  const values = (Object.keys(floors) as RotationStatKey[])
    .filter((stat) => ROTATION_STAT_META[stat].category === 'impact')
    .map((stat) => floors[stat]);
  const min = Math.min(...values);
  const max = Math.max(...values);
  return min === max
    ? `${formatCount(min)} shared minutes`
    : `${formatCount(min)} to ${formatCount(max)} shared minutes (depending on the stat)`;
}

function InsightCard({ team, card, fdrQ }: { team: string; card: RotationCard; fdrQ: number }) {
  const meta = ROTATION_STAT_META[card.stat];
  return (
    <li
      className="rounded-lg border border-slate-800 bg-surface-raised/60 p-3 space-y-2"
      data-testid="rotation-card"
      data-rank={card.rank}
      data-stat={card.stat}
    >
      <p className="text-sm text-slate-100" data-testid="rotation-card-sentence">
        {rotationCardSentence(team, card)}
      </p>
      <p className="text-base font-semibold text-slate-100" data-testid="rotation-card-figures">
        {adjustedRawText(card)}
      </p>
      <dl className="grid grid-cols-2 gap-x-4 gap-y-1 text-xs text-slate-300">
        <div>
          <dt className="text-slate-400">Shared minutes</dt>
          <dd data-testid="rotation-card-minutes">{formatCount(card.minutes)}</dd>
        </div>
        <div>
          <dt className="text-slate-400">Possessions</dt>
          <dd data-testid="rotation-card-possessions">{formatCount(card.possessions)}</dd>
        </div>
        <div className="col-span-2">
          <dt className="text-slate-400">Bootstrap interval (adjusted)</dt>
          <dd data-testid="rotation-card-interval">
            {formatSigned(card.interval_low)} to {formatSigned(card.interval_high)}
          </dd>
        </div>
      </dl>
      {card.passed_fdr && (
        <p className="text-xs text-slate-300" data-testid="rotation-card-check">
          Passed the multiple-test check (Benjamini-Hochberg, {formatPercent(fdrQ)}).
        </p>
      )}
      <p className="text-sm">
        <Link href={rotationExplorerHref(team, card.explorer)} className={linkClass}>
          Open this split in the explorer
          <span className="sr-only">{`: ${pairLabel(card)}, ${meta.name}`}</span>
        </Link>
      </p>
    </li>
  );
}

/** "47 pairings" / "1 pairing": the count in the drawer's summary. */
export function nearQualifyingCountText(n: number): string {
  return `${n.toLocaleString('en-US')} ${n === 1 ? 'pairing' : 'pairings'}`;
}

function NearQualifyingList({ items }: { items: RotationNearQualifying[] }) {
  return (
    <ul className="list-disc pl-5 space-y-1 text-sm text-slate-300" data-testid="rotation-near-qualifying">
      {items.map((n) => (
        <li key={`${n.player_a_id}-${n.player_b_id}-${n.stat}`}>
          {`${pairLabel(n)}, ${ROTATION_STAT_META[n.stat].name}: ${formatCount(n.minutes)} shared minutes, within ${formatCount(Math.ceil(n.minutes_needed))} minutes of qualifying`}
        </li>
      ))}
    </ul>
  );
}

/**
 * "Close to qualifying" as a native drawer, closed by default: a team can
 * have dozens of near-qualifying pairs and no cards, and an open list would
 * fill the page. With no pairs there is nothing to open, so the plain heading
 * and a one-line message are shown instead of an empty drawer.
 */
function NearQualifyingDrawer({ items }: { items: RotationNearQualifying[] }) {
  if (items.length === 0) {
    return (
      <>
        <h4 className="text-sm font-semibold text-slate-100">Close to qualifying</h4>
        <p className="text-sm text-slate-400" data-testid="rotation-near-qualifying-none">
          No pair is close to the minutes floor yet.
        </p>
      </>
    );
  }
  return (
    <details
      className="group rounded-xl border border-slate-800 bg-surface/60 overflow-hidden"
      data-testid="rotation-near-qualifying-drawer"
    >
      <summary className="flex items-center justify-between px-3.5 py-2.5 cursor-pointer select-none text-sm font-semibold text-slate-100 hover:text-slate-200 focus:outline-none focus:ring-2 focus:ring-accent-400">
        <span>{`Close to qualifying (${nearQualifyingCountText(items.length)})`}</span>
        <ChevronDown className="w-4 h-4 text-slate-400 transition-transform group-open:rotate-180" aria-hidden="true" />
      </summary>
      <div className="px-3.5 pb-3 pt-2 border-t border-slate-800/60">
        <NearQualifyingList items={items} />
      </div>
    </details>
  );
}

export function RotationCards({ team, cards }: RotationCardsProps) {
  if (!cards) {
    return (
      <p className="text-sm text-slate-400" data-testid="rotation-cards-missing">
        {ROTATION_DATA_MISSING_MESSAGE}
      </p>
    );
  }

  const code = team.toUpperCase();
  const partial = cards.cards.length < ROTATION_MAX_CARDS;

  return (
    <div className="space-y-4" data-testid="rotation-cards">
      <p className="text-sm text-slate-300">
        {`Pairings whose effect held up after adjusting for the other players on the floor, ${cards.season} season. Adjusted figures come from a ridge model; raw figures are the plain on/off difference. `}
        <Link href="/rotations/methodology" className={linkClass}>
          How these findings are checked
        </Link>
      </p>
      <p className="text-sm text-slate-300" data-testid="rotation-cards-scope">
        {ROTATION_CARDS_SCOPE_LINE}
      </p>

      {cards.cards.length > 0 && (
        <ol aria-label="Insight cards" className="grid grid-cols-1 gap-3 lg:grid-cols-3">
          {cards.cards.map((card) => (
            <InsightCard key={`${card.rank}-${card.stat}`} team={code} card={card} fdrQ={cards.fdr_q} />
          ))}
        </ol>
      )}

      {cards.also_passed.length > 0 && (
        <div className="space-y-2">
          <h3 className="text-base font-semibold text-slate-100">Also passed</h3>
          <ul className="space-y-1 text-sm" data-testid="rotation-also-passed">
            {cards.also_passed.map((card) => (
              <li key={`${card.rank}-${card.stat}`}>
                <Link href={rotationExplorerHref(code, card.explorer)} className={linkClass}>
                  {`${pairLabel(card)}: ${ROTATION_STAT_META[card.stat].name}, ${adjustedRawText(card)}, ${formatCount(card.minutes)} minutes`}
                </Link>
              </li>
            ))}
          </ul>
        </div>
      )}

      {partial && (
        <div className="space-y-2" data-testid="rotation-cards-bar">
          <h3 className="text-base font-semibold text-slate-100">
            {cards.cards.length === 0 ? 'No findings have passed the bar yet' : 'About the bar'}
          </h3>
          {cards.unavailable_reason && (
            <p className="text-sm text-slate-300" data-testid="rotation-unavailable-reason">
              {cards.unavailable_reason}
            </p>
          )}
          <p className="text-sm text-slate-300" data-testid="rotation-bar-text">
            {`A finding becomes a card only with at least ${floorText(cards.floors)} for the pair, a bootstrap interval that excludes zero, and a pass on the multiple-test check (Benjamini-Hochberg) at ${formatPercent(cards.fdr_q)} across all of ${code}'s pair and Impact-stat tests. Up to ${ROTATION_MAX_CARDS} cards are shown.`}
          </p>
          <NearQualifyingDrawer items={cards.near_qualifying} />
        </div>
      )}
    </div>
  );
}
