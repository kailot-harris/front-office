/**
 * NFL wording table for playText.js. NBA_analytics#589.
 *
 * Reads only structured fields: `type` (the provider's event label, used as a key and never
 * echoed), `side`, `period`, and the `nfl` block: `down`, `distance`, `ballOn`, `yards`,
 * `penalty`, `participants[{role, name}]`, and the approved new fields `penalties[]`, `noPlay`,
 * `passDepth`, `passSide`, `runGap`, `kickYards`, `kickResult`, `reviewed`, `reversed`, `kneel`,
 * `spike`, `scramble`, `outOfBounds`. Field tables: PLAY-TEXT-FIELDS.md (this folder) section 2.
 *
 * Dropped on purpose (design 2.3): formation tags, snapper and holder credits, timeout numbers,
 * side notes, coaches' names.
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

/** The approved foul names (PLAY-TEXT-FIELDS.md 2.1.1), stored key -> site words. */
export const FOULS = Object.freeze({
  offensive_holding: 'offensive holding', false_start: 'a false start', defensive_pass_interference: 'defensive pass interference',
  defensive_holding: 'defensive holding', defensive_offside: 'defensive offside', delay_of_game: 'delay of game',
  unnecessary_roughness: 'unnecessary roughness', illegal_formation: 'an illegal formation', illegal_contact: 'illegal contact',
  roughing_the_passer: 'roughing the passer', neutral_zone_infraction: 'a neutral zone infraction', illegal_shift: 'an illegal shift',
  face_mask: 'a face mask', offensive_pass_interference: 'offensive pass interference',
  illegal_block_above_the_waist: 'an illegal block above the waist', illegal_use_of_hands: 'illegal use of hands',
  ineligible_downfield_pass: 'an ineligible player downfield on a pass', kickoff_short_of_landing_zone: 'a kickoff short of the landing zone',
  defensive_too_many_men_on_field: 'too many men on the field (defense)', encroachment: 'encroachment',
  unsportsmanlike_conduct: 'unsportsmanlike conduct', intentional_grounding: 'intentional grounding', taunting: 'taunting',
  kickoff_out_of_bounds: 'a kickoff out of bounds', illegal_blindside_block: 'an illegal blindside block',
  offensive_offside: 'offensive offside', chop_block: 'a chop block', player_out_of_bounds_on_kick: 'a player out of bounds on a kick',
  offensive_too_many_men_on_field: 'too many men on the field (offense)', tripping: 'tripping', disqualification: 'a disqualifying foul',
  running_into_the_kicker: 'running into the kicker', illegal_motion: 'illegal motion', horse_collar_tackle: 'a horse-collar tackle',
  low_block: 'a low block', fair_catch_interference: 'fair catch interference', illegal_forward_pass: 'an illegal forward pass',
  illegal_touch_kick: 'an illegal touch of a kick', lowering_the_head_to_make_forcible_contact: 'lowering the head to make contact',
  illegal_double_team_block: 'an illegal double-team block', ineligible_downfield_kick: 'an ineligible player downfield on a kick',
  invalid_fair_catch_signal: 'an invalid fair catch signal', roughing_the_kicker: 'roughing the kicker',
  illegal_touch_pass: 'an illegal touch of a pass', defensive_delay_of_game: 'defensive delay of game', leverage: 'leverage',
  illegal_substitution: 'an illegal substitution', illegal_forward_handoff: 'an illegal forward handoff', illegal_bat: 'an illegal bat',
  illegal_crackback: 'an illegal crackback block', other: 'a foul',
});
export const ENFORCEMENTS = Object.freeze(['spot', 'between_downs', 'placed', 'superseded', 'none']);
export const PASS_DEPTHS = Object.freeze({ short: 'short', deep: 'deep' });
export const PASS_SIDES = Object.freeze({ left: 'to the left', middle: 'over the middle', right: 'to the right' });
export const RUN_GAPS = Object.freeze({
  up_the_middle: 'up the middle', left_end: 'around left end', left_tackle: 'off left tackle', left_guard: 'inside left guard',
  right_guard: 'inside right guard', right_tackle: 'off right tackle', right_end: 'around right end',
});
export const KICK_RESULTS = Object.freeze(['returned', 'touchback', 'fair_catch', 'out_of_bounds', 'downed', 'muffed', 'blocked', 'short_of_zone', 'onside', 'no_advance', 'other']);
const TEAM_SIDES = Object.freeze(['home', 'away']);

/** Every fixed phrase this table writes (for the banned-word test). */
export function phrases() {
  return [
    ...Object.values(FOULS), ...Object.values(PASS_DEPTHS), ...Object.values(PASS_SIDES), ...Object.values(RUN_GAPS),
    'ran', 'for a gain of', 'for a loss of', 'for no gain', 'scrambled', 'knelt to run the clock', 'Tackled by',
    'completed', 'pass to', 'a receiver', 'threw incomplete', 'intended for', 'broke it up', 'stopped the clock with a spike',
    'was sacked by', 'was sacked', 'threw', 'touchdown pass to', 'ran', 'yards for a touchdown', 'kicked the extra point try',
    'threw on the two-point try', 'ran on the two-point try', 'made a', 'missed a', 'field goal', 'field goal try was blocked by',
    'had a', 'blocked', 'punted', 'kicked off', 'returned it', 'fielded it', 'called for a fair catch', 'it went for a touchback',
    'went out of bounds', 'was downed', 'muffed it', 'landed short of the landing zone', 'tried an onside kick', 'did not try to advance it',
    'was intercepted by', 'was intercepted', 'scored a touchdown on the play', 'A touchdown was scored on the play', 'returned it for a touchdown', 'fumbled', 'forced by', 'recovered it', 'There was a fumble',
    'was flagged for', 'were flagged for', 'A penalty was called for', 'declined', 'offsetting',
    'called, then replaced by another call', 'No play', 'Flag on the play', 'The play was reviewed', 'and reversed',
    'called a timeout', 'The officials stopped the clock', 'Two-minute warning', 'The', 'quarter ended', 'overtime ended', 'The first half ended',
    'Regulation ended', 'The game ended', 'was downed for a safety', 'A safety was scored', 'returned a two-point try for two points',
    'Play logged', 'at midfield', 'at the', 'went out of bounds', 'and', 'yards', 'yard',
  ];
}

/**
 * @returns {{ text: string, tier: 'template' | 'outline' | 'generic', key: string }}
 */
const KICK_ROW = /^(?:Field Goal|Blocked Field Goal|Kickoff|Extra Point)/;
const kickerCache = new WeakMap();
/** Names that appear as `kicker` on a kicking row of this game; empty without the game's plays. */
function gameKickers(game) {
  if (!game || typeof game !== 'object' || !Array.isArray(game.plays)) return new Set();
  if (kickerCache.has(game)) return kickerCache.get(game);
  const out = new Set();
  for (const p of game.plays) {
    if (!p || !KICK_ROW.test(String(p.type ?? ''))) continue;
    for (const q of (p.nfl && Array.isArray(p.nfl.participants)) ? p.nfl.participants : []) if (q && q.role === 'kicker' && typeof q.name === 'string') out.add(q.name.trim());
  }
  kickerCache.set(game, out);
  return out;
}

export function describe(sport, row, game, g) {
  const s = g.isObj(row.nfl) ? row.nfl : {};
  const t = String(row.type ?? '').trim();
  const roles = {};
  const sides = {};
  for (const p of Array.isArray(s.participants) ? s.participants : []) {
    const n = g.isObj(p) ? g.str(p.name) : null;
    if (n && typeof p.role === 'string') { (roles[p.role] || (roles[p.role] = [])).push(n); if (!(p.role in sides)) sides[p.role] = p.side; }
  }
  const one = (r) => (roles[r] ? roles[r][0] : null);
  const all = (...rs) => [...new Set(rs.flatMap((r) => roles[r] || []))];
  const team = g.teamAbbr(game, row.side);

  // Approved new fields, validated (fail closed on an unknown value).
  const passDepth = g.oneOf(s.passDepth, Object.keys(PASS_DEPTHS), 'nfl.passDepth');
  const passSide = g.oneOf(s.passSide, Object.keys(PASS_SIDES), 'nfl.passSide');
  const runGap = g.oneOf(s.runGap, Object.keys(RUN_GAPS), 'nfl.runGap');
  const kickYards = g.intIn(s.kickYards, 0, 99, 'nfl.kickYards');
  const kickResult = g.oneOf(s.kickResult, KICK_RESULTS, 'nfl.kickResult');
  const reviewed = g.flag(s.reviewed, 'nfl.reviewed');
  const reversed = g.flag(s.reversed, 'nfl.reversed');
  if (reversed && !reviewed) throw new g.PlayTextError('nfl.reversed: true without nfl.reviewed');
  const kneel = g.flag(s.kneel, 'nfl.kneel');
  const spike = g.flag(s.spike, 'nfl.spike');
  const scramble = g.flag(s.scramble, 'nfl.scramble');
  const outOfBounds = g.flag(s.outOfBounds, 'nfl.outOfBounds');
  const noPlay = g.flag(s.noPlay, 'nfl.noPlay');
  const idName = {};
  for (const p of Array.isArray(s.participants) ? s.participants : []) if (g.isObj(p) && g.str(p.name) && p.athleteId != null) idName[String(p.athleteId)] = g.str(p.name);
  const penalties = readPenalties(s.penalties, g).map((p) => ({ ...p, name: p.name || (p.athleteId ? idName[p.athleteId] || null : null) }));
  const yards = Number.isInteger(s.yards) ? s.yards : null;

  // Situation: "(3rd & 8 at the DET 39)" from down, distance and the ball spot.
  const spot = g.str(s.ballOn);
  const spotWords = spot ? (/^\D*50$/.test(spot) ? 'at midfield' : `at the ${spot}`) : null;
  const sit = Number.isInteger(s.down) && s.down >= 1 && s.down <= 4 && Number.isInteger(s.distance) && spotWords
    ? ` (${g.ordinal(s.down)} & ${s.distance} ${spotWords})` : '';
  // The play's own yards only: a flag, a no-play, a review or a fumble on the play can fold other
  // yards into `yards`, so the sentence then says no distance (it never guesses).
  const ownYards = !(s.penalty === true || penalties.length > 0 || noPlay || reviewed || roles.fumbler || roles.forcedBy || roles.recoverer) ? yards : null;
  const gain = ownYards === null ? '' : ownYards > 0 ? ` for a gain of ${g.plural(ownYards, 'yard')}` : ownYards < 0 ? ` for a loss of ${g.plural(-ownYards, 'yard')}` : ' for no gain';
  const stopNames = all('tackler', 'assistedBy');
  const stop = stopNames.length ? `Tackled by ${g.joinList(stopNames)}.` : '';
  const oob = outOfBounds ? ' and went out of bounds' : '';

  // Trailing notes every scrimmage or kick play can carry.
  const flagNote = () => {
    if (penalties.length) return penalties.map((p) => penaltyClause(p)).join(' ');
    return s.penalty === true ? 'Flag on the play.' : '';
  };
  const tail = () => g.sentences(
    flagNote(),
    noPlay ? 'No play.' : '',
    reviewed ? `The play was reviewed${reversed ? ' and reversed' : ''}.` : '',
  );
  const done = (key, main, tier = 'template', extra = '') => ({ key, tier, text: g.sentences(g.sentence(main), extra, tail()).trim() });
  const fixed = (key, main) => ({ key, tier: 'template', text: g.sentence(main) });

  function penaltyClause(p) {
    const who = p.name || (p.teamSide ? g.teamName(game, p.teamSide) : null);
    const what = FOULS[p.foul];
    if (p.enforcement === 'superseded') return g.sentence(`${who ? `${who}: ` : ''}${stripArticle(what)} was called, then replaced by another call`);
    const yd = p.yards !== null && p.yards > 0 && !p.declined ? `, ${g.plural(p.yards, 'yard')}` : '';
    const notes = [p.declined ? 'declined' : '', p.offsetting ? 'offsetting' : ''].filter(Boolean).join(', ');
    const verb = p.name ? 'was flagged for' : 'were flagged for';
    const body = who ? `${who} ${verb} ${what}${yd}` : `A penalty was called for ${what}${yd}`;
    return g.sentence(`${body}${notes ? ` (${notes})` : ''}`);
  }

  const passer = one('passer');
  const tdPat = () => {
    if (one('patPasser')) return g.sentence(`${one('patPasser')} threw on the two-point try`);
    if (one('patRusher')) return g.sentence(`${one('patRusher')} ran on the two-point try`);
    // `patScorer` holds whoever scored the try: a kicker, a two-point runner or target, or a
    // defender on a blocked try. A kick is credited only when the PAT scorer is on the touchdown
    // scorer's side and kicks elsewhere in the same game (a `kicker` on a field-goal, kickoff or
    // extra-point row). Without the game's plays the try is not mentioned; the producer
    // (kailot-harris/NBA_analytics#590) must supply a try type to say more.
    const defTry = sides.patScorer && sides.scorer && sides.patScorer !== sides.scorer;
    if (one('patScorer') && !defTry && gameKickers(game).has(one('patScorer'))) return g.sentence(`${one('patScorer')} kicked the extra point try`);
    return '';
  };
  const kickLen = kickYards !== null ? ` ${g.plural(kickYards, 'yard')}` : '';
  const returner = one('returner');
  const kickOutcome = () => {
    switch (kickResult) {
      case 'touchback': return '; it went for a touchback';
      case 'fair_catch': return returner ? `; ${returner} called for a fair catch` : '; fair catch';
      case 'out_of_bounds': return '; it went out of bounds';
      case 'downed': return '; it was downed';
      case 'muffed': return returner ? `; ${returner} muffed it` : '; it was muffed';
      case 'blocked': return '; it was blocked';
      case 'short_of_zone': return '; it landed short of the landing zone';
      case 'no_advance': return returner ? `; ${returner} did not try to advance it` : '; the receiving team did not try to advance it';
      case 'onside': return ' on an onside try';
      default: break;
    }
    if (!returner) return '';
    // No field holds the return distance, and a fair catch looks like a short return in `yards`,
    // so without kickResult the sentence only says who fielded the kick.
    return kickResult === 'returned' ? `; ${returner} returned it` : `; ${returner} fielded it`;
  };

  switch (t) {
    case 'Rush': {
      const who = one('rusher') || ((kneel || scramble) && passer) || (team ? `${team} ball carrier` : 'The ball carrier');
      if (kneel) return done('rush-kneel', `${who} knelt to run the clock${sit}`);
      const verb = scramble ? 'scrambled' : 'ran';
      const gap = runGap && !scramble ? ` ${RUN_GAPS[runGap]}` : '';
      return done('rush', `${who} ${verb}${gap}${gain}${oob}${sit}`, 'template', stop);
    }
    case 'Pass Reception': {
      const dir = [passDepth ? PASS_DEPTHS[passDepth] : '', 'pass', passSide ? PASS_SIDES[passSide] : ''].filter(Boolean).join(' ');
      const rec = one('receiver') || 'a receiver';
      return done('pass-complete', `${passer || (team ? `${team} passer` : 'The passer')} completed a ${dir} to ${rec}${gain}${oob}${sit}`, 'template', stop);
    }
    case 'Pass Incompletion': {
      const who = passer || (team ? `${team} passer` : 'The passer');
      if (spike) return done('pass-spike', `${who} stopped the clock with a spike${sit}`);
      const dir = [passDepth ? PASS_DEPTHS[passDepth] : '', passSide ? PASS_SIDES[passSide] : ''].filter(Boolean).join(' ');
      const rec = one('receiver');
      const pd = one('passDefender');
      return done('pass-incomplete', `${who} threw incomplete${dir ? ` ${dir}` : ''}${rec ? `, intended for ${rec}` : ''}${sit}`, 'template', pd ? `${pd} broke it up.` : '');
    }
    case 'Sack': {
      const who = passer || (team ? `${team} passer` : 'The passer');
      const by = all('sackedBy');
      const loss = ownYards !== null && ownYards < 0 ? ` for a loss of ${g.plural(-ownYards, 'yard')}` : ownYards === 0 ? ' for no loss' : '';
      return done('sack', `${who} was sacked${by.length ? ` by ${g.joinList(by)}` : ''}${loss}${sit}`);
    }
    case 'Passing Touchdown': {
      const rec = one('receiver') || one('scorer') || 'a receiver';
      const what = g.article(`${ownYards !== null ? `${ownYards}-yard ` : ''}touchdown pass`);
      return done('pass-td', `${passer || (team ? `${team} passer` : 'The passer')} threw ${what} to ${rec}`, 'template', tdPat());
    }
    case 'Rushing Touchdown': {
      const who = one('rusher') || one('scorer') || (team ? `${team} ball carrier` : 'The ball carrier');
      return done('rush-td', `${who} ran${ownYards !== null ? ` ${g.plural(ownYards, 'yard')}` : ''} for a touchdown`, 'template', tdPat());
    }
    case 'Field Goal Good':
    case 'Field Goal Missed': {
      const len = kickYards ?? yards;
      return done(t === 'Field Goal Good' ? 'fg-good' : 'fg-missed',
        `${one('kicker') || (team ? `${team} kicker` : 'The kicker')} ${t === 'Field Goal Good' ? 'made' : 'missed'} ${g.article(`${len !== null && len > 0 ? `${len}-yard ` : ''}field goal`)}`);
    }
    case 'Blocked Field Goal':
    case 'Blocked Field Goal Touchdown': {
      const k = one('kicker') || (team ? `${team} kicker` : 'The kicker');
      // The `blocker` role is not reliable in the archives (it names another player on some rows),
      // so the blocker is not named.
      const td = t.endsWith('Touchdown') ? g.sentence(one('scorer') ? `${one('scorer')} scored a touchdown on the play` : 'A touchdown was scored on the play') : '';
      return done('fg-blocked', `${k} had a field goal try blocked`, 'outline', td);
    }
    case 'Punt': {
      const who = one('punter') || (team ? `${team} punter` : 'The punter');
      return done('punt', `${who} punted${kickLen}${sit}${kickOutcome()}`, 'template', stop);
    }
    case 'Kickoff': {
      const who = one('kicker') || (team ? `${team} kicker` : 'The kicker');
      // A scoring kickoff (a fumble returned for a touchdown) states it only with a scorer role.
      const koTd = row.scoring === true && one('scorer') ? g.sentence(`${one('scorer')} scored a touchdown on the play`) : '';
      return done('kickoff', `${who} kicked off${kickLen}${kickOutcome()}`, 'template', g.sentences(stop, koTd));
    }
    case 'Kickoff Return Touchdown':
    case 'Punt Return Touchdown': {
      const kicker = t.startsWith('Kickoff') ? one('kicker') : one('punter');
      const r = returner || one('scorer') || 'The returner';
      const what = t.startsWith('Kickoff') ? 'kickoff' : 'punt';
      // A row marked not scoring (a touchdown taken off) states no touchdown.
      if (row.scoring === false) return done('return-td', `${r} returned ${kicker ? `${kicker}'s` : 'the'} ${what}`, 'template', stop);
      return done('return-td', `${r} returned ${kicker ? `${kicker}'s` : 'the'} ${what} for a touchdown`, 'template', tdPat());
    }
    case 'Blocked Punt':
    case 'Blocked Punt Touchdown': {
      const p = one('punter') || (team ? `${team} punter` : 'The punter');
      const td = t.endsWith('Touchdown') ? g.sentence(one('scorer') ? `${one('scorer')} scored a touchdown on the play` : 'A touchdown was scored on the play') : '';
      return done('punt-blocked', `${p} had a punt blocked${sit}`, 'outline', g.sentences(td, t.endsWith('Touchdown') ? tdPat() : ''));
    }
    case 'Pass Interception Return':
    case 'Interception Return Touchdown': {
      const who = passer || (team ? `${team} passer` : 'The passer');
      // The returner is the interceptor on every archived row; passDefender can name another defender.
      const d = returner || one('passDefender');
      const ret = t.endsWith('Touchdown')
        ? g.sentence(`${one('scorer') || d || 'The defense'} returned it for a touchdown`)
        : ''; // No field shows a return (touchbacks and no-gain returns carry a returner too).
      return done('interception', `${who} was intercepted${d ? ` by ${d}` : ''}${sit}`, 'template', g.sentences(ret, stop, t.endsWith('Touchdown') ? tdPat() : ''));
    }
    case 'Fumble Recovery (Own)':
    case 'Fumble Recovery (Opponent)':
    case 'Sack Opp Fumble Recovery':
    case 'Fumble Return Touchdown':
    case 'Muffed Punt Recovery (Opponent)': {
      const muff = t.startsWith('Muffed');
      // Only the fumbler role names a fumbler, and no lead-in play is stated: passer and receiver
      // roles also appear on incompletions, and the roles carry no event order.
      const f = one('fumbler') || (muff ? returner : null);
      const sackBy = t.startsWith('Sack') ? all('sackedBy') : [];
      const first = muff
        ? `${f || 'The returner'} muffed the punt${sit}`
        : sackBy.length && passer && f === passer
          ? `${passer} was sacked by ${g.joinList(sackBy)} and fumbled${sit}`
          : f ? `${f} fumbled${sit}` : `There was a fumble${sit}`;
      const forced = one('forcedBy') && !muff ? `, forced by ${one('forcedBy')}` : '';
      const rec = one('recoverer');
      // A touchdown is stated from the type, or from `scoring` with a scorer role (named alone).
      const scored = t.endsWith('Touchdown') || (row.scoring === true && !!one('scorer'));
      const td = scored ? g.sentence(one('scorer') ? `${one('scorer')} scored a touchdown on the play` : 'A touchdown was scored on the play') : '';
      return done('fumble', `${first}${forced}${rec ? `; ${rec} recovered it` : ''}`, 'outline', g.sentences(td, scored ? tdPat() : ''));
    }
    case 'Safety': {
      const by = all('sackedBy');
      // Only the two shapes the roles settle; anything else (an interception or a return downed in
      // the end zone, a penalty) says only that a safety was scored.
      const other = roles.passDefender || roles.returner || roles.fumbler || roles.recoverer;
      if (passer && by.length && !other) return done('safety', `${passer} was sacked by ${g.joinList(by)} for a safety`, 'outline');
      if (one('rusher') && !passer && !other) return done('safety', `${one('rusher')} was downed for a safety`, 'outline');
      return done('safety', 'A safety was scored', 'outline');
    }
    case 'Defensive 2pt Conversion':
      return done('def-2pt', `${one('scorer') || returner || 'The defense'} returned a two-point try for two points`, 'outline');
    case 'Penalty': {
      if (penalties.length) {
        const [firstClause, ...rest] = penalties.map((p) => penaltyClause(p));
        return { key: 'penalty', tier: 'template', text: g.sentences(firstClause.replace(/\.$/, `${sit}.`), ...rest, noPlay ? 'No play.' : '', reviewed ? `The play was reviewed${reversed ? ' and reversed' : ''}.` : '') };
      }
      const who = one('penalized');
      const main = who ? `${who} was flagged${sit}` : `A penalty was called${sit}`;
      return { key: 'penalty', tier: 'template', text: g.sentences(g.sentence(main), noPlay ? 'No play.' : '', reviewed ? `The play was reviewed${reversed ? ' and reversed' : ''}.` : '') };
    }
    case 'Timeout':
      // `side` on a timeout row is not the calling team (it follows the ball), and no field names
      // the caller, so no team is named.
      return fixed('timeout', 'A timeout was called');
    case 'Official Timeout':
      return fixed('timeout-official', 'The officials stopped the clock');
    case 'Two-minute warning':
      return fixed('two-minute', 'Two-minute warning');
    case 'End Period':
      return fixed('end-period', Number.isInteger(row.period) ? (row.period <= 4 ? `The ${g.ordinalWord(row.period)} quarter ended` : `The ${g.ordinalWord(row.period - 4)} overtime ended`) : 'The quarter ended');
    case 'End of Half':
      return fixed('end-half', 'The first half ended');
    case 'End of Regulation':
      return fixed('end-regulation', 'Regulation ended');
    case 'End of Game':
      return fixed('end-game', 'The game ended');
    default: {
      const who = team ? ` for ${team}` : '';
      return done('generic', `Play logged${who}${sit}`, 'generic');
    }
  }

  function stripArticle(w) {
    return w.replace(/^(a|an) /, '');
  }
}

/** Validates nfl.penalties (fail closed) and fills each clause's player name from participants. */
function readPenalties(list, g) {
  if (list === undefined || list === null) return [];
  if (!Array.isArray(list)) throw new g.PlayTextError('nfl.penalties: not an array');
  return list.map((p, i) => {
    const at = `nfl.penalties.${i}`;
    if (!g.isObj(p)) throw new g.PlayTextError(`${at}: not an object`);
    if (typeof p.foul !== 'string' || !Object.hasOwn(FOULS, p.foul)) throw new g.PlayTextError(`${at}.foul: ${JSON.stringify(p.foul)} is not an allowed value`);
    if (typeof p.enforcement !== 'string' || !ENFORCEMENTS.includes(p.enforcement)) throw new g.PlayTextError(`${at}.enforcement: ${JSON.stringify(p.enforcement)} is not an allowed value`);
    if (typeof p.declined !== 'boolean') throw new g.PlayTextError(`${at}.declined: required true or false`);
    if (typeof p.offsetting !== 'boolean') throw new g.PlayTextError(`${at}.offsetting: required true or false`);
    return {
      teamSide: g.oneOf(p.teamSide, TEAM_SIDES, `${at}.teamSide`),
      athleteId: p.athleteId === undefined || p.athleteId === null ? null : String(p.athleteId),
      name: g.str(p.name),
      foul: p.foul,
      yards: g.intIn(p.yards, 0, 49, `${at}.yards`),
      enforcement: p.enforcement,
      declined: p.declined,
      offsetting: p.offsetting,
    };
  });
}
