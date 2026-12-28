/**
 * The bracket tree behind the Postseason page (NFL_analytics#507). No React here, so the rules
 * are unit-tested directly.
 *
 * Two inputs that never mix: games the league has scheduled (postseason.json) and the projected
 * field (postseason_projected_field.json). A scheduled game always takes its slot; a projected
 * pairing only fills a Wild Card slot that has no game. Later rounds are never projected: they
 * state the reseeding rule until the league schedules them.
 */
import type {
  PostseasonDataset,
  PostseasonGame,
  PostseasonTeam,
  ProjectedClub,
  ProjectedConference,
  ProjectedField,
  RoundCode,
} from './types';

export type Conference = 'AFC' | 'NFC';
export type SlotStatus = 'projected' | 'scheduled' | 'final' | 'open';

export type Slot =
  | { kind: 'projected'; away: ProjectedClub; home: ProjectedClub }
  | { kind: 'game'; game: PostseasonGame }
  | { kind: 'bye'; projected: boolean; club: PostseasonTeam; playoffProb: number | null }
  /** `host` is set only once that club's place is certain. */
  | { kind: 'open'; rule: string; host: PostseasonTeam | null };

export interface ConferenceTree {
  conference: Conference;
  bye: Slot;
  /** Three Wild Card slots, top to bottom. */
  wildCard: Slot[];
  /** The 1 seed's game first, then the other. */
  divisional: Slot[];
  championship: Slot;
  /** True once both Divisional games are known, so each Wild Card slot joins one exact game. */
  linesExact: boolean;
}

export interface Bracket {
  title: string;
  lede: string;
  statuses: SlotStatus[];
  conferences: ConferenceTree[];
  superBowl: Slot;
  /** Conferences that still show projected slots; the notes cover only these. */
  projected: ProjectedConference[];
  asOf: string | null;
}

/** Wild Card home seeds, top to bottom, and the total each pairing's seeds add up to (2v7, 3v6, 4v5). */
const HOME_SEEDS = [2, 3, 4];
const PAIR_TOTAL = 9;

/** "A", "A and B", "A, B and C". */
export function listWords(items: string[], joiner = 'and'): string {
  if (items.length < 2) return items[0] ?? '';
  return `${items.slice(0, -1).join(', ')} ${joiner} ${items[items.length - 1]}`;
}

/**
 * Seeds the 1 seed could still meet, highest number first. Each entry is one Wild Card game: the
 * seeds that can still win it (one once it is decided, two before). The 1 seed hosts the lowest
 * seed left, which is the highest number among the winners.
 */
export function possibleLowestSeeds(games: number[][]): number[] {
  let outcomes = [0];
  for (const winners of games) outcomes = outcomes.flatMap((low) => winners.map((s) => Math.max(low, s)));
  return [...new Set(outcomes)].sort((a, b) => b - a);
}

export function slotStatus(slot: Slot): SlotStatus {
  if (slot.kind === 'projected') return 'projected';
  if (slot.kind === 'open') return 'open';
  if (slot.kind === 'bye') return slot.projected ? 'projected' : 'scheduled';
  return slot.game.state === 'final' ? 'final' : 'scheduled';
}

const open = (rule: string, host: PostseasonTeam | null = null): Slot => ({ kind: 'open', rule, host });
const has = (g: PostseasonGame, team: string | undefined) => g.home.team === team || g.away.team === team;

function buildConference(
  conference: Conference,
  data: PostseasonDataset,
  field: ProjectedConference | null,
  byes: ProjectedField['byes'],
): ConferenceTree {
  const inRound = (code: RoundCode) =>
    data.rounds.find((r) => r.code === code)?.games.filter((g) => g.conference === conference) ?? [];
  const wc = inRound('WC');
  const div = inRound('DIV');
  const con = inRound('CON')[0];

  const club = (seed: number) => field?.seeds.find((s) => s.seed === seed);
  const pairOf = (g: PostseasonGame) =>
    field?.wild_card.find((p) => club(p.home_seed)?.team === g.home.team && club(p.away_seed)?.team === g.away.team);
  // One scheduled game that is not in the projection means the projection is out of date.
  const trusted = field != null && wc.every((g) => pairOf(g));

  // Wild Card games by home seed; a game whose seed is unknown takes the next free slot.
  const byHome = new Map<number, PostseasonGame>();
  const unplaced: PostseasonGame[] = [];
  for (const g of wc) {
    const seed = g.home.seed ?? (trusted ? pairOf(g)?.home_seed : undefined);
    if (seed != null && HOME_SEEDS.includes(seed) && !byHome.has(seed)) byHome.set(seed, g);
    else unplaced.push(g);
  }
  for (const s of HOME_SEEDS) if (!byHome.has(s) && unplaced.length) byHome.set(s, unplaced.shift()!);

  let wildCard: Slot[] = HOME_SEEDS.map((seed) => {
    const game = byHome.get(seed);
    if (game) return { kind: 'game', game };
    const home = club(seed);
    const away = club(PAIR_TOTAL - seed);
    return trusted && home && away ? { kind: 'projected', home, away } : open('Not on the schedule yet.');
  });

  const allScheduled = wc.length === HOME_SEEDS.length;
  // The bye club: named by a Divisional game, else by the exporter, else by a projection the schedule bears out.
  let byeClub: PostseasonTeam | null = null;
  if (allScheduled) {
    byeClub = div.flatMap((g) => [g.home, g.away]).find((t) => !wc.some((g) => has(g, t.team))) ?? null;
    const named = byes.find((b) => b.conference === conference) ?? (trusted ? club(1) : undefined);
    if (!byeClub && named) byeClub = { team: named.team, name: named.name, seed: named.seed, record: named.record };
  }
  const top = club(1);
  const bye: Slot = byeClub
    ? { kind: 'bye', projected: false, club: byeClub, playoffProb: null }
    : !allScheduled && trusted && top
      ? { kind: 'bye', projected: true, club: top, playoffProb: top.playoff_prob }
      : open('The 1 seed has a bye to the Divisional round.');

  // Divisional: the bye club's game sits beside the bye.
  const topGame = byeClub ? div.find((g) => has(g, byeClub.team)) : undefined;
  const others = div.filter((g) => g !== topGame);
  const upper = topGame ?? (byeClub ? undefined : others.shift());
  const lower = others[0];
  const divisional: Slot[] = [
    upper ? { kind: 'game', game: upper } : topRule(wildCard, byeClub),
    lower ? { kind: 'game', game: lower } : open('The other two winners. Higher seed is home.'),
  ];

  const feeder = topGame
    ? wildCard.findIndex((s) => s.kind === 'game' && (has(topGame, s.game.home.team) || has(topGame, s.game.away.team)))
    : -1;
  const linesExact = topGame != null && lower != null && feeder >= 0;
  if (linesExact) wildCard = [wildCard[feeder], ...wildCard.filter((_, i) => i !== feeder)];

  return {
    conference,
    bye,
    wildCard,
    divisional,
    championship: con ? { kind: 'game', game: con } : open('Divisional winners. Higher seed is home.'),
    linesExact,
  };
}

/** The 1 seed's Divisional slot before the league schedules it. */
function topRule(wildCard: Slot[], host: PostseasonTeam | null): Slot {
  if (!host) return open('The 1 seed hosts the lowest seed left.');
  const games = wildCard.flatMap((s) => (s.kind === 'game' ? [s.game] : []));
  const sides = games.flatMap((g) => [g.home, g.away]);
  const decided = games.some((g) => g.winner);
  if (!decided || sides.some((t) => t.seed == null)) return open('hosts the lowest seed left', host);
  const names = possibleLowestSeeds(
    games.map((g) => [g.home, g.away].filter((t) => !g.winner || t.team === g.winner).map((t) => t.seed!)),
  ).map((seed) => sides.find((t) => t.seed === seed)!.team);
  return open(
    names.length === 1 ? `hosts ${names[0]}, the lowest seed left` : `hosts the lowest seed left: ${listWords(names, 'or')}`,
    host,
  );
}

function ledeFor(data: PostseasonDataset, trees: ConferenceTree[], asOf: string | null): string {
  const games = data.rounds.flatMap((r) => r.games);
  const slots = trees.map((t) => t.wildCard);
  const anyProjected = slots.flat().some((s) => s.kind === 'projected');
  if (!games.length) {
    return `If the season ended with the standings${asOf ? ` as of ${easternDate(asOf)}` : ''}, these 14 clubs would be in. No playoff game is scheduled yet.`;
  }
  const sb = data.rounds.find((r) => r.code === 'SB')?.games[0];
  if (sb?.winner && sb.home_score != null && sb.away_score != null) {
    const homeWon = sb.winner === sb.home.team;
    const [w, l] = homeWon ? [sb.home, sb.away] : [sb.away, sb.home];
    const [hi, lo] = homeWon ? [sb.home_score, sb.away_score] : [sb.away_score, sb.home_score];
    return `The ${w.name} beat the ${l.name} ${hi}-${lo} in the Super Bowl.`;
  }
  if (slots.flat().some((s) => s.kind !== 'game')) {
    const set = trees.filter((_, i) => slots[i].every((s) => s.kind === 'game')).map((t) => t.conference);
    const proj = trees.filter((_, i) => slots[i].every((s) => s.kind === 'projected')).map((t) => t.conference);
    if (set.length === 1 && proj.length === 1) {
      return `The ${set[0]} games are on the schedule. The ${proj[0]} games are still projected.`;
    }
    return `Some Wild Card games are on the schedule. The rest are ${anyProjected ? 'still projected' : 'not set yet'}.`;
  }
  const current = [...data.rounds].reverse().find((r) => r.games.length)!;
  const done = current.games.filter((g) => g.state === 'final').length;
  const n = current.games.length;
  return `${current.label}: ${done} of ${n} scheduled ${n === 1 ? 'game is' : 'games are'} final.`;
}

/** Null when there is nothing to draw: no scheduled game and no projected field for this season. */
export function buildBracket(data: PostseasonDataset | null, fieldIn: ProjectedField | null): Bracket | null {
  if (!data) return null;
  const field = fieldIn && fieldIn.season === data.season ? fieldIn : null;
  const projectedField = field?.status === 'projected' ? field : null;
  const games = data.rounds.flatMap((r) => r.games);
  if (!games.length && !projectedField) return null;

  const confs: Conference[] = ['AFC', 'NFC'];
  const conferences = confs.map((c) =>
    buildConference(c, data, projectedField?.conferences.find((x) => x.conference === c) ?? null, field?.byes ?? []),
  );
  const sb = data.rounds.find((r) => r.code === 'SB')?.games[0];
  const superBowl: Slot = sb ? { kind: 'game', game: sb } : open('AFC champion against NFC champion.');

  const all = [...conferences.flatMap((t) => [t.bye, ...t.wildCard, ...t.divisional, t.championship]), superBowl];
  const present = new Set(all.map(slotStatus));
  const asOf = projectedField?.as_of ?? null;
  return {
    title: games.length ? 'Playoff bracket' : 'Projected bracket',
    lede: ledeFor(data, conferences, asOf),
    statuses: (['projected', 'scheduled', 'final', 'open'] as const).filter((s) => present.has(s)),
    conferences,
    superBowl,
    projected: (projectedField?.conferences ?? []).filter((c) =>
      conferences.find((t) => t.conference === c.conference)?.wildCard.some((s) => s.kind === 'projected'),
    ),
    asOf,
  };
}

// ---------- wording ----------

/** Whole percent; never "100%" or "0%" for something the simulator has not settled. */
export function probText(p: number | null): string {
  if (p == null) return 'n/a';
  if (p > 0.99) return '>99%';
  if (p < 0.01) return '<1%';
  return `${Math.round(p * 100)}%`;
}

const eastern = (iso: string, opts: Intl.DateTimeFormatOptions) =>
  new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', ...opts }).format(new Date(iso));
export const easternDate = (iso: string) => eastern(iso, { month: 'long', day: 'numeric' });
export const easternTime = (iso: string) => eastern(iso, { hour: 'numeric', minute: '2-digit' });

/** "Sat 4:30 PM" (US Eastern) for a narrow slot; the round-by-round list has the full date. */
export function slotKickoff(g: PostseasonGame): string {
  if (g.kickoff) return `${eastern(g.kickoff, { weekday: 'short' })} ${easternTime(g.kickoff)}`;
  return `${eastern(`${g.gameday}T17:00:00Z`, { weekday: 'short' })}, time not set`;
}

const MAX_NAMED_OUT = 4;

/** Clubs with the same record, and what the NFL's tiebreakers did with them. */
export function levelNotes(conf: ProjectedConference): string[] {
  return conf.level_on_record.map(({ record, in_field: ins, out }) => {
    const many = out.length > MAX_NAMED_OUT;
    const outWords = many ? `${out.length} other clubs` : listWords(out);
    const named = many ? [...ins, outWords] : [...ins, ...out];
    const level = record
      ? `are ${ins.length + out.length === 2 ? 'both' : 'all'} ${record}`
      : 'are level on win percentage';
    const lead = `${listWords(named)} ${level}.`;
    if (!out.length) {
      return `${lead} NFL tiebreakers put ${ins.length === 2 ? `${ins[0]} ahead` : 'them in that order'}.`;
    }
    const order = ins.length > 1 ? ', in that order,' : '';
    return `${lead} NFL tiebreakers put ${listWords(ins)} in${order} and leave ${outWords} out.`;
  });
}

/** Why a wild card with a better record sits below a division winner, or null when none does. */
export function betterRecordNote(conf: ProjectedConference): string | null {
  const card = conf.seeds.filter((s) => s.role === 'wildcard').sort((a, b) => b.win_pct - a.win_pct)[0];
  const winner = card && conf.seeds.find((s) => s.role === 'division_winner' && s.win_pct < card.win_pct);
  if (!winner) return null;
  return `Division winners take seeds 1 to 4, so ${card.team} (${card.record}) is behind ${winner.team} (${winner.record}).`;
}

export function nextOutNote(conf: ProjectedConference): string | null {
  if (!conf.next_out.length) return null;
  return `${conf.conference}: ${conf.next_out.map((c) => `${c.team} ${probText(c.playoff_prob)}`).join(', ')}.`;
}
