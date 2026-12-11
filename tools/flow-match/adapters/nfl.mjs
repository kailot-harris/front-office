/**
 * NFL archive adapter for the flow match check (front-office#429).
 *
 * Turns the rows of a stored NFL flow archive into inputs for the shared NFL models, the
 * way NFL web/lib/live/playWp.ts playHomeWps does when the archive is written: the
 * probability after a play is the one at the next snap with the same score (down,
 * distance, field position and offense of that snap, through the shared situation model
 * when live_wp_model.json is shipped), else the score-and-clock formula. Archives have no
 * live scoreboard situation, so the newest play always falls back to score and clock, as
 * at archive time (`current: null`). Timeouts are never on plays: always null.
 *
 * The reference the NFL move (#431) is checked against. The situation model comes from the
 * sport's current live_wp_model.json: archives do not store it, so a refit since the
 * archive was written shows up as a mismatch.
 */
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { liveHomeWp } from '../../../shared-ui/live/wp/nflLiveWp.js';
import { isComplete, parseLiveWpModel, situationHomeWp } from '../../../shared-ui/live/wp/nflSituationWp.js';

export const sport = 'nfl';

export function loadContext(webDir) {
  const file = join(webDir, 'public/data/live_wp_model.json');
  // No model file: score and clock for every play, as the NFL code does.
  if (!existsSync(file)) return { ok: true, ctx: { model: null, modelVersion: null } };
  const r = parseLiveWpModel(JSON.parse(readFileSync(file, 'utf8')));
  // A model that fails its contract is treated as absent, as the archiver does (WpSources.model null).
  const model = r.ok && r.model.status === 'shipped' ? r.model : null;
  return { ok: true, ctx: { model, modelVersion: r.ok ? `${r.model.selected_family}@${r.model.generated_at}` : null } };
}

const ORDINAL = { '1st': 1, '2nd': 2, '3rd': 3, '4th': 4 };

/** Mirrors NFL web/lib/live/playWp.ts parseDownDistance. */
export function parseDownDistance(text, yardline100) {
  if (text == null) return null;
  const m = /^\s*(1st|2nd|3rd|4th)\s*&\s*(\d{1,2}|goal)\s*$/i.exec(text);
  if (!m) return null;
  const down = ORDINAL[m[1].toLowerCase()];
  if (/^goal$/i.test(m[2])) return yardline100 == null ? null : { down, ydsToGo: yardline100 };
  const ydsToGo = Number(m[2]);
  return ydsToGo >= 1 ? { down, ydsToGo } : null;
}

/** Mirrors NFL web/lib/live/espnAdapter.ts yardline100From (yardLine always null on plays). */
export function yardline100From(possessionText, yardLine, possSide, homeAbbr, awayAbbr) {
  if (possSide == null) return null;
  const inRange = (n) => (Number.isInteger(n) && n >= 1 && n <= 99 ? n : null);
  if (possessionText != null) {
    const t = possessionText.trim();
    if (/^50$/.test(t)) return 50;
    const m = /^([A-Za-z]{2,4})\s+(\d{1,2})$/.exec(t);
    if (!m) return null;
    const n = Number(m[2]);
    if (n === 50) return 50;
    const sideAbbr = m[1].toUpperCase();
    const offense = possSide === 'home' ? homeAbbr : awayAbbr;
    const defense = possSide === 'home' ? awayAbbr : homeAbbr;
    if (sideAbbr === offense.toUpperCase()) return inRange(100 - n);
    if (sideAbbr === defense.toUpperCase()) return inRange(n);
    return null;
  }
  if (yardLine == null) return null;
  return inRange(possSide === 'home' ? 100 - yardLine : yardLine);
}

function snapSituation(p, a) {
  const teamId = p.nfl?.teamId ?? null;
  const poss = teamId == null ? null : teamId === a.home.id ? 'home' : teamId === a.away.id ? 'away' : null;
  const yardline100 = yardline100From(p.nfl?.ballOn ?? null, null, poss, a.home.abbr, a.away.abbr);
  const dd = parseDownDistance(p.nfl?.downDistance ?? null, yardline100);
  return { poss, down: dd?.down ?? null, ydsToGo: dd?.ydsToGo ?? null, yardline100 };
}

/**
 * Model inputs after each stored play: `{ kind: 'situation', state }` or
 * `{ kind: 'score_clock', input }`.
 */
export function modelInputs(archive, ctx) {
  const { margin, sigma } = archive.wpInputs;
  const plays = archive.plays;
  const scoreClock = (p) => ({ kind: 'score_clock', input: { state: 'in', lead: p.homeScore - p.awayScore, period: p.period, clockSec: p.clockSec, margin, sigma } });
  if (!ctx.model) return plays.map(scoreClock);
  const snaps = plays.map((p) => snapSituation(p, archive));
  return plays.map((p, i) => {
    const lead = p.homeScore - p.awayScore;
    for (let j = i + 1; j < plays.length; j++) {
      const before = plays[j - 1];
      if (before.homeScore !== p.homeScore || before.awayScore !== p.awayScore) break;
      const q = plays[j];
      const state = { lead, period: q.period, clockSec: q.clockSec, pregameMargin: margin, ...snaps[j], homeTimeouts: null, awayTimeouts: null };
      if (isComplete(state)) return { kind: 'situation', state, sigma };
    }
    return scoreClock(p);
  });
}

/** The adapter (archive side only) and the shared NFL models (situation model, else score and clock) as one SportWpModel, or `{ ok: false, error }`. */
export function createAdapter(webDir) {
  const r = loadContext(webDir);
  if (!r.ok) return r;
  const ctx = r.ctx;
  return {
    ok: true,
    adapter: { sport, regulationPeriods: 4, modelInputs: (game) => modelInputs(game, ctx) },
    model: {
      sport,
      version: ctx.modelVersion ?? 'score_clock',
      homeWp: (x) => (x.kind === 'situation' ? situationHomeWp(x.state, ctx.model, { phase: 'in', sigma: x.sigma }) : liveHomeWp(x.input)),
    },
  };
}

export const liveModules = ['nflLiveWp', 'nflSituationWp'];
