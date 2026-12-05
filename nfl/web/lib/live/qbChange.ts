/**
 * In-game quarterback change for the live companion (NFL_analytics#282).
 *
 * The pre-game margin assumes the team's pre-game starter. When a backup takes
 * over mid-game, the browser lowers that team's pre-game margin by the fitted
 * shift for as long as the change is active (contract section 5):
 *   home change: margin - shift;  away change: margin + shift.
 * The shift, the rule's pass count and the rosters come from
 * public/data/live_qb_rosters.json (export_live_qb_rosters.R); nothing is a
 * literal here. The shift applies only when the file's status is "shipped",
 * i.e. its own back-test passed (docs/live_qb_change_backtest.md).
 *
 * The rule is the same one tools/live_qb_change/qb_change_rule.R runs on
 * history (both test suites run the cases in
 * tests/fixtures/live/qb_change_rule_cases.json):
 *   Walk the team's thrown passes in play order. A pass by someone who is not a
 *   quarterback on the team's list (trick play) is ignored. A pass by the
 *   starter clears the change and resets the streak. A pass by another listed
 *   quarterback extends his streak (a different backup starts over at 1); once
 *   one backup has thrown `minConsecutivePasses` in a row the change is active,
 *   and it stays active until the starter throws again.
 * Thrown passes only: sacks, scrambles, spikes, two-point tries and plays wiped
 * out by a penalty ("No Play") neither count nor break a streak.
 */
import { z } from 'zod';
import type { LivePlay } from '@/lib/live/espnAdapter';

// ---------------------------------------------------------------------------
// live_qb_rosters.json
// ---------------------------------------------------------------------------

const isoZ = z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);

export const QbEntrySchema = z
  .object({
    gsis_id: z.string().min(1),
    name: z.string().min(1),
    short: z.string().min(1),
    espn_short: z.array(z.string().min(1)).min(1),
  })
  .strict();

export const TeamQbsSchema = z
  .object({ starter: z.string().min(1), qbs: z.array(QbEntrySchema).min(1) })
  .strict()
  .refine((t) => t.qbs.some((q) => q.short === t.starter), { message: 'starter is not one of the team qbs' });

export const LiveQbRostersSchema = z
  .object({
    schema_version: z.literal(1),
    generated_at: isoZ,
    code_commit: z.string().regex(/^[0-9a-f]{40}$/).nullable(),
    season: z.number().int(),
    week: z.number().int().min(1),
    status: z.enum(['shipped', 'not_shipped']),
    qb_change: z
      .object({
        margin_shift_pts: z.number().finite(),
        min_consecutive_passes: z.number().int().min(1),
        backtest: z.object({ passed: z.boolean() }).passthrough(),
      })
      .strict(),
    teams: z.record(z.string().regex(/^[A-Z]{2,3}$/), TeamQbsSchema),
  })
  .strict()
  .refine((d) => d.status !== 'shipped' || d.qb_change.backtest.passed, { message: 'shipped without a passed back-test' });

export type QbEntry = z.infer<typeof QbEntrySchema>;
export type TeamQbs = z.infer<typeof TeamQbsSchema>;
export type LiveQbRosters = z.infer<typeof LiveQbRostersSchema>;

/** Validated payload, or null when it does not match the contract. */
export function parseLiveQbRosters(raw: unknown): LiveQbRosters | null {
  const r = LiveQbRostersSchema.safeParse(raw);
  return r.success ? r.data : null;
}

/** The shift the browser may apply: the fitted one if shipped, else 0. */
export function activeShiftPts(rosters: LiveQbRosters | null): number {
  return rosters && rosters.status === 'shipped' ? rosters.qb_change.margin_shift_pts : 0;
}

// ---------------------------------------------------------------------------
// ESPN play text -> passer
// ---------------------------------------------------------------------------

export type PassPlayKind = 'pass' | 'spike' | 'sack' | 'scramble' | 'two_point' | 'no_play' | 'other';

export interface ParsedPassPlay {
  kind: PassPlayKind;
  /** Play-text name of the passer / sacked / scrambling player, when there is one. */
  name: string | null;
}

// "P.Mahomes", "D.Thompson-Robinson", "A.O'Connell", "J.J.McCarthy", "M.Penix Jr."
const NAME = "[A-Z][A-Za-z]*\\.(?:[A-Z][A-Za-z]?\\.)?\\s?[A-Z][A-Za-z'\\-]+(?:\\s(?:Jr\\.?|Sr\\.?|II|III|IV|V)(?![A-Za-z]))?";
// Lower-case "pass" only: "Defensive Pass Interference" / "Ineligible Downfield Pass" never match.
const PASS_RE = new RegExp(`(${NAME})\\s+pass(?![A-Za-z])`);
const SACK_RE = new RegExp(`(${NAME})\\s+sacked(?![A-Za-z])`);
const SCRAMBLE_RE = new RegExp(`(${NAME})\\s+scrambles(?![A-Za-z])`);
const SPIKE_RE = /spiked the ball/i;
const NO_PLAY_RE = /\bNo Play\b/i;
const TWO_POINT = 'TWO-POINT CONVERSION ATTEMPT';
const REVERSED = 'REVERSED.';

/** Clean ESPN / nflverse text: the play as it stands after a review, no formations, times or jersey numbers. */
export function cleanPlayText(text: string): string {
  let t = text ?? '';
  const r = t.lastIndexOf(REVERSED);
  if (r >= 0) t = t.slice(r + REVERSED.length);
  t = t.replace(/\([^)]*\)/g, ' '); // (Shotgun), (No Huddle, Shotgun), (:06), tacklers
  t = t.replace(/\b\d{1,2}-(?=[A-Z])/g, ''); // nflverse jersey numbers: "15-P.Mahomes"
  return t.replace(/\s+/g, ' ').trim();
}

/** Classify one play's text for the rule. Only kind "pass" counts. */
export function parsePassPlay(text: string): ParsedPassPlay {
  const t = cleanPlayText(text);
  if (NO_PLAY_RE.test(t)) {
    const m = PASS_RE.exec(t) ?? SACK_RE.exec(t) ?? SCRAMBLE_RE.exec(t);
    return { kind: 'no_play', name: m ? m[1] : null };
  }
  const tp = t.indexOf(TWO_POINT);
  const head = tp >= 0 ? t.slice(0, tp) : t;
  if (tp >= 0) {
    const m = PASS_RE.exec(head);
    if (m) return { kind: 'pass', name: m[1] }; // a passing touchdown followed by its try
    const sk = SACK_RE.exec(head);
    if (sk) return { kind: 'sack', name: sk[1] };
    const sc = SCRAMBLE_RE.exec(head);
    if (sc) return { kind: 'scramble', name: sc[1] };
    if (head.replace(/[^A-Za-z]/g, '').length === 0) {
      const tm = PASS_RE.exec(t.slice(tp));
      return { kind: 'two_point', name: tm ? tm[1] : null };
    }
    return { kind: 'other', name: null };
  }
  if (SPIKE_RE.test(head)) return { kind: 'spike', name: null };
  const sack = SACK_RE.exec(head);
  if (sack) return { kind: 'sack', name: sack[1] };
  const scr = SCRAMBLE_RE.exec(head);
  if (scr) return { kind: 'scramble', name: scr[1] };
  const pass = PASS_RE.exec(head);
  if (pass) return { kind: 'pass', name: pass[1] };
  return { kind: 'other', name: null };
}

/** Comparable form of a play-text name: no spaces, no generational suffix. */
export function normalizeShort(name: string): string {
  return name
    .replace(/\s+(Jr\.?|Sr\.?|II|III|IV|V)$/, '')
    .replace(/\s+/g, '');
}

// ---------------------------------------------------------------------------
// The rule
// ---------------------------------------------------------------------------

/**
 * The rule over one team's thrown passes (mirror of R qbc_rule_states()).
 * passers: passer keys in order; isQb: same length; starter: the starter's key
 * (null: no change can be told apart). Returns: is the change active after each pass.
 */
export function ruleStates(
  passers: readonly (string | null)[],
  isQb: readonly boolean[],
  starter: string | null,
  minConsecutivePasses: number,
): boolean[] {
  if (passers.length !== isQb.length) throw new Error('ruleStates(): passers and isQb differ in length');
  const out: boolean[] = new Array(passers.length).fill(false);
  if (starter === null) return out;
  let active = false;
  let streakId: string | null = null;
  let streakN = 0;
  passers.forEach((p, i) => {
    if (isQb[i] && p !== null) {
      if (p === starter) {
        active = false;
        streakId = null;
        streakN = 0;
      } else {
        if (p === streakId) streakN += 1;
        else {
          streakId = p;
          streakN = 1;
        }
        if (streakN >= minConsecutivePasses) active = true;
      }
    }
    out[i] = active;
  });
  return out;
}

export interface QbChangeState {
  /** A backup has taken over and the starter has not thrown since. */
  active: boolean;
  starter: string;
  /** The backup in the current streak, or the one who triggered the active change. */
  backup: string | null;
  /** seq of the pass that switched the current change on. */
  sinceSeq: number | null;
  /** Thrown passes counted for the team so far. */
  passes: number;
}

/**
 * Is a quarterback change active for one team, from the plays so far?
 * team: the team's ESPN id (LivePlay.teamId). A play without a team id counts
 * only if its passer is one of this team's quarterbacks.
 * minConsecutivePasses: live_qb_rosters.json qb_change.min_consecutive_passes.
 */
export function detectQbChange(
  plays: readonly LivePlay[],
  team: string,
  roster: TeamQbs,
  minConsecutivePasses: number,
): QbChangeState {
  const byName = new Map<string, string>();
  for (const q of roster.qbs) {
    for (const n of [q.short, ...q.espn_short]) {
      const k = normalizeShort(n);
      if (!byName.has(k)) byName.set(k, q.short);
    }
  }
  const sorted = [...plays].sort((a, b) => a.order - b.order);
  const passers: (string | null)[] = [];
  const isQb: boolean[] = [];
  const seqs: number[] = [];
  for (const p of sorted) {
    const parsed = parsePassPlay(p.text);
    if (parsed.kind !== 'pass' || parsed.name === null) continue;
    const qb = byName.get(normalizeShort(parsed.name)) ?? null;
    if (p.teamId !== team && !(p.teamId === null && qb !== null)) continue;
    passers.push(qb ?? normalizeShort(parsed.name));
    isQb.push(qb !== null);
    seqs.push(p.seq);
  }
  const states = ruleStates(passers, isQb, roster.starter, minConsecutivePasses);
  const n = states.length;
  const active = n > 0 && states[n - 1];
  let sinceSeq: number | null = null;
  let backup: string | null = null;
  if (active) {
    let k = n - 1;
    while (k > 0 && states[k - 1]) k -= 1;
    sinceSeq = seqs[k];
    backup = passers[k];
  } else {
    for (let i = n - 1; i >= 0; i -= 1) {
      if (isQb[i] && passers[i] !== roster.starter) backup = passers[i];
      if (isQb[i]) break;
    }
  }
  return { active, starter: roster.starter, backup, sinceSeq, passes: n };
}

/** Contract section 5: home change lowers the home margin, away change raises it. */
export function adjustPregameMargin(margin: number, homeChange: boolean, awayChange: boolean, shiftPts: number): number {
  return margin - (homeChange ? shiftPts : 0) + (awayChange ? shiftPts : 0);
}
