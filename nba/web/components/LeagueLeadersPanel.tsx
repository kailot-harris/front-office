'use client';

/**
 * League leaders panel at the top of /players (NBA_analytics#254).
 *
 * Cards grouped as scoring, shooting, playmaking, rebounding, defense and impact.
 * Each card shows the top 3 and expands to the top 10; one position filter
 * (All, Guards, Forwards, Centers) applies to every card. Every number comes
 * from player_leaders.json; nothing is computed or filled in here.
 *
 * Score views (front-office#383, ScoreViewContext): in the raw view (default) each row
 * shows its value as before, plus the shared outlier marker for |z| >= 2 among players at
 * the same position; no tooltip is mounted. The percentile view adds the published
 * position percentile beside the value, the z view the position z ("z +2.87"), each in
 * the shared tooltip. Early-read cards grey the value and say "early read" in every
 * view; hidden cards show the value only.
 *
 * Tooltips are deferred per card: until a card nears the viewport, or is focused or
 * hovered, it shows a static stand-in with the same text (one <style> block per tooltip
 * made 42 of them slow the page down).
 *
 * RAPM cards follow the owner's reliability rule (2026-12-09; front-office#451): ranked
 * only at split-half agreement of 0.7 or more; 0.5 to 0.7 greyed, unranked and labelled
 * "early read" with the sample; below 0.5, or with no study figure, no rows at all
 * (leaderCardReliability in lib/standardScoreDisplay). A card with no through date
 * shows no date corner (front-office#450). Row values and tooltip values use one formatter
 * (formatStatValue), so they always round the same way.
 */
import React, { useState } from 'react';
import Link from 'next/link';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import type {
  LeaderCard,
  LeaderFormat,
  LeaderPositionKey,
  PlayerLeadersPayload,
} from '@/lib/playerLeadersTypes';
import {
  OutlierMarker,
  StandardScoreTooltip,
  formatStatValue,
  percentileOrdinal,
  showsOutlierMarker,
  standardScoreDisplay,
  type StandardScoreData,
  type StandardScoresBlock,
} from '@/components/fo-shared';
import { showsZ, useNearViewport, useScoreView, zText, type ScoreView } from '@/components/fo-shared/ScoreViewContext';
import {
  leaderCardReliability,
  leaderDisplayRank,
  leaderScore,
  positionHeaderLabel,
  type LeaderRowWithScores,
  type PlayerLeadersWithScores,
} from '@/lib/standardScoreDisplay';

const COLLAPSED = 3;

/**
 * A row's displayed value. Uses the shared formatter the tooltip uses (formatStatValue,
 * same digits: 1, RAPM 2), so a row and its tooltip never round differently
 * (front-office#451: 1.95 steals showed as 1.9 in the row and 2.0 in the tooltip).
 */
export function formatLeaderValue(value: number, format: LeaderFormat): string {
  if (!Number.isFinite(value)) return '—';
  switch (format) {
    case 'pct':
      return `${formatStatValue(value * 100, 1)}%`;
    case 'rate':
      return `${formatStatValue(value, 1)}%`;
    case 'rapm':
      return `${value > 0 ? '+' : ''}${formatStatValue(value, 2)}`;
    default:
      return formatStatValue(value, 1);
  }
}

const HIDDEN_FALLBACK =
  'Hidden: not stable enough to show at season sample sizes (split-half agreement below 0.5 in the reliability study, or no figure yet).';

function formatSample(n: number): string {
  return Number.isInteger(n) ? n.toLocaleString('en-US') : n.toLocaleString('en-US', { maximumFractionDigits: 1 });
}

/** The visible score text beside a value: "early read", the ordinal or the z, and the marker. */
function LeaderScoreText({ data, view }: { data: StandardScoreData; view: ScoreView }) {
  const state = standardScoreDisplay(data);
  if (state === 'early_read') {
    return (
      <span data-testid="leader-early-read" className="text-[11px] text-fo-muted whitespace-nowrap">
        early read
        {typeof data.sample === 'number' && Number.isFinite(data.sample) && (
          <>
            {' · '}
            <span data-testid="leader-early-read-sample" className="tabular-nums">
              {formatSample(data.sample)}
            </span>
            {data.sampleUnit ? <span className="sr-only"> {data.sampleUnit}</span> : null}
          </>
        )}
      </span>
    );
  }
  if (state !== 'ranked') return null;
  const marker = showsOutlierMarker(data) ? (
    <OutlierMarker z={data.z} peerLabel={data.peerLabel} outlierAbsZ={data.outlierAbsZ} compact withStyles={false} />
  ) : null;
  if (view === 'raw') return marker;
  if (view === 'z') {
    if (!showsZ(data)) return null;
    return (
      <>
        <span data-testid="leader-z" className="text-[11px] tabular-nums text-fo-muted">
          {zText(data.z)}
        </span>
        {marker}
      </>
    );
  }
  return (
    <>
      <span data-testid="leader-percentile" className="text-[11px] tabular-nums text-fo-muted">
        {percentileOrdinal(data.percentile)}
        <span className="sr-only"> percentile</span>
      </span>
      {marker}
    </>
  );
}

/**
 * The score part of one leader row. Raw view: marker or "early read" only, no tooltip.
 * Percentile and z views: the same text inside the shared tooltip once the card is live,
 * a static stand-in (same text, no button) before that.
 */
function LeaderScore({
  row,
  card,
  block,
  view,
  live,
}: {
  row: LeaderRowWithScores;
  card: LeaderCard;
  block: StandardScoresBlock | null;
  view: ScoreView;
  live: boolean;
}) {
  const data = leaderScore(row, card, block);
  const state = standardScoreDisplay(data);
  if (state === 'value') return null;
  if (view === 'z' && state === 'ranked' && !showsZ(data)) return null;
  const text = <LeaderScoreText data={data} view={view} />;
  if (view === 'raw') return text;
  if (!live) {
    return (
      <span className="inline-flex items-center gap-2" data-testid="leader-score-static">
        {text}
      </span>
    );
  }
  return (
    <StandardScoreTooltip {...data} testId="leader-score">
      {text}
    </StandardScoreTooltip>
  );
}

function LeaderCardView({
  card,
  position,
  block,
  view,
}: {
  card: LeaderCard;
  position: LeaderPositionKey;
  block: StandardScoresBlock | null;
  view: ScoreView;
}) {
  const reliability = leaderCardReliability(card, block);
  const earlyRead = reliability === null ? block?.stats?.[card.key]?.status === 'early_read' : reliability === 'early_read';
  const hidden = reliability === 'hidden';
  // Tooltips only once the card nears the viewport or is focused or hovered (not in raw view).
  const { ref, live, activate } = useNearViewport<HTMLElement>('200px 0px');
  const [expanded, setExpanded] = useState(false);
  // Below the bar: no rows, even if an older file still lists some.
  const rows = hidden ? [] : (card.leaders[position] ?? []);
  const shown = expanded ? rows : rows.slice(0, COLLAPSED);
  const empty = rows.length === 0;
  const listId = `leaders-${card.key}-list`;

  return (
    <section
      ref={ref}
      onFocus={view === 'raw' ? undefined : activate}
      onMouseEnter={view === 'raw' ? undefined : activate}
      data-testid={`leader-card-${card.key}`}
      data-status={card.status}
      data-score-status={block?.stats?.[card.key]?.status ?? 'none'}
      className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex flex-col gap-2"
      aria-labelledby={`leaders-${card.key}-title`}
    >
      <header className="flex items-start justify-between gap-2">
        <h4 id={`leaders-${card.key}-title`} className="text-sm font-bold text-white">
          {card.label}
          {card.lower_is_better && (
            <span className="ml-1 text-[11px] font-normal text-slate-400">(lowest leads)</span>
          )}
        </h4>
        {card.through_date ? (
          <span data-testid="leader-through" className="shrink-0 text-[11px] text-slate-400">
            Through {card.through_date}
          </span>
        ) : null}
      </header>

      {card.noise_note && card.noise_note_text && !hidden && (
        <p data-testid="leader-noise-note" className="text-[11px] text-amber-300/90">
          {card.noise_note_text}
        </p>
      )}

      {reliability !== null && reliability !== 'ranked' && (
        <p data-testid="leader-reliability-note" className="text-[11px] text-fo-muted">
          {card.reliability_note || (hidden ? HIDDEN_FALLBACK : 'Early read: not stable enough to rank yet.')}
        </p>
      )}

      {hidden ? (
        <div data-testid="leader-hidden" className="text-sm text-slate-300 py-2">
          <p className="font-semibold">Not shown: below the reliability bar</p>
        </div>
      ) : empty ? (
        <div data-testid="leader-empty" className="text-sm text-slate-300 py-2">
          <p className="font-semibold">Not enough games yet</p>
          {card.status !== 'ok' && card.null_reason && (
            <p className="text-[11px] text-slate-400 mt-1">{card.null_reason}</p>
          )}
        </div>
      ) : (
        <>
          <ol id={listId} className="text-sm divide-y divide-slate-800/70">
            {shown.map((r) => {
              const rank = leaderDisplayRank(card, r, block);
              return (
                <li
                  key={r.player_id}
                  data-testid="leader-row"
                  className="flex items-center gap-2 py-1"
                  title={`${formatSample(r.sample)} ${card.unit_label} (needed ${formatSample(r.required)})`}
                >
                  <span data-testid="leader-rank" className="w-6 text-right tabular-nums text-slate-400">
                    {rank !== null ? (
                      rank
                    ) : (
                      <>
                        <span aria-hidden="true">–</span>
                        <span className="sr-only">unranked</span>
                      </>
                    )}
                  </span>
                  <span className="flex-1 truncate text-slate-100">
                    <PlayerName id={r.player_id} name={r.player} />
                    <span className="ml-1 text-[11px] text-slate-400">
                      {r.team}
                      {r.position ? ` · ${r.position}` : ''}
                    </span>
                  </span>
                  <span
                    data-testid="leader-value"
                    className={`tabular-nums font-semibold ${earlyRead ? 'text-fo-muted' : 'text-orange-300'}`}
                  >
                    {formatLeaderValue(r.value, card.format)}
                  </span>
                  <LeaderScore row={r} card={card} block={block} view={view} live={live} />
                </li>
              );
            })}
          </ol>
          {rows.length > COLLAPSED && (
            <button
              type="button"
              aria-expanded={expanded}
              aria-controls={listId}
              onClick={() => setExpanded((v) => !v)}
              className="self-start text-xs font-semibold text-orange-400 hover:text-orange-300"
            >
              {expanded ? 'Show top 3' : `Show top ${Math.min(rows.length, 10)}`}
            </button>
          )}
        </>
      )}
      <p data-testid="leader-minimum" className="text-[11px] text-slate-500 mt-auto">
        {card.minimum_rule === 'share_of_team_games' ? (
          <>
            Minimum: played in {card.minimum_share_pct ?? 70}% of team games
            {card.minimum_minutes_full_season
              ? ` and ${card.minimum_minutes_full_season.toLocaleString('en-US')} minutes over a full season, scaled`
              : ''}
          </>
        ) : (
          <>
            Minimum: {card.minimum_full_season.toLocaleString('en-US')} {card.unit_label}
            {card.minimum_minutes_full_season
              ? ` and ${card.minimum_minutes_full_season.toLocaleString('en-US')} minutes`
              : ''}{' '}
            over a full season, scaled
          </>
        )}
      </p>
    </section>
  );
}

export function LeagueLeadersPanel({ data }: { data: PlayerLeadersPayload | null }) {
  const [position, setPosition] = useState<LeaderPositionKey>('all');
  const { view } = useScoreView();

  if (!data) {
    return (
      <section data-testid="league-leaders" className="text-sm text-slate-400">
        League leaders are unavailable right now.
      </section>
    );
  }

  const m = data.methods;
  const block = (data as PlayerLeadersWithScores).standard_scores ?? null;
  return (
    <section data-testid="league-leaders" aria-labelledby="league-leaders-title" className="space-y-4">
      <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-3">
        <div>
          <h2 id="league-leaders-title" className="text-xl font-black text-white">
            League Leaders <span className="text-sm font-semibold text-slate-400">{data.season}</span>
          </h2>
          <p className="text-xs text-slate-400">
            Qualified players only. Each card&rsquo;s minimum scales with team games played.
          </p>
        </div>
        <div role="group" aria-label="Filter leaders by position" className="flex gap-1">
          {data.position_filters.map((p) => (
            <button
              key={p.key}
              type="button"
              aria-pressed={position === p.key}
              data-testid={`leader-filter-${p.key}`}
              onClick={() => setPosition(p.key)}
              className={`px-3 py-1 rounded-full text-xs font-semibold border ${
                position === p.key
                  ? 'bg-orange-500/20 text-orange-300 border-orange-500/40'
                  : 'text-slate-300 border-slate-700 hover:border-slate-500'
              }`}
            >
              {p.label}
            </button>
          ))}
        </div>
      </div>
      <p className="text-[11px] text-slate-400">{m.position_note}</p>
      {block && view !== 'raw' && (
        <p data-testid="leader-percentile-note" className="text-[11px] text-slate-400">
          The small figure beside a value is its{' '}
          {view === 'z'
            ? `z-score among players at the same position (G, F or C), ${block.season}`
            : positionHeaderLabel(block.season).replace(/^P/, 'p')}
          ; open it for the {view === 'z' ? 'percentile' : 'z-score'}, the league line and the sample. Grey values marked
          &ldquo;early read&rdquo; are not stable enough to rank yet.{' '}
          <Link
            href="/players/leaders/methodology#standard-scores"
            className="text-orange-400 hover:text-orange-300 underline underline-offset-2"
          >
            How percentiles work
          </Link>
        </p>
      )}
      {block && view === 'raw' && (
        <p data-testid="leader-percentile-note" className="text-[11px] text-slate-400">
          The diamond marks an outlier: |z| &ge; {block.outlier_abs_z} among players at the same position. Grey values
          marked &ldquo;early read&rdquo; are not stable enough to rank yet.
        </p>
      )}

      {data.groups.map((g) => {
        const cards = data.cards.filter((c) => c.group === g.key);
        if (!cards.length) return null;
        return (
          <div key={g.key} data-testid={`leader-group-${g.key}`} className="space-y-2">
            <h3 className="text-xs font-bold text-slate-400">{g.label}</h3>
            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-3">
              {cards.map((c) => (
                <LeaderCardView key={`${c.key}-${position}`} card={c} position={position} block={block} view={view} />
              ))}
            </div>
          </div>
        );
      })}

      <details data-testid="leader-methods" className="text-xs text-slate-300 bg-surface-raised/40 border border-slate-800 rounded-xl p-4">
        <summary className="cursor-pointer font-semibold text-slate-200">How leaders qualify</summary>
        <div className="mt-3 space-y-2">
          <p>{m.scaling_text}</p>
          <p>
            Rule: <code>{m.scaling_rule}</code>
          </p>
          <p>{m.traded_players}</p>
          <p>{m.ranking}</p>
          <p>{m.noise_note}</p>
          <p>{m.sample}</p>
          <p>{m.refresh}</p>
          <table className="w-full max-w-xl text-left">
            <caption className="sr-only">Full-season minimum per stat</caption>
            <thead>
              <tr className="text-slate-400">
                <th scope="col" className="py-1 pr-3 font-semibold">Stat</th>
                <th scope="col" className="py-1 font-semibold">Full-season minimum</th>
              </tr>
            </thead>
            <tbody>
              {m.minimums.map((row) => (
                <tr key={row.key} className="border-t border-slate-800/70">
                  <td className="py-1 pr-3">{row.label}</td>
                  <td className="py-1 tabular-nums">
                    {row.rule === 'share_of_team_games'
                      ? `${m.games_share_pct ?? 70}% of team games (${row.minimum_full_season.toLocaleString('en-US')} of ${m.base_games})`
                      : `${row.minimum_full_season.toLocaleString('en-US')} ${row.unit_label}`}
                    {row.minimum_minutes_full_season
                      ? ` and ${row.minimum_minutes_full_season.toLocaleString('en-US')} minutes`
                      : ''}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          <p>{m.nulls}</p>
          <p className="text-slate-500">
            Per-game cards use the NBA&rsquo;s 70% rule. Attempt, minute and possession minimums are from the leader
            reliability study, source commit <code>{m.study_source_commit.slice(0, 12)}</code>.{' '}
            <Link
              href="/players/leaders/methodology"
              className="text-orange-400 hover:text-orange-300 underline underline-offset-2"
            >
              Full methodology and reliability curves
            </Link>
          </p>
        </div>
      </details>
    </section>
  );
}
