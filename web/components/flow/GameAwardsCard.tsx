'use client';

/**
 * Game awards card for the Game flow tab of the past-game modal
 * (NFL_analytics#290). Everything shown is computed in the browser from the
 * archived file by lib/flow/awards.ts; no award is published as data.
 *
 * The card stays hidden until the replay reaches the second half, then names the
 * leaders as of the current play and the final winners once the replay ends.
 */
import React, { useMemo } from 'react';
import { Trophy } from 'lucide-react';
import type { FlowArchive } from '@/lib/flow/archiveSchema';
import {
  AWARDS_UNAVAILABLE_MESSAGE,
  awardsVisibleAt,
  formatNetPoints,
  type AwardLeaders,
  type GameAwards,
  type TeamSide,
} from '@/lib/flow/awards';
import { nflGameAwards } from '@/lib/flow/nflAwards';
import { gsisForEspn, type EspnToGsis } from '@/lib/flow/espnToGsis';
import { PlayerName } from '@/components/playerDetail/PlayerName';

export const AWARD_LABELS = {
  offensive: 'Offensive Player of the Game',
  defensive: 'Defensive Player of the Game',
  impact: 'Impact Player',
} as const;

/** Shown in place of a winning-team award when the archived final score is level. */
export const NO_WINNER_MESSAGE = 'No winning team: this game ended level.';

const abbrOf = (archive: FlowArchive, side: TeamSide) => (side === 'home' ? archive.home.abbr : archive.away.abbr);

function AwardRow({
  label,
  leaders,
  archive,
  emptyMessage,
  testId,
  gsisByEspn,
}: {
  label: string;
  leaders: AwardLeaders | null;
  archive: FlowArchive;
  emptyMessage: string;
  testId: string;
  gsisByEspn: EspnToGsis | null;
}) {
  return (
    <div className="flex flex-col gap-0.5" data-testid={testId}>
      <p className="text-xs font-bold uppercase tracking-wider text-slate-400">{label}</p>
      {leaders == null || leaders.players.length === 0 ? (
        <p className="text-sm text-slate-400">{emptyMessage}</p>
      ) : (
        <ul className="flex flex-col gap-0.5">
          {leaders.players.map((p) => (
            <li key={p.id} className="flex flex-wrap items-baseline gap-x-2 text-sm">
              <PlayerName id={gsisForEspn(gsisByEspn, p.id)} name={p.name} className="font-semibold text-white" />
              <span className="text-xs text-slate-400">{abbrOf(archive, p.side)}</span>
              <span className="ml-auto font-semibold tabular-nums text-accent-400">{formatNetPoints(leaders.value)}</span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

export function GameAwardsCard({
  archive,
  index,
  awards,
  gsisByEspn = null,
}: {
  archive: FlowArchive;
  index: number;
  /** Supplied by tests; computed from the archive otherwise. */
  awards?: GameAwards;
  /** ESPN athlete id -> GSIS id (lib/flow/espnToGsis.ts). A name with no entry stays plain text. */
  gsisByEspn?: EspnToGsis | null;
}) {
  const computed = useMemo(() => awards ?? nflGameAwards(archive, index), [awards, archive, index]);

  if (!awardsVisibleAt(archive.plays, index)) return null;

  const isFinal = index >= archive.plays.length - 1;
  const winnerEmpty = computed.winningSide == null ? NO_WINNER_MESSAGE : 'No qualifying player yet.';

  return (
    <section
      className="rounded-xl border border-slate-800 bg-surface/50 p-3"
      aria-labelledby="flow-awards-heading"
      data-testid="flow-awards"
    >
      <div className="mb-2 flex items-center gap-2">
        <Trophy className="h-4 w-4 text-accent-400" aria-hidden="true" />
        <h3 id="flow-awards-heading" className="text-sm font-bold text-white">
          Game awards
        </h3>
        <span className="ml-auto text-xs text-slate-400" data-testid="flow-awards-asof">
          {isFinal ? 'Final' : 'As of the current play'}
        </span>
      </div>

      {!computed.available ? (
        <p className="text-sm text-slate-300" data-testid="flow-awards-unavailable">
          {AWARDS_UNAVAILABLE_MESSAGE}
        </p>
      ) : (
        <div className="grid gap-3 sm:grid-cols-3">
          <AwardRow
            label={AWARD_LABELS.offensive}
            leaders={computed.offensive}
            archive={archive}
            emptyMessage={winnerEmpty}
            testId="flow-award-offensive"
            gsisByEspn={gsisByEspn}
          />
          <AwardRow
            label={AWARD_LABELS.defensive}
            leaders={computed.defensive}
            archive={archive}
            emptyMessage={winnerEmpty}
            testId="flow-award-defensive"
            gsisByEspn={gsisByEspn}
          />
          <AwardRow
            label={AWARD_LABELS.impact}
            leaders={computed.impact}
            archive={archive}
            emptyMessage="No qualifying player yet."
            testId="flow-award-impact"
            gsisByEspn={gsisByEspn}
          />
        </div>
      )}

      <p className="mt-2 text-xs text-slate-500">
        Net change in win probability across each play, in percentage points, split evenly between the players credited
        on the play.
      </p>
    </section>
  );
}
