'use client';

/**
 * League leaders panel at the top of /players (MLB-Analytics#163).
 *
 * Cards grouped as Batting and Pitching. Each card shows the top 3 and expands
 * to the top 10; one position/role filter (All, IF, OF, C / DH, Starters,
 * Relievers) applies to every card. Every number comes from player_leaders.json;
 * nothing is computed or filled in here.
 *
 * Score views (front-office#385, ScoreViewContext): the raw view (default) renders
 * exactly as before the switcher, with no score text, marker or tooltip. The
 * percentile view adds the published position percentile beside each value, the
 * z view the position z ("z +2.87"), each in the shared tooltip with the outlier
 * marker for |z| >= 2 within the position group. In those two views, early-read
 * cards grey the value and say "early read"; hidden cards show the value only.
 *
 * Tooltips are deferred per card: until a card nears the viewport, or is focused or
 * hovered, it shows a static stand-in with the same text.
 */
import React, { useState } from 'react';
import Link from 'next/link';
import type {
  LeaderCard,
  LeaderFormat,
  LeaderPositionKey,
  PlayerLeadersPayload,
} from '@/lib/playerLeadersTypes';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import {
  OutlierMarker,
  StandardScoreTooltip,
  percentileOrdinal,
  showsOutlierMarker,
  standardScoreDisplay,
  type StandardScoreData,
  type StandardScoresBlock,
} from '@/components/fo-shared';
import { showsZ, useNearViewport, useScoreView, zText, type ScoreView } from '@/components/fo-shared/ScoreViewContext';
import { leaderScore } from '@/lib/standardScoreDisplay';
import type { LeaderRow } from '@/lib/playerLeadersTypes';

const COLLAPSED = 3;

export function formatLeaderValue(value: number, format: LeaderFormat): string {
  if (!Number.isFinite(value)) return '—';
  switch (format) {
    case 'avg':
      return value.toFixed(3).replace(/^0(?=\.)/, '');
    case 'era':
      return value.toFixed(2);
    case 'ip': {
      const whole = Math.floor(value + 1e-9);
      const outs = Math.round((value - whole) * 3);
      return outs >= 3 ? `${whole + 1}.0` : `${whole}.${outs}`;
    }
    case 'pct':
      return `${(value * 100).toFixed(1)}%`;
    case 'int':
      return Math.round(value).toLocaleString('en-US');
    default:
      return value.toFixed(2);
  }
}

function formatSample(n: number): string {
  return Number.isInteger(n)
    ? n.toLocaleString('en-US')
    : n.toLocaleString('en-US', { maximumFractionDigits: 1 });
}

/** The visible score text beside a value: "early read", the ordinal or the z, and the marker. */
function LeaderScoreText({ data, view }: { data: StandardScoreData; view: Exclude<ScoreView, 'raw'> }) {
  const state = standardScoreDisplay(data);
  if (state === 'early_read') {
    return (
      <span data-testid="leader-early-read" className="text-[11px] text-fo-muted">
        early read
      </span>
    );
  }
  if (state !== 'ranked') return null;
  const marker = showsOutlierMarker(data) ? (
    <OutlierMarker z={data.z} peerLabel={data.peerLabel} outlierAbsZ={data.outlierAbsZ} compact withStyles={false} />
  ) : null;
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
 * The score part of one leader row in the percentile and z views: the text inside the
 * shared tooltip once the card is live, a static stand-in (same text, no button) before.
 */
function LeaderScore({
  row,
  card,
  block,
  view,
  live,
}: {
  row: LeaderRow;
  card: LeaderCard;
  block: StandardScoresBlock | null;
  view: Exclude<ScoreView, 'raw'>;
  live: boolean;
}) {
  const data = leaderScore(row, card, block);
  const state = standardScoreDisplay(data);
  if (state === 'value') return null;
  if (view === 'z' && state === 'ranked' && !showsZ(data)) return null;
  const text = <LeaderScoreText data={data} view={view} />;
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
  const scored = view !== 'raw';
  const earlyRead = scored && block?.stats?.[card.key]?.status === 'early_read';
  // Tooltips only once the card nears the viewport or is focused or hovered (not in raw view).
  const { ref, live, activate } = useNearViewport<HTMLElement>('200px 0px');
  const [expanded, setExpanded] = useState(false);
  const rows = card.leaders[position] ?? [];
  const shown = expanded ? rows : rows.slice(0, COLLAPSED);
  const empty = rows.length === 0;
  const listId = `leaders-${card.key}-list`;

  return (
    <section
      ref={ref}
      onFocus={scored ? activate : undefined}
      onMouseEnter={scored ? activate : undefined}
      data-testid={`leader-card-${card.key}`}
      data-status={card.status}
      data-score-status={scored ? (block?.stats?.[card.key]?.status ?? 'none') : undefined}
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
        <span data-testid="leader-through" className="shrink-0 text-[11px] text-slate-400">
          {card.through_date ? `Through ${card.through_date}` : 'Through date unavailable'}
        </span>
      </header>

      {card.noise_note && card.noise_note_text && (
        <p data-testid="leader-noise-note" className="text-[11px] text-amber-300/90">
          {card.noise_note_text}
        </p>
      )}

      {empty ? (
        <div data-testid="leader-empty" className="text-sm text-slate-300 py-2">
          <p className="font-semibold">
            {card.status === 'ok' ? 'No qualified players in this filter' : 'Not enough games yet'}
          </p>
          {card.status !== 'ok' && card.null_reason && (
            <p className="text-[11px] text-slate-400 mt-1">{card.null_reason}</p>
          )}
        </div>
      ) : (
        <>
          <ol id={listId} className="text-sm divide-y divide-slate-800/70">
            {shown.map((r) => (
              <li
                key={r.player_id}
                data-testid="leader-row"
                className="flex items-center gap-2 py-1"
                title={`${formatSample(r.sample)} ${card.unit_label} (needed ${formatSample(r.required)})`}
              >
                <span className="w-6 text-right tabular-nums text-slate-400">{r.rank}</span>
                <span className="flex-1 truncate text-slate-100">
                  {/* player_id here is the MLBAM id; PlayerName maps it to the panel's id. */}
                  <PlayerName
                    mlbamId={r.player_id}
                    playerType={card.group === 'pitching' ? 'Pitcher' : 'Batter'}
                    name={r.player}
                  />
                  <span className="ml-1 text-[11px] text-slate-400">
                    {r.team}
                    {r.position ? ` · ${r.position}` : ''}
                  </span>
                </span>
                <span
                  data-testid={scored ? 'leader-value' : undefined}
                  className={`tabular-nums font-semibold ${earlyRead ? 'text-fo-muted' : 'text-sky-300'}`}
                >
                  {formatLeaderValue(r.value, card.format)}
                </span>
                {scored && <LeaderScore row={r} card={card} block={block} view={view} live={live} />}
              </li>
            ))}
          </ol>
          {rows.length > COLLAPSED && (
            <button
              type="button"
              aria-expanded={expanded}
              aria-controls={listId}
              onClick={() => setExpanded((v) => !v)}
              className="self-start text-xs font-semibold text-sky-400 hover:text-sky-300"
            >
              {expanded ? 'Show top 3' : `Show top ${Math.min(rows.length, 10)}`}
            </button>
          )}
        </>
      )}
      <p className="text-[11px] text-slate-400 mt-auto">
        Minimum: {card.minimum_full_season.toLocaleString('en-US')} {card.unit_label} over a full season, scaled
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
  const block = data.standard_scores ?? null;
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
        <div role="group" aria-label="Filter leaders by position or role" className="flex flex-wrap gap-1">
          {data.position_filters.map((p) => (
            <button
              key={p.key}
              type="button"
              aria-pressed={position === p.key}
              data-testid={`leader-filter-${p.key}`}
              onClick={() => setPosition(p.key)}
              className={`px-3 py-1 rounded-full text-xs font-semibold border ${
                position === p.key
                  ? 'bg-sky-500/20 text-sky-300 border-sky-500/40'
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
          The small figure beside a value is its {view === 'z' ? 'z-score' : 'percentile'} among players in the same
          position group (IF, OF or C/DH; SP or RP), {block.season}, counting every player past the stat&rsquo;s
          reliability minimum, not only the qualifiers shown. Open it for the {view === 'z' ? 'percentile' : 'z-score'},
          the league line and the sample. Grey values marked &ldquo;early read&rdquo; are not stable enough to rank yet.{' '}
          <Link
            href="/methodology/#percentiles"
            className="text-sky-400 hover:text-sky-300 underline underline-offset-2"
          >
            How percentiles work
          </Link>
        </p>
      )}

      {data.groups.map((g) => {
        const cards = data.cards.filter((c) => c.group === g.key);
        if (!cards.length) return null;
        return (
          <div key={g.key} data-testid={`leader-group-${g.key}`} className="space-y-2">
            <h3 className="text-xs font-bold tracking-wide text-slate-400">{g.label}</h3>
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
                    {row.minimum_full_season.toLocaleString('en-US')} {row.unit_label}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          <p>{m.nulls}</p>
          <p className="text-slate-400">
            Minimums from <code>config.R</code> and the MLB leader reliability study, source commit{' '}
            <code>{m.study_source_commit.slice(0, 12)}</code>.
          </p>
        </div>
      </details>
    </section>
  );
}
