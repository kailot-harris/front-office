/**
 * Structured NFL play fields (NFL_analytics#463, front-office#505).
 *
 * The agreed field tables are the workspace file
 * `audit/play-text-505/FIELD-VOCABULARY.md` section 2 (approved by the owner
 * 2026-12-21). Every allowed value below is copied from there; a value outside
 * a list is never stored.
 *
 * Source order (owner, 2026-12-21: "Structured data first, the sentence only
 * for what it lacks"):
 *  - the provider's structured play data first: the summary play's `penalty`
 *    object (foul, yards, accepted/declined/offsetting), its `review` object,
 *    and the core feed's `penalized` participant;
 *  - the stored sentence (`text`) only for facts the structured data does not
 *    carry: the team and player a foul is on, how it was enforced, a second
 *    foul on the play, no-play, pass depth and side, run gap, kick length and
 *    result, kneel, spike, scramble, out of bounds, reversal.
 *
 * Lifting from the sentence keeps no words of it: each fact becomes a value
 * from a fixed list, a whole number, or a true flag. This module is pure and
 * takes the sentence as an argument, so the one-off converter for archived
 * games (NFL_analytics#465) runs the same code with `structured` left null.
 *
 * Failing closed: `buildPlayFields` throws a `PlayFieldError` when a penalty
 * clause does not match one of the five enforcement shapes, when penalty yards
 * exceed 49 (owner's cap), or when a kick length is outside 0-99. The archiver
 * turns that into a failed game: nothing is written for that game on that pass
 * (see nflArchive.summaryToArchive).
 */
import { z } from 'zod';

// ---------------------------------------------------------------- vocabulary

/** The 50 foul names of FIELD-VOCABULARY.md 2.1.1 as snake_case keys. Anything else is stored as `other`. */
export const NFL_FOULS = [
  'offensive_holding', 'false_start', 'defensive_pass_interference', 'defensive_holding', 'defensive_offside',
  'delay_of_game', 'unnecessary_roughness', 'illegal_formation', 'illegal_contact', 'roughing_the_passer',
  'neutral_zone_infraction', 'illegal_shift', 'face_mask', 'offensive_pass_interference', 'illegal_block_above_the_waist',
  'illegal_use_of_hands', 'ineligible_downfield_pass', 'kickoff_short_of_landing_zone', 'defensive_too_many_men_on_field',
  'encroachment', 'unsportsmanlike_conduct', 'intentional_grounding', 'taunting', 'kickoff_out_of_bounds',
  'illegal_blindside_block', 'offensive_offside', 'chop_block', 'player_out_of_bounds_on_kick',
  'offensive_too_many_men_on_field', 'tripping', 'disqualification', 'running_into_the_kicker', 'illegal_motion',
  'horse_collar_tackle', 'low_block', 'fair_catch_interference', 'illegal_forward_pass', 'illegal_touch_kick',
  'lowering_the_head_to_make_forcible_contact', 'illegal_double_team_block', 'ineligible_downfield_kick',
  'invalid_fair_catch_signal', 'roughing_the_kicker', 'illegal_touch_pass', 'defensive_delay_of_game', 'leverage',
  'illegal_substitution', 'illegal_forward_handoff', 'illegal_bat', 'illegal_crackback',
] as const;
export const FOUL_VALUES = [...NFL_FOULS, 'other'] as const;
export const ENFORCEMENT_VALUES = ['spot', 'between_downs', 'placed', 'superseded', 'none'] as const;
export const PASS_DEPTH_VALUES = ['short', 'deep'] as const;
export const PASS_SIDE_VALUES = ['left', 'middle', 'right'] as const;
export const RUN_GAP_VALUES = [
  'up_the_middle', 'left_end', 'left_tackle', 'left_guard', 'right_guard', 'right_tackle', 'right_end',
] as const;
export const KICK_RESULT_VALUES = [
  'returned', 'touchback', 'fair_catch', 'out_of_bounds', 'downed', 'muffed', 'blocked', 'short_of_zone', 'onside',
  'no_advance', 'other',
] as const;
/** Owner's cap, 2026-12-21: a penalty above 49 yards fails the game until the table is changed. */
export const PENALTY_YARDS_MAX = 49;
export const KICK_YARDS_MAX = 99;

/**
 * OPEN QUESTION Q3 for the owner (NFL_analytics#463). When true, `reversed`
 * would also be set from the structured review object (`upheld === false`).
 * Off until the owner confirms that `upheld: false` means the ruling was
 * reversed; `reversed` comes from the sentence only meanwhile.
 */
export const REVERSED_FROM_UPHELD = false;

/**
 * OPEN QUESTION Q2 for the owner (NFL_analytics#463). Where the structured
 * penalty object and the sentence disagree on a clause's foul or yards:
 * 'neither' stores neither value (the field is left out, counted in the
 * stats). The alternatives the owner may choose are 'structured' or
 * 'fail_game'. Only 'neither' is implemented and tested.
 */
export const PENALTY_DISAGREEMENT = 'neither' as const;

// ---------------------------------------------------------------- schemas

export const NflPenaltySchema = z
  .object({
    teamSide: z.enum(['home', 'away']).nullable(),
    athleteId: z.string().min(1).nullable(),
    /** Left out only when the structured object and the sentence disagree on it (Q2). */
    foul: z.enum(FOUL_VALUES).optional(),
    /** Left out when neither source states it, or the sources disagree (Q2). */
    yards: z.number().int().min(0).max(PENALTY_YARDS_MAX).optional(),
    /**
     * Required by the field tables. Left out, with declined, offsetting and
     * yards, only when the structured status disagrees with the sentence on
     * that clause (open question Q2): the two rulings cannot both be stored.
     */
    enforcement: z.enum(ENFORCEMENT_VALUES).optional(),
    declined: z.boolean().optional(),
    offsetting: z.boolean().optional(),
  })
  .strict();
export type NflPenalty = z.infer<typeof NflPenaltySchema>;

/**
 * The new optional fields on an NFL play block. Each is written only when it
 * has a value; a flag is written only when true (absent = not mentioned).
 * Archives written before NFL_analytics#463 have none of them.
 */
export const NflPlayFieldsShape = {
  penalties: z.array(NflPenaltySchema).min(1).optional(),
  noPlay: z.literal(true).optional(),
  passDepth: z.enum(PASS_DEPTH_VALUES).optional(),
  passSide: z.enum(PASS_SIDE_VALUES).optional(),
  runGap: z.enum(RUN_GAP_VALUES).optional(),
  kickYards: z.number().int().min(0).max(KICK_YARDS_MAX).optional(),
  kickResult: z.enum(KICK_RESULT_VALUES).optional(),
  reviewed: z.literal(true).optional(),
  reversed: z.literal(true).optional(),
  kneel: z.literal(true).optional(),
  spike: z.literal(true).optional(),
  scramble: z.literal(true).optional(),
  outOfBounds: z.literal(true).optional(),
  /** A penalty fact on this play was left out or could not be confirmed (NFL_analytics#470): an entry
   *  outside the field tables was dropped, or a bad structured value tied to no single clause was
   *  discarded (every clause kept). Either way a penalty fact is unknown here, not absent. */
  penaltyOmitted: z.literal(true).optional(),
  /** The kick length was outside 0-99, so kickYards and kickResult were left out (NFL_analytics#470). */
  kickOmitted: z.literal(true).optional(),
};
const NflPlayFieldsSchema = z.object(NflPlayFieldsShape).strict();
export type NflPlayFields = z.infer<typeof NflPlayFieldsSchema>;

// ---------------------------------------------------------------- inputs

/** The summary play's structured `penalty` object, reduced to what is used. */
export interface StructuredPenalty {
  /** snake_case of the provider's foul slug, or null when not given. */
  foul: string | null;
  yards: number | null;
  status: 'accepted' | 'declined' | 'offsetting' | null;
}

export interface StructuredPlay {
  penalty: StructuredPenalty | null;
  /** The summary play's `review` object, reduced. */
  review: { upheld: boolean | null } | null;
}

/** A participant as the archive stores it (athleteId, role, name, side). */
export interface FieldParticipant {
  athleteId: string;
  role: string;
  name: string | null;
  side: 'home' | 'away' | null;
}

/**
 * Roster fallback for a penalized player's id (owner, Q2 of the field tables):
 * the repo's own `player_names.json` (current-season team, short name forms)
 * read through `nfl_team_crosswalk.json` (ESPN team code -> nflverse code).
 */
export interface RosterIndex {
  /** normalised short name -> players with that short form. */
  byShort: ReadonlyMap<string, readonly { espn: string; team: string }[]>;
  /** ESPN team code -> nflverse team code. */
  nflverseTeam: ReadonlyMap<string, string>;
  /** ESPN athlete id -> full name, only for ids that occur once. */
  nameByEspn: ReadonlyMap<string, string>;
}

/**
 * Team codes the provider's sentence writes differently from its structured
 * team codes (counted over all archives, 2026-12-21): sentence code -> the
 * game's ESPN team code. Fixed list; a code not here and not equal to a game
 * code is placed only by gameClauseSides' structured vote.
 */
export const SENTENCE_TEAM_ALIASES: Readonly<Record<string, string>> = {
  LA: 'LAR',
  BLT: 'BAL',
  HST: 'HOU',
  CLV: 'CLE',
  ARZ: 'ARI',
  WAS: 'WSH',
};

const normName = (s: string) => s.toLowerCase().replace(/[^a-z]/g, '');

/** Build the roster index from the two published files' parsed JSON. Bad input gives an empty index. */
export function buildRosterIndex(playerNames: unknown, crosswalk: unknown): RosterIndex {
  const byShort = new Map<string, { espn: string; team: string }[]>();
  const nameCount = new Map<string, { name: string; n: number }>();
  const players = (playerNames as { players?: unknown } | null)?.players;
  if (Array.isArray(players)) {
    for (const p of players as { espn?: unknown; team?: unknown; name?: unknown; short?: unknown }[]) {
      if (typeof p?.espn !== 'string' || p.espn.length === 0) continue;
      if (typeof p.name === 'string' && p.name.length > 0) {
        const seen = nameCount.get(p.espn);
        nameCount.set(p.espn, { name: p.name, n: (seen?.n ?? 0) + 1 });
      }
      if (typeof p.team !== 'string' || !Array.isArray(p.short)) continue;
      for (const s of p.short) {
        if (typeof s !== 'string') continue;
        const k = normName(s);
        if (!k) continue;
        const list = byShort.get(k) ?? [];
        list.push({ espn: p.espn, team: p.team });
        byShort.set(k, list);
      }
    }
  }
  const nflverseTeam = new Map<string, string>();
  const teams = (crosswalk as { teams?: unknown } | null)?.teams;
  if (Array.isArray(teams)) {
    for (const t of teams as { espn_abbr?: unknown; nflverse_abbr?: unknown }[]) {
      if (typeof t?.espn_abbr === 'string' && typeof t.nflverse_abbr === 'string') nflverseTeam.set(t.espn_abbr, t.nflverse_abbr);
    }
  }
  const nameByEspn = new Map<string, string>();
  for (const [id, v] of nameCount) if (v.n === 1) nameByEspn.set(id, v.name);
  return { byShort, nflverseTeam, nameByEspn };
}

export interface PlayFieldInput {
  type: string;
  text: string;
  /** The play's existing `nfl.penalty` flag. */
  penaltyFlag: boolean;
  /** Structured data for the play; null when the source has none (old games). */
  structured: StructuredPlay | null;
  participants: readonly FieldParticipant[];
  /** Short name (abbreviated form) -> athlete id -> that athlete's side, over every named participant in the game. */
  gameNames: ReadonlyMap<string, ReadonlyMap<string, 'home' | 'away' | null>>;
  /** The game's ESPN team codes (the sentence may use other codes; see gameClauseSides). */
  homeAbbr: string;
  awayAbbr: string;
  /** Sentence team code -> side for this game (gameClauseSides). */
  clauseSides: ReadonlyMap<string, 'home' | 'away'>;
  roster: RosterIndex | null;
  /** When true (the archiver), a penalty or kick fact outside the tables is left out, marked and counted
   *  instead of throwing (NFL_analytics#470). Default false: throw a PlayFieldError. */
  omitOutOfTable?: boolean;
}

/** Counts per game, for the run log and the PR evidence. No sentence text is ever put here. */
export interface PlayFieldStats {
  plays: number;
  penaltyClauses: number;
  foulOther: Record<string, number>;
  /** Q2: clauses where the structured object and the sentence disagree (the field is left out). */
  disagreeFoul: number;
  disagreeYards: number;
  /** Structured status vs sentence declined/offsetting (structured is used). */
  disagreeStatus: number;
  /** Reversed plays whose final ruling cannot be told apart from the overturned one (text facts left out). */
  reversalUnseparated: number;
  /** NFL_analytics#470: facts left out instead of failing the game. */
  omitted: { clauseShape: number; clauseYards: number; structured: number; kick: number };
  /** Clauses checked against a structured penalty object. */
  structuredCompared: number;
  /** A structured penalty object that could not be tied to one clause of the sentence. */
  structuredUnattributed: number;
  /** A structured penalty object on a play whose sentence has no penalty clause (no entry is stored). */
  structuredOnly: number;
  athlete: { structured: number; gameName: number; gameNameWrongSide: number; roster: number; rosterWrongTeam: number; rosterAmbiguous: number; rosterNone: number; teamOnly: number; unresolved: number };
  teamSideNull: number;
  reviewObjects: number;
  upheld: { true: number; false: number; missing: number };
  /** Review objects where the sentence marks a reversal, split by `upheld`. */
  reversedByUpheld: { true: number; false: number; missing: number };
  namesFilled: number;
}

export const emptyPlayFieldStats = (): PlayFieldStats => ({
  plays: 0,
  penaltyClauses: 0,
  foulOther: {},
  disagreeFoul: 0,
  disagreeYards: 0,
  disagreeStatus: 0,
  reversalUnseparated: 0,
  omitted: { clauseShape: 0, clauseYards: 0, structured: 0, kick: 0 },
  structuredCompared: 0,
  structuredUnattributed: 0,
  structuredOnly: 0,
  athlete: { structured: 0, gameName: 0, gameNameWrongSide: 0, roster: 0, rosterWrongTeam: 0, rosterAmbiguous: 0, rosterNone: 0, teamOnly: 0, unresolved: 0 },
  teamSideNull: 0,
  reviewObjects: 0,
  upheld: { true: 0, false: 0, missing: 0 },
  reversedByUpheld: { true: 0, false: 0, missing: 0 },
  namesFilled: 0,
});

/** A play whose facts fall outside the field tables. The game must not be written. */
export class PlayFieldError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'PlayFieldError';
  }
}

// ---------------------------------------------------------------- sentence lifting

export const snakeKey = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, '');
const FOUL_SET: ReadonlySet<string> = new Set(NFL_FOULS);

/** Abbreviated short form of a full name, as the sentence writes a player ("F.Last"), normalised. */
export function shortFormOf(fullName: string): string | null {
  const parts = fullName.trim().split(/\s+/);
  if (parts.length < 2 || !parts[0]) return null;
  return normName(`${parts[0][0]}.${parts.slice(1).join(' ')}`);
}

/** One penalty clause as lifted from the sentence: values only. */
export interface LiftedClause {
  teamAbbr: string;
  /** Normalised short name of the player named, or null for a team-only clause. */
  playerKey: string | null;
  foulKey: string;
  yards: number | null;
  enforcement: (typeof ENFORCEMENT_VALUES)[number];
  declined: boolean;
  offsetting: boolean;
  /** Set only by a lenient lift: the tail fits no known shape, so the other values mean nothing. */
  outOfTable?: true;
}

const CLAUSE_RE = /(?:PENALTY|Penalty) on ([A-Z]{2,3})(?:-([^,]+))?, ([^,]+?), /g;

/**
 * Every penalty clause in the sentence, in order. Throws PlayFieldError when a
 * clause's tail does not fit one of the known shapes (spot, between downs,
 * placed, declined, superseded, plain offsetting).
 */
export function liftPenaltyClauses(text: string, opts: { lenient?: boolean } = {}): LiftedClause[] {
  const hits: { m: RegExpExecArray; start: number; end: number }[] = [];
  CLAUSE_RE.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = CLAUSE_RE.exec(text))) hits.push({ m, start: m.index, end: CLAUSE_RE.lastIndex });
  return hits.map((h, i) => {
    let tail = text.slice(h.end, i + 1 < hits.length ? hits[i + 1].start : text.length);
    let offsetting = false;
    if (/^offsetting, /.test(tail)) {
      offsetting = true;
      tail = tail.slice('offsetting, '.length);
    }
    let yards: number | null = null;
    let enforcement: LiftedClause['enforcement'];
    let declined = false;
    let t: RegExpMatchArray | null;
    if ((t = tail.match(/^(?:(\d+) yards?, )?enforced at /))) {
      yards = t[1] != null ? Number(t[1]) : null;
      enforcement = 'spot';
    } else if ((t = tail.match(/^(\d+) yards?, enforced between downs/))) {
      yards = Number(t[1]);
      enforcement = 'between_downs';
    } else if (/^placed at/.test(tail)) enforcement = 'placed';
    else if (/^declined/i.test(tail)) {
      declined = true;
      enforcement = 'none';
    } else if (/^superseded/i.test(tail)) enforcement = 'superseded';
    else if (/^offsetting/.test(tail)) {
      offsetting = true;
      enforcement = 'none';
    } else if (opts.lenient) {
      return { teamAbbr: h.m[1], playerKey: null, foulKey: snakeKey(h.m[3]), yards: null, enforcement: 'none', declined: false, offsetting: false, outOfTable: true };
    } else throw new PlayFieldError(`penalty clause ${i + 1} has an enforcement shape outside the field table`);
    return {
      teamAbbr: h.m[1],
      playerKey: h.m[2] ? normName(h.m[2]) || null : null,
      foulKey: snakeKey(h.m[3]),
      yards,
      enforcement,
      declined,
      offsetting,
    };
  });
}

const NO_PLAY_RE = /No Play|NULLIFIED/;
const PASS_TYPE_RE = /Pass (Reception|Incompletion)|Interception|Sack|Touchdown/;
const GAP_RE = /(up the middle|left end|right end|left tackle|right tackle|left guard|right guard)/;

/** The play part of a sentence: everything before its first penalty clause (foul names must not set play facts). */
export function playPartOf(text: string): string {
  const i = text.search(/(?:PENALTY|Penalty) on /);
  return i < 0 ? text : text.slice(0, i);
}

/**
 * The final ruling of a reversed play: the text after the last reversal
 * marker, or null when nothing follows it (the rulings cannot be separated).
 * A play with no marker is returned whole.
 */
export function finalRulingOf(text: string): string | null {
  const i = text.lastIndexOf('REVERSED');
  if (i < 0) return text;
  const after = text.slice(i + 'REVERSED'.length).replace(/^[\s.]+/, '');
  return /[A-Za-z]{2}/.test(after) ? after : null;
}

/** `text` here is the play part only (playPartOf), never the penalty clauses. */
function kickResultOf(text: string, fouls: readonly string[]): (typeof KICK_RESULT_VALUES)[number] {
  // Precedence agreed in the field tables: short_of_zone, no_advance, the existing results, onside, other.
  if (fouls.includes('kickoff_short_of_landing_zone')) return 'short_of_zone';
  if (/didn't try to advance|did not try to advance/.test(text)) return 'no_advance';
  if (/Touchback/.test(text)) return 'touchback';
  if (/fair catch/i.test(text)) return 'fair_catch';
  // What happened to the kick first decides: a block or a muff before a return, and a return before
  // a later run or fumble out of bounds.
  if (/blocked/i.test(text)) return 'blocked';
  if (/MUFF/i.test(text)) return 'muffed';
  // Returned: to a yard line (a team's half or midfield), run out of bounds, or returned for a touchdown.
  if (/ to (?:[A-Z]{2,3} )?\d+ for /.test(text) || / ob at /.test(text) || / for -?\d+ yards?, TOUCHDOWN/.test(text)) return 'returned';
  if (/out of bounds/i.test(text) && !/\bob\b/.test(text)) return 'out_of_bounds';
  if (/downed/i.test(text)) return 'downed';
  if (/onside/i.test(text)) return 'onside';
  return 'other';
}

// ---------------------------------------------------------------- merge

function resolveAthlete(
  c: LiftedClause,
  clauseCount: number,
  teamSide: 'home' | 'away' | null,
  input: PlayFieldInput,
  stats: PlayFieldStats,
): string | null {
  if (c.playerKey == null) {
    stats.athlete.teamOnly += 1;
    return null;
  }
  // 1. Structured: the only penalized participant on a one-clause play.
  const penalized = input.participants.filter((p) => p.role === 'penalized');
  if (clauseCount === 1 && penalized.length === 1) {
    stats.athlete.structured += 1;
    return penalized[0].athleteId;
  }
  // 2. The game's own named participants, by short form; exactly one id.
  const ids = input.gameNames.get(c.playerKey);
  if (ids && ids.size === 1) {
    const [[id, side]] = [...ids];
    if (teamSide != null && side === teamSide) {
      stats.athlete.gameName += 1;
      return id;
    }
    stats.athlete.gameNameWrongSide += 1;
  }
  // 3. Roster fallback (owner Q2): same team through the crosswalk, exactly one match, else null.
  if (input.roster) {
    const cands = input.roster.byShort.get(c.playerKey) ?? [];
    const espnAbbr = teamSide === 'home' ? input.homeAbbr : teamSide === 'away' ? input.awayAbbr : c.teamAbbr;
    const team = input.roster.nflverseTeam.get(espnAbbr);
    const onTeam = team == null ? [] : cands.filter((x) => x.team === team);
    if (onTeam.length === 1) {
      stats.athlete.roster += 1;
      return onTeam[0].espn;
    }
    if (onTeam.length > 1 || (onTeam.length === 0 && cands.length > 1)) stats.athlete.rosterAmbiguous += 1;
    else if (cands.length === 1) stats.athlete.rosterWrongTeam += 1;
    else stats.athlete.rosterNone += 1;
  }
  stats.athlete.unresolved += 1;
  return null;
}

/**
 * The new fields for one play. Throws PlayFieldError when a fact falls outside
 * the field tables; never stores a value that is not on a list.
 */
export function buildPlayFields(input: PlayFieldInput, stats: PlayFieldStats = emptyPlayFieldStats()): NflPlayFields {
  const { type, text } = input;
  const out: NflPlayFields = {};
  stats.plays += 1;

  // A reversed play's sentence holds the overturned ruling and then the final one: read
  // facts from the final ruling only; when the two cannot be told apart, store no text fact.
  const sentenceReversed = /REVERSED/.test(text);
  const ruling = finalRulingOf(text);
  if (ruling == null) stats.reversalUnseparated += 1;
  const body = ruling ?? '';
  const play = playPartOf(body);

  // ---- penalties
  const lenient = input.omitOutOfTable === true;
  const clauses = liftPenaltyClauses(body, { lenient });
  let sp = input.structured?.penalty ?? null;
  const badYards = (y: number | null | undefined) => y != null && (!Number.isInteger(y) || y < 0 || y > PENALTY_YARDS_MAX);
  // Lenient only: entries left out (by clause index), and whether the play carries a penalty left out.
  const omit = new Set<number>();
  let penaltyOmitted = false;
  const spBad = sp != null && badYards(sp.yards);
  if (spBad && !lenient) {
    throw new PlayFieldError(`structured penalty has ${sp!.yards} yards, outside 0-${PENALTY_YARDS_MAX}`);
  }
  let attributed = -1;
  if (sp && clauses.length === 1) attributed = 0;
  else if (sp && clauses.length > 1 && sp.foul) {
    const spFoul = sp.foul;
    const same = clauses.flatMap((c, i) => (c.foulKey === spFoul ? [i] : []));
    if (same.length === 1) attributed = same[0];
  }
  if (spBad) {
    // A bad structured value: leave out the clause it belongs to, or (not tied to one) drop the object.
    stats.omitted.structured += 1;
    penaltyOmitted = true;
    if (attributed >= 0) omit.add(attributed);
    sp = null;
    attributed = -1;
  }
  if (sp && clauses.length === 0) stats.structuredOnly += 1;
  else if (sp && attributed < 0) stats.structuredUnattributed += 1;

  clauses.forEach((c, i) => {
    if (c.outOfTable) {
      stats.omitted.clauseShape += 1;
      omit.add(i);
    } else if (lenient && badYards(c.yards)) {
      stats.omitted.clauseYards += 1;
      omit.add(i);
    }
  });
  if (omit.size > 0) penaltyOmitted = true;

  const penalties: NflPenalty[] = clauses.flatMap((c, i) => {
    stats.penaltyClauses += 1;
    if (omit.has(i)) return [];
    // The cap applies to every stated value, also one that a disagreement later leaves out.
    for (const y of [c.yards, i === attributed ? sp?.yards : null]) {
      if (badYards(y)) {
        throw new PlayFieldError(`penalty clause ${i + 1} has ${y} yards, outside 0-${PENALTY_YARDS_MAX}`);
      }
    }
    let foulKey: string | undefined = c.foulKey;
    let yards: number | null | undefined = c.yards;
    let ruled = true; // enforcement, declined, offsetting and yards are stored
    if (i === attributed && sp) {
      stats.structuredCompared += 1;
      if (sp.foul != null && sp.foul !== c.foulKey) {
        stats.disagreeFoul += 1;
        foulKey = undefined;
      } else foulKey = sp.foul ?? c.foulKey;
      if (sp.yards != null && c.yards != null && sp.yards !== c.yards) {
        stats.disagreeYards += 1;
        yards = undefined;
      } else yards = sp.yards ?? c.yards;
      if (sp.status != null && ((sp.status === 'declined') !== c.declined || (sp.status === 'offsetting') !== c.offsetting)) {
        // Q2: the two sources give different rulings; store neither.
        stats.disagreeStatus += 1;
        ruled = false;
      }
    }
    let foul: NflPenalty['foul'];
    if (foulKey !== undefined) {
      if (FOUL_SET.has(foulKey)) foul = foulKey as NflPenalty['foul'];
      else {
        foul = 'other';
        stats.foulOther[foulKey] = (stats.foulOther[foulKey] ?? 0) + 1;
      }
    }
    let teamSide: NflPenalty['teamSide'] = input.clauseSides.get(c.teamAbbr) ?? null;
    const athleteId = resolveAthlete(c, clauses.length, teamSide, input, stats);
    if (teamSide == null && athleteId != null) teamSide = input.participants.find((p) => p.athleteId === athleteId)?.side ?? null;
    if (teamSide == null) stats.teamSideNull += 1;
    const e: NflPenalty = { teamSide, athleteId };
    if (foul !== undefined) e.foul = foul;
    if (ruled) {
      if (yards != null) e.yards = yards;
      e.enforcement = c.enforcement;
      e.declined = c.declined;
      e.offsetting = c.offsetting;
    }
    return [e];
  });
  if (penalties.length > 0) out.penalties = penalties;
  if (penaltyOmitted) out.penaltyOmitted = true;
  if (NO_PLAY_RE.test(body)) out.noPlay = true;

  // ---- pass and run (play part only: penalty clauses never set these)
  if (PASS_TYPE_RE.test(type) && /\bpass\b/.test(play) && !/spiked/.test(play)) {
    const m = play.match(/\bpass (?:incomplete )?(short|deep)(?: (left|middle|right))?/);
    if (m) {
      out.passDepth = m[1] as NflPlayFields['passDepth'];
      if (m[2]) out.passSide = m[2] as NflPlayFields['passSide'];
    }
  }
  if (/Rush/.test(type) && !/kneels/.test(play) && !/scrambles/.test(play)) {
    const m = play.match(GAP_RE);
    if (m) out.runGap = snakeKey(m[1]) as NflPlayFields['runGap'];
  }

  // ---- kicks
  if (ruling != null && /Kickoff|Punt/.test(type)) {
    const m = play.match(/(?:kicks|kicks onside|punts) (\d+) yards?/);
    if (m) {
      const y = Number(m[1]);
      if (!(y >= 0 && y <= KICK_YARDS_MAX)) {
        if (!lenient) throw new PlayFieldError(`kick length ${y} is outside 0-${KICK_YARDS_MAX}`);
        stats.omitted.kick += 1;
        out.kickOmitted = true;
      } else out.kickYards = y;
    }
    if (!out.kickOmitted) out.kickResult = kickResultOf(play, clauses.map((c) => c.foulKey));
  }

  // ---- flags (reviewed and reversed read the whole sentence; the rest the final play part)
  const review = input.structured?.review ?? null;
  if (review) {
    stats.reviewObjects += 1;
    const k = review.upheld === true ? 'true' : review.upheld === false ? 'false' : 'missing';
    stats.upheld[k] += 1;
    if (sentenceReversed) stats.reversedByUpheld[k] += 1;
  }
  if (review || /Replay Official|challenged/.test(text)) out.reviewed = true;
  if (sentenceReversed || (REVERSED_FROM_UPHELD && review?.upheld === false)) out.reversed = true;
  if (/kneels/.test(play)) out.kneel = true;
  if (/spiked/.test(play)) out.spike = true;
  if (/scrambles/.test(play)) out.scramble = true;
  if (/\b(?:ran|pushed) ob\b/.test(play) || / ob at /.test(play)) out.outOfBounds = true;

  return assertInTables(out);
}

/** Last line of defence: nothing outside the field tables leaves buildPlayFields. Throws PlayFieldError. */
export function assertInTables(fields: unknown): NflPlayFields {
  const v = NflPlayFieldsSchema.safeParse(fields);
  if (!v.success) throw new PlayFieldError(`field ${v.error.issues[0]?.path.join('.')} is outside the field table`);
  return v.data;
}

/**
 * Sentence team code -> side for one game. The sentence's codes are not always
 * the provider's structured team codes (one team can be written with another
 * code), so a code is placed by (1) equality with the game's home or away code,
 * or the fixed alias list SENTENCE_TEAM_ALIASES, else (2) the structured side of the penalized player on every one-clause play
 * with exactly one penalized participant whose side is known, only when all of
 * those plays agree. Otherwise the code has no side and teamSide stays null.
 */
export function gameClauseSides(
  plays: readonly { text: string; participants: readonly FieldParticipant[] }[],
  homeAbbr: string,
  awayAbbr: string,
): Map<string, 'home' | 'away'> {
  const votes = new Map<string, Set<'home' | 'away'>>();
  for (const p of plays) {
    const codes = [...p.text.matchAll(/(?:PENALTY|Penalty) on ([A-Z]{2,3})/g)].map((m) => m[1]);
    if (codes.length !== 1) continue;
    const pz = p.participants.filter((x) => x.role === 'penalized');
    if (pz.length !== 1 || pz[0].side == null) continue;
    const s = votes.get(codes[0]) ?? new Set();
    s.add(pz[0].side);
    votes.set(codes[0], s);
  }
  const out = new Map<string, 'home' | 'away'>();
  for (const [code, s] of votes) if (s.size === 1) out.set(code, [...s][0]);
  for (const [code, espn] of Object.entries(SENTENCE_TEAM_ALIASES)) {
    if (espn === homeAbbr && espn !== awayAbbr) out.set(code, 'home');
    else if (espn === awayAbbr && espn !== homeAbbr) out.set(code, 'away');
  }
  out.set(homeAbbr, 'home');
  out.set(awayAbbr, 'away');
  if (homeAbbr === awayAbbr) out.delete(homeAbbr);
  return out;
}

/** Short form -> ids over every named participant of a game (the game's own names, first resolution source). */
export function gameNameIndex(
  plays: readonly { participants: readonly FieldParticipant[] }[],
): Map<string, Map<string, 'home' | 'away' | null>> {
  const out = new Map<string, Map<string, 'home' | 'away' | null>>();
  for (const p of plays) {
    for (const x of p.participants) {
      if (!x.name) continue;
      const k = shortFormOf(x.name);
      if (!k) continue;
      const ids = out.get(k) ?? new Map<string, 'home' | 'away' | null>();
      if (!ids.has(x.athleteId) || ids.get(x.athleteId) == null) ids.set(x.athleteId, x.side);
      out.set(k, ids);
    }
  }
  return out;
}

const STATUS_VALUES = new Set(['accepted', 'declined', 'offsetting']);

/** The structured penalty and review objects of one summary play (raw JSON). Malformed parts are treated as absent. */
export function structuredFromSummaryPlay(p: unknown): StructuredPlay {
  const raw = (p ?? {}) as { penalty?: unknown; review?: unknown };
  let penalty: StructuredPenalty | null = null;
  if (raw.penalty && typeof raw.penalty === 'object') {
    const pe = raw.penalty as { yards?: unknown; type?: { slug?: unknown }; status?: { slug?: unknown } };
    const slug = typeof pe.type?.slug === 'string' && pe.type.slug ? snakeKey(pe.type.slug) : null;
    const st = typeof pe.status?.slug === 'string' ? pe.status.slug.toLowerCase() : null;
    penalty = {
      foul: slug,
      yards: typeof pe.yards === 'number' && Number.isFinite(pe.yards) ? pe.yards : null,
      status: st && STATUS_VALUES.has(st) ? (st as StructuredPenalty['status']) : null,
    };
  }
  let review: StructuredPlay['review'] = null;
  if (raw.review && typeof raw.review === 'object') {
    const u = (raw.review as { upheld?: unknown }).upheld;
    review = { upheld: typeof u === 'boolean' ? u : null };
  }
  return { penalty, review };
}
