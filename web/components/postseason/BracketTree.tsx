'use client';

/**
 * The drawn playoff bracket (NFL_analytics#507). Every slot says in words whether it is projected,
 * scheduled, live, final or not set; the borders and lines only repeat that. Which club goes where
 * is decided in lib/postseason/bracket.ts.
 */
import Link from 'next/link';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import type { LiveGame } from '@/lib/live/espnAdapter';
import {
  betterRecordNote,
  easternDate,
  easternTime,
  levelNotes,
  nextOutNote,
  probText,
  slotKickoff,
  slotStatus,
  type Bracket,
  type ConferenceTree,
  type Slot,
  type SlotStatus,
} from '@/lib/postseason/bracket';
import type { PostseasonGame, PostseasonTeam } from '@/lib/postseason/types';
import { formatKickoff } from '@/lib/postseason/view';
import styles from './BracketTree.module.css';

type LiveFor = (g: PostseasonGame) => LiveGame | undefined;

const KEY_TEXT: Record<SlotStatus, string> = {
  projected: 'Projected from the standings',
  scheduled: 'On the schedule',
  final: 'Final, ✓ marks the winner',
  open: 'Not set yet',
};

/** Connector paths in a 100 x 100 box. "loose": a Wild Card winner's Divisional game is not known yet. */
const LINES = {
  acrossLoose: 'M0 12.5H75V25H100M0 37.5H40M0 62.5H40M0 87.5H40V37.5M40 50H60V25H100M60 50V75H100',
  acrossExact: 'M0 12.5H50V25H100M0 37.5H50V25M0 62.5H50V75H100M0 87.5H50V75',
  acrossToFinal: 'M0 25H50V75H0M50 50H100',
  acrossToSuperBowl: 'M0 26H50V76H0M50 50H100',
  downLoose: 'M25 0V50H75V0M25 50V100M75 50V100',
  downExact: 'M25 0V100M75 0V100',
  downToFinal: 'M25 0V50H75V0M50 50V100',
};

function Line({ d, className }: { d: string; className: string }) {
  return (
    <svg className={`${styles.line} ${className}`} viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
      <path d={d} />
    </svg>
  );
}

function ClubRow({ club, value, meaning, won = false }: { club: PostseasonTeam; value?: string | number | null; meaning?: string; won?: boolean }) {
  return (
    <div className={`${styles.row} ${won ? styles.won : ''}`}>
      <span className={styles.seed}>
        {club.seed != null && <span className="sr-only">Seed </span>}
        {club.seed}
      </span>
      <span aria-hidden="true" className="inline-flex">
        <TeamLogo team={club.team} size="xs" />
      </span>
      <TeamLink team={club.team}>
        <span aria-hidden="true">{club.team}</span>
        <span className="sr-only">{club.name}</span>
      </TeamLink>
      {club.record && <span className={styles.record}>{club.record}</span>}
      {value != null && (
        <span className={styles.value}>
          {meaning && <span className="sr-only">{meaning} </span>}
          {won && (
            <>
              <span aria-hidden="true">✓ </span>
              <span className="sr-only">Winner, </span>
            </>
          )}
          {value}
        </span>
      )}
    </div>
  );
}

function GameBody({ game, live }: { game: PostseasonGame; live: LiveGame | undefined }) {
  const superBowl = game.conference == null;
  const final = game.state === 'final';
  const feed = !final && live && live.state !== 'pre' ? live : undefined;
  const homeP = game.forecast?.home_win_probability;
  const showP = !final && !feed && game.state === 'scheduled' && homeP != null;

  let left: React.ReactNode;
  let right: string | null = null;
  if (final) left = 'Final';
  else if (feed) {
    left = feed.state === 'in' ? 'Live' : 'Final';
    right = feed.state === 'in' ? feed.detail : 'Not yet graded';
  } else if (game.state === 'in_progress') left = 'Kicked off';
  else {
    left = (
      <time dateTime={game.kickoff ?? game.gameday} title={formatKickoff(game.kickoff, game.gameday)}>
        {superBowl ? easternDate(game.kickoff ?? `${game.gameday}T17:00:00Z`) : slotKickoff(game)}
      </time>
    );
    if (showP) right = 'Win prob.';
  }

  // The away side is the complement of the rounded home number, so the two always add up to 100.
  const homePct = homeP == null ? 0 : Math.round(homeP * 100);
  const value = (home: boolean) => {
    if (final) return home ? game.home_score : game.away_score;
    if (feed) return home ? feed.home.score : feed.away.score;
    return showP ? `${home ? homePct : 100 - homePct}%` : null;
  };
  const meaning = showP ? 'win probability' : 'score';
  return (
    <>
      <div className={styles.tag}>
        <b>{left}</b>
        {right && <span>{right}</span>}
      </div>
      <ClubRow club={game.away} value={value(false)} meaning={meaning} won={final && game.winner === game.away.team} />
      <ClubRow club={game.home} value={value(true)} meaning={meaning} won={final && game.winner === game.home.team} />
      {superBowl && (
        <p className={styles.rule}>
          {!final && !feed && game.state === 'scheduled' && game.kickoff ? `${easternTime(game.kickoff)}, neutral site` : 'Neutral site'}
        </p>
      )}
    </>
  );
}

function SlotBody({ slot, liveFor, neutral }: { slot: Slot; liveFor: LiveFor; neutral?: boolean }) {
  if (slot.kind === 'game') return <GameBody game={slot.game} live={liveFor(slot.game)} />;
  if (slot.kind === 'open') {
    return (
      <>
        <div className={styles.tag}>
          <b>Not set yet</b>
          {neutral && <span>Neutral site</span>}
        </div>
        {slot.host && <ClubRow club={slot.host} value="home" />}
        <p className={styles.rule}>{slot.rule}</p>
      </>
    );
  }
  const projected = slot.kind === 'projected' || slot.projected;
  return (
    <>
      <div className={styles.tag}>
        <b>{projected ? 'Projected' : 'Bye'}</b>
        {projected && <span>Playoff prob.</span>}
      </div>
      {slot.kind === 'projected' ? (
        [slot.away, slot.home].map((c) => (
          <ClubRow key={c.team} club={c} value={probText(c.playoff_prob)} meaning="playoff probability" />
        ))
      ) : (
        <>
          <ClubRow club={slot.club} value={projected ? probText(slot.playoffProb) : null} meaning="playoff probability" />
          {projected && <p className={styles.rule}>Bye to the divisional round</p>}
        </>
      )}
    </>
  );
}

function SlotList({ slots, className, label, liveFor }: { slots: Slot[]; className: string; label: string; liveFor: LiveFor }) {
  return (
    // role="list" is explicit because Safari drops list semantics from an unstyled list.
    <ul role="list" className={className} aria-label={label}>
      {slots.map((slot, i) => {
        const status = slotStatus(slot);
        return (
          <li key={i} data-testid="bracket-slot" data-status={status} className={`${styles.slot} ${styles[status]}`}>
            <SlotBody slot={slot} liveFor={liveFor} />
          </li>
        );
      })}
    </ul>
  );
}

function ConferenceSection({ tree, liveFor }: { tree: ConferenceTree; liveFor: LiveFor }) {
  const { conference: c, linesExact: exact } = tree;
  return (
    <section className={styles.conf} aria-labelledby={`bracket-${c}`} data-testid={`bracket-${c}`}>
      <h3 id={`bracket-${c}`} className="mb-2 text-lg font-bold text-white">
        {c}
      </h3>
      <div className={styles.tree}>
        <p className={`${styles.label} ${styles.label1}`} aria-hidden="true">Wild card</p>
        <SlotList slots={[tree.bye, ...tree.wildCard]} className={styles.wc} label={`${c} wild card round`} liveFor={liveFor} />
        <Line d={exact ? LINES.acrossExact : LINES.acrossLoose} className={`${styles.across} ${styles.across1}`} />
        <Line d={exact ? LINES.downExact : LINES.downLoose} className={styles.down} />
        {!exact && <p className={styles.reseed}>Winners are reseeded: the lowest seed left plays the 1 seed.</p>}
        <p className={`${styles.label} ${styles.label2}`} aria-hidden="true">Divisional</p>
        <SlotList slots={tree.divisional} className={styles.div} label={`${c} divisional round`} liveFor={liveFor} />
        <Line d={LINES.acrossToFinal} className={`${styles.across} ${styles.across2}`} />
        <Line d={LINES.downToFinal} className={styles.down} />
        <p className={`${styles.label} ${styles.label3}`} aria-hidden="true">Conference championship</p>
        <SlotList slots={[tree.championship]} className={styles.con} label={`${c} championship`} liveFor={liveFor} />
      </div>
    </section>
  );
}

function Notes({ bracket }: { bracket: Bracket }) {
  if (!bracket.projected.length) return null;
  const present = (x: string | null): x is string => x != null;
  const rows: [string, string[]][] = [
    ['Next out.', bracket.projected.map(nextOutNote).filter(present)],
    ['Level on record.', bracket.projected.flatMap(levelNotes)],
    ['Why a better record can sit lower.', bracket.projected.map(betterRecordNote).filter(present)],
  ];
  return (
    <div data-testid="bracket-notes" className="max-w-[75ch] space-y-2 pt-3 text-sm text-slate-300" style={{ borderTop: '1px solid var(--fo-border)' }}>
      {rows.map(([head, lines]) => lines.length > 0 && (
        <p key={head}>
          <strong className="text-white">{head}</strong> {lines.join(' ')}
        </p>
      ))}
      <p>
        {bracket.asOf && `Standings as of ${easternDate(bracket.asOf)}, ${easternTime(bracket.asOf)} ET. `}
        Games finished since then count after the next morning update.{' '}
        <Link href="/playoffs" className="font-semibold text-fo-accent underline underline-offset-2">
          Open the Playoff Simulator
        </Link>
      </p>
    </div>
  );
}

export function BracketTree({ bracket, liveFor }: { bracket: Bracket; liveFor: LiveFor }) {
  const sbStatus = slotStatus(bracket.superBowl);
  const kickoffs = [...bracket.conferences.flatMap((t) => [...t.wildCard, ...t.divisional, t.championship]), bracket.superBowl].some(
    (s) => s.kind === 'game' && s.game.state === 'scheduled',
  );
  return (
    <section aria-labelledby="bracket-title" data-testid="bracket" className="space-y-4">
      <div>
        <h2 id="bracket-title" className="text-xl font-black tracking-tight text-white">
          {bracket.title}
        </h2>
        <p className="mt-1 max-w-[68ch] text-sm text-slate-300">
          {bracket.lede}
          {kickoffs && ' Kickoff times are Eastern.'}
        </p>
      </div>
      <ul role="list" className={`${styles.key} text-slate-300`} aria-label="Key" data-testid="bracket-key">
        {bracket.statuses.map((s) => (
          <li key={s}>
            <span aria-hidden="true" className={`${styles.swatch} ${styles[s]}`} />
            {KEY_TEXT[s]}
          </li>
        ))}
      </ul>
      <div className={styles.board}>
        <div className={styles.confs}>
          {bracket.conferences.map((t) => (
            <ConferenceSection key={t.conference} tree={t} liveFor={liveFor} />
          ))}
        </div>
        <Line d={LINES.acrossToSuperBowl} className={styles.across} />
        <section className={styles.superBowl} aria-labelledby="bracket-SB">
          <h3 id="bracket-SB" className="mb-2 text-lg font-bold text-white">
            Super Bowl
          </h3>
          <div data-testid="bracket-slot" data-status={sbStatus} className={`${styles.slot} ${styles[sbStatus]}`}>
            <SlotBody slot={bracket.superBowl} liveFor={liveFor} neutral />
          </div>
        </section>
      </div>
      <Notes bracket={bracket} />
    </section>
  );
}
