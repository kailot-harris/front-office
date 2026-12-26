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
 *
 * Game windows and filters (leaders windows, owner 2026-12-22): a Games control (All
 * season, the default, or the last 5 / 9 / 18 games, kept in ?window=), a Conference
 * control and a Players control (all or rookies) sit beside Position. In a window view
 * the six windowed stats show that window's card (its own rows, reliability status and
 * note, subtitled "Last N games, through <date>"); every other card keeps its season rows
 * and says "All season only". Conference and Players apply in every view; All season with
 * both at "all" renders card.leaders exactly as before. A filtered list of fewer than 10
 * qualifiers says "N qualify". A file without windows (schema 1) hides the Games control,
 * and one without views or a player table hides Conference and Players.
 */
import React, { Suspense, useEffect, useState } from 'react';
import Link from 'next/link';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import type {
  LeaderCard,
  LeaderConferenceKey,
  LeaderFormat,
  LeaderPlayerGroupKey,
  LeaderPositionKey,
  LeaderRow,
  LeaderWindow,
  LeaderWindowCard,
  LeaderWindowKey,
  LeaderWindowMethods,
  PlayerLeadersPayload,
} from '@/lib/playerLeadersTypes';
import { leaderViewKey, viewRows } from '@/lib/playerLeadersViews';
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
  leaderWindowQualifying,
  leaderWindowScore,
  leaderWindowTooltipData,
  positionHeaderLabel,
  type LeaderWindowScoreContext,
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
  windowCtx,
}: {
  row: LeaderRowWithScores;
  card: LeaderCard;
  block: StandardScoresBlock | null;
  view: ScoreView;
  live: boolean;
  /** Set on a last-N-games card: the tooltip describes the window, not the season. */
  windowCtx: LeaderWindowScoreContext | null;
}) {
  const data = windowCtx ? leaderWindowScore(row, card, block, windowCtx) : leaderScore(row, card, block);
  const tip = windowCtx ? leaderWindowTooltipData(data) : data;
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
    <StandardScoreTooltip {...tip} testId="leader-score">
      {text}
    </StandardScoreTooltip>
  );
}

/** What one card shows in the current Games / Conference / Players / Position choice. */
interface CardSlice {
  rows: LeaderRow[];
  /** Qualifier count of the view the rows come from; null on the unfiltered season list. */
  count: number | null;
  /** The window card shown in place of the season rows, if any. */
  window: { games: number; through_date: string | null; card: LeaderWindowCard } | null;
  /** A window view is on but this card has no window card: season rows, tagged. */
  seasonOnly: boolean;
}

const SHORT_LIST = 10;

function cardSlice(
  data: PlayerLeadersPayload,
  card: LeaderCard,
  win: LeaderWindow | null,
  conf: LeaderConferenceKey,
  group: LeaderPlayerGroupKey,
  position: LeaderPositionKey,
): CardSlice {
  const key = leaderViewKey(conf, group, position);
  const wc = win && win.status === 'open' ? win.cards?.[card.key] : undefined;
  if (win && wc) {
    return {
      rows: viewRows(data, wc, conf, group, position),
      count: wc.views?.[key]?.count ?? 0,
      window: { games: win.games, through_date: win.through_date, card: wc },
      seasonOnly: false,
    };
  }
  const seasonOnly = win !== null;
  // All season, no conference or player filter: exactly the season list as before.
  if (conf === 'all' && group === 'all') return { rows: card.leaders[position] ?? [], count: null, window: null, seasonOnly };
  return { rows: viewRows(data, card, conf, group, position), count: card.views?.[key]?.count ?? 0, window: null, seasonOnly };
}

/**
 * A window card read through the season card's own display: the window's reliability
 * status (no status counts as below the bar) on the card and in the standard-scores
 * block, so ranks, greying and score text follow the window, not the season. An early
 * read with no note of its own takes the game-window study's text (methods.windows),
 * never the season study's.
 */
function windowEffective(
  card: LeaderCard,
  block: StandardScoresBlock | null,
  wc: LeaderWindowCard,
  windowMethods: LeaderWindowMethods | null,
): { card: LeaderCard; block: StandardScoresBlock | null } {
  const status = wc.reliability_status ?? 'hidden';
  const note = wc.note || (status === 'early_read' ? windowMethods?.early_read_text : null) || null;
  const effCard: LeaderCard = { ...card, reliability_status: status, reliability_note: note };
  const meta = block?.stats?.[card.key];
  const effBlock =
    block && meta
      ? ({ ...block, stats: { ...block.stats, [card.key]: { ...meta, status } } } as StandardScoresBlock)
      : block;
  return { card: effCard, block: effBlock };
}

function LeaderCardView({
  card: seasonCard,
  slice,
  block: seasonBlock,
  view,
  windowMethods = null,
}: {
  card: LeaderCard;
  slice: CardSlice;
  block: StandardScoresBlock | null;
  view: ScoreView;
  /** methods.windows: the window rules for the qualifying line and the early-read text. */
  windowMethods?: LeaderWindowMethods | null;
}) {
  const win = slice.window;
  const { card, block } = win
    ? windowEffective(seasonCard, seasonBlock, win.card, windowMethods)
    : { card: seasonCard, block: seasonBlock };
  const qualifying = win ? leaderWindowQualifying(win.games, windowMethods) : null;
  const reliability = leaderCardReliability(card, block);
  const earlyRead = reliability === null ? block?.stats?.[card.key]?.status === 'early_read' : reliability === 'early_read';
  const hidden = reliability === 'hidden';
  // Tooltips only once the card nears the viewport or is focused or hovered (not in raw view).
  const { ref, live, activate } = useNearViewport<HTMLElement>('200px 0px');
  const [expanded, setExpanded] = useState(false);
  // Below the bar: no rows, even if an older file still lists some.
  const rows = hidden ? [] : slice.rows;
  const shown = expanded ? rows : rows.slice(0, COLLAPSED);
  const empty = rows.length === 0;
  const listId = `leaders-${card.key}-list`;
  const windowHidden = win ? `Not stable enough over the last ${win.games} games` : null;
  const windowCtx: LeaderWindowScoreContext | null = win
    ? {
        games: win.games,
        peerCount: Object.fromEntries(
          (['G', 'F', 'C'] as const).flatMap((g) => {
            const c = win.card.views?.[leaderViewKey('all', 'all', g)]?.count;
            return typeof c === 'number' ? [[g, c]] : [];
          }),
        ),
        zType: win.card.z_type ?? null,
      }
    : null;
  // An empty filtered list (or window list) is a count, not a shortage of games.
  const emptyByFilter = slice.count !== null && (win !== null || card.status === 'ok');

  return (
    <section
      ref={ref}
      onFocus={view === 'raw' ? undefined : activate}
      onMouseEnter={view === 'raw' ? undefined : activate}
      data-testid={`leader-card-${card.key}`}
      data-status={card.status}
      data-score-status={block?.stats?.[card.key]?.status ?? 'none'}
      data-window={win ? String(win.games) : 'season'}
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
        {!win && card.through_date ? (
          <span data-testid="leader-through" className="shrink-0 text-[11px] text-slate-400">
            Through {card.through_date}
          </span>
        ) : null}
      </header>

      {win && (
        <p data-testid="leader-window-subtitle" className="-mt-1 text-[11px] text-slate-400">
          Last {win.games} games{win.through_date ? `, through ${win.through_date}` : ''}
        </p>
      )}
      {slice.seasonOnly && (
        <p className="-mt-1">
          <span
            data-testid="leader-season-only"
            className="inline-block px-2 py-0.5 rounded-full border border-slate-700 text-[10px] font-semibold text-slate-400"
          >
            All season only
          </span>
        </p>
      )}

      {!win && card.noise_note && card.noise_note_text && !hidden && (
        <p data-testid="leader-noise-note" className="text-[11px] text-amber-300/90">
          {card.noise_note_text}
        </p>
      )}

      {/* A hidden window card with no note says why once, in the box below. */}
      {reliability !== null && reliability !== 'ranked' && !(hidden && windowHidden && !card.reliability_note) && (
        <p data-testid="leader-reliability-note" className="text-[11px] text-fo-muted">
          {card.reliability_note ||
            (hidden ? HIDDEN_FALLBACK : 'Early read: not stable enough to rank yet.')}
        </p>
      )}

      {hidden ? (
        <div data-testid="leader-hidden" className="text-sm text-slate-300 py-2">
          <p className="font-semibold">{windowHidden ?? 'Not shown: below the reliability bar'}</p>
        </div>
      ) : empty && emptyByFilter ? (
        <div data-testid="leader-empty" className="text-sm text-slate-300 py-2">
          <p data-testid="leader-short-list" className="font-semibold">
            0 qualify
          </p>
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
          {slice.count !== null && slice.count < SHORT_LIST && (
            <p data-testid="leader-short-list" className="text-[11px] text-slate-400">
              {slice.count} qualify
            </p>
          )}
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
                  <LeaderScore row={r} card={card} block={block} view={view} live={live} windowCtx={windowCtx} />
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
      {qualifying && (
        <p data-testid="leader-window-qualifying" className="text-[11px] text-slate-500 mt-auto">
          {qualifying}
        </p>
      )}
      {!win && (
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
      )}
    </section>
  );
}

/** ?window= value to a window key; anything but 5, 9 or 18 is the whole season. */
export function parseLeaderWindow(value: string | null | undefined): LeaderWindowKey {
  return value === '5' ? 5 : value === '9' ? 9 : value === '18' ? 18 : 'season';
}

function FilterGroup<K extends string | number>({
  label,
  ariaLabel,
  testPrefix,
  options,
  value,
  onChange,
}: {
  label: string;
  ariaLabel: string;
  testPrefix: string;
  options: { key: K; label: string }[];
  value: K;
  onChange: (k: K) => void;
}) {
  return (
    <div className="flex items-center gap-2">
      <span className="text-[11px] font-semibold text-slate-500">{label}</span>
      <div role="group" aria-label={ariaLabel} className="flex flex-wrap gap-1">
        {options.map((o) => (
          <button
            key={String(o.key)}
            type="button"
            aria-pressed={value === o.key}
            data-testid={`${testPrefix}-${o.key}`}
            onClick={() => onChange(o.key)}
            className={`px-3 py-1 rounded-full text-xs font-semibold border ${
              value === o.key
                ? 'bg-orange-500/20 text-orange-300 border-orange-500/40'
                : 'text-slate-300 border-slate-700 hover:border-slate-500'
            }`}
          >
            {o.label}
          </button>
        ))}
      </div>
    </div>
  );
}

const DEFAULT_CONFERENCES: { key: LeaderConferenceKey; label: string }[] = [
  { key: 'all', label: 'All' },
  { key: 'East', label: 'East' },
  { key: 'West', label: 'West' },
];
const DEFAULT_PLAYER_GROUPS: { key: LeaderPlayerGroupKey; label: string }[] = [
  { key: 'all', label: 'All players' },
  { key: 'rookies', label: 'Rookies' },
];

/**
 * The panel, with the game window held by the caller (LeagueLeadersPanel follows
 * ?window=; LeagueLeadersPanelStatic keeps it locally).
 */
function LeagueLeadersBody({
  data,
  windowKey,
  onWindowChange,
}: {
  data: PlayerLeadersPayload | null;
  windowKey: LeaderWindowKey;
  onWindowChange: (k: LeaderWindowKey) => void;
}) {
  const [position, setPosition] = useState<LeaderPositionKey>('all');
  const [conf, setConf] = useState<LeaderConferenceKey>('all');
  const [group, setGroup] = useState<LeaderPlayerGroupKey>('all');
  const { view } = useScoreView();

  if (!data) {
    return (
      <section id="leaders" data-testid="league-leaders" className="text-sm text-slate-400">
        League leaders are unavailable right now.
      </section>
    );
  }

  const m = data.methods;
  const block = (data as PlayerLeadersWithScores).standard_scores ?? null;
  const windows = Array.isArray(data.windows) ? data.windows : [];
  // A window the file does not have (or schema 1) is the whole season.
  const win = windowKey === 'season' ? null : (windows.find((w) => w.games === windowKey) ?? null);
  const hasViews = !!data.players && data.cards.some((c) => c.views && !Array.isArray(c.views));
  // Filters exist only where the file has the views behind them.
  const confKey = hasViews ? conf : 'all';
  const groupKey = hasViews ? group : 'all';
  const gamesOptions: { key: LeaderWindowKey; label: string }[] = [
    { key: 'season', label: 'All season' },
    ...windows.map((w) => ({ key: w.games as LeaderWindowKey, label: `Last ${w.games}` })),
  ];
  const keyOf = (c: LeaderCard) => `${c.key}-${position}-${win ? win.games : 'season'}-${confKey}-${groupKey}`;

  return (
    <section id="leaders" data-testid="league-leaders" aria-labelledby="league-leaders-title" className="space-y-4">
      <div className="flex flex-col lg:flex-row lg:items-end justify-between gap-3">
        <div>
          <h2 id="league-leaders-title" className="text-xl font-black text-white">
            League Leaders <span className="text-sm font-semibold text-slate-400">{data.season}</span>
          </h2>
          <p className="text-xs text-slate-400">
            Qualified players only. Each card&rsquo;s minimum scales with team games played.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
          {windows.length > 0 && (
            <FilterGroup
              label="Games"
              ariaLabel="Games window for the leaders"
              testPrefix="leader-window"
              options={gamesOptions}
              value={win ? (win.games as LeaderWindowKey) : 'season'}
              onChange={onWindowChange}
            />
          )}
          {hasViews && (
            <>
              <FilterGroup
                label="Conference"
                ariaLabel="Filter leaders by conference"
                testPrefix="leader-conf"
                options={data.filters?.conference ?? DEFAULT_CONFERENCES}
                value={confKey}
                onChange={setConf}
              />
              <FilterGroup
                label="Players"
                ariaLabel="Filter leaders by player group"
                testPrefix="leader-players"
                options={data.filters?.players ?? DEFAULT_PLAYER_GROUPS}
                value={groupKey}
                onChange={setGroup}
              />
            </>
          )}
          <FilterGroup
            label="Position"
            ariaLabel="Filter leaders by position"
            testPrefix="leader-filter"
            options={data.position_filters}
            value={position}
            onChange={setPosition}
          />
        </div>
      </div>
      {win && win.status === 'waiting' && (
        <p data-testid="leader-window-waiting" className="text-xs text-slate-300">
          <span className="font-semibold">Last {win.games} games:</span> Opens after{' '}
          {win.opens_after_league_games.toLocaleString('en-US')} league games ({win.league_games.toLocaleString('en-US')}{' '}
          played so far). Every card shows the whole season until then.
        </p>
      )}
      <p className="text-[11px] text-slate-400">{m.position_note}</p>
      {block && view !== 'raw' && (
        <p data-testid="leader-percentile-note" className="text-[11px] text-slate-400">
          The small figure beside a value is its{' '}
          {win && win.status === 'open' ? (
            <>
              {view === 'z' ? 'z-score' : 'percentile'} among players at the same position (G, F or C) over the last{' '}
              {win.games} games; open it for the {view === 'z' ? 'percentile' : 'league line'} and the sample. Cards
              marked &ldquo;All season only&rdquo; use the whole {block.season} season.
            </>
          ) : (
            <>
              {view === 'z'
                ? `z-score among players at the same position (G, F or C), ${block.season}`
                : positionHeaderLabel(block.season).replace(/^P/, 'p')}
              ; open it for the {view === 'z' ? 'percentile' : 'z-score'}, the league line and the sample.
            </>
          )}{' '}
          Grey values marked &ldquo;early read&rdquo; are not stable enough to rank yet.{' '}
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
                <LeaderCardView
                  key={keyOf(c)}
                  card={c}
                  slice={cardSlice(data, c, win, confKey, groupKey, position)}
                  block={block}
                  view={view}
                  windowMethods={data.methods?.windows ?? null}
                />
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

/**
 * Reports the query string, now and on every change. It renders nothing, and it alone sits
 * inside the Suspense boundary that useSearchParams needs on the static export, so the panel
 * is server-rendered once and never swapped out (NBA_analytics#634: a swap closed an opened
 * methods note and reset the filters).
 */
function QueryReader({ onQuery }: { onQuery: (qs: string) => void }) {
  const qs = useSearchParams()?.toString() ?? '';
  useEffect(() => {
    onQuery(qs);
  }, [qs, onQuery]);
  return null;
}

/** The panel with its game window in ?window=. */
export function LeagueLeadersPanel({ data }: { data: PlayerLeadersPayload | null }) {
  const router = useRouter();
  const pathname = usePathname();
  const [qs, setQs] = useState<string | null>(null);
  const [windowKey, setWindowKey] = useState<LeaderWindowKey>('season');
  // Follow the URL when it changes from outside (first read, back / forward).
  useEffect(() => {
    if (qs !== null) setWindowKey(parseLeaderWindow(new URLSearchParams(qs).get('window')));
  }, [qs]);
  const onWindowChange = (k: LeaderWindowKey) => {
    setWindowKey(k);
    // Before the first read, take the query from the address bar so ?player= is kept.
    const params = new URLSearchParams(qs ?? window.location.search);
    if (k === 'season') params.delete('window');
    else params.set('window', String(k));
    const next = params.toString();
    router.replace(next ? `${pathname}?${next}` : pathname, { scroll: false });
  };
  return (
    <>
      <Suspense fallback={null}>
        <QueryReader onQuery={setQs} />
      </Suspense>
      <LeagueLeadersBody data={data} windowKey={windowKey} onWindowChange={onWindowChange} />
    </>
  );
}

/**
 * The page's Suspense fallback: All season, the window kept locally. LeagueLeadersPanel no
 * longer suspends (it keeps useSearchParams in its own boundary), so this is not shown.
 */
export function LeagueLeadersPanelStatic({ data }: { data: PlayerLeadersPayload | null }) {
  const [windowKey, setWindowKey] = useState<LeaderWindowKey>('season');
  return <LeagueLeadersBody data={data} windowKey={windowKey} onWindowChange={setWindowKey} />;
}
