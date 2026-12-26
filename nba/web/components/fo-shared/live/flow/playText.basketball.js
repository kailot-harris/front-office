/**
 * Basketball wording table for playText.js (NBA and WNBA share it). NBA_analytics#589.
 *
 * Reads only structured fields: `type` (the provider's event label, used as a key and never
 * echoed), `side`, `scoring`, `period`, and the sport block's `shooting`, `pointsAttempted`,
 * `athleteNames` (position is the role: on a made shot the second name assisted, on a missed
 * shot the second blocked, on a steal-type turnover the second stole, on a substitution the
 * first entered), and the approved new fields `distanceFt` and `reviewSide`.
 * Field tables: PLAY-TEXT-FIELDS.md (this folder) section 3.
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

/** Regulation periods per league (four quarters in both). Not read from the game: see the end-period branch. */
export const REGULATION_PERIODS = Object.freeze({ nba: 4, wnba: 4 });

/** Shot kinds, first match wins: [label pattern, site word]. Checked against the lower-case label. */
export const SHOT_KINDS = Object.freeze([
  [/alley oop.*dunk|dunk.*alley oop/, 'alley-oop dunk'],
  [/alley oop/, 'alley-oop layup'],
  [/putback dunk|tip dunk/, 'putback dunk'],
  [/putback/, 'putback layup'],
  [/tip/, 'tip-in'],
  [/dunk/, 'dunk'],
  [/layup|finger roll/, 'layup'],
  [/hook/, 'hook shot'],
  [/heave/, 'heave'],
  [/float/, 'floater'],
  [/step back/, 'step-back jumper'],
  [/pull ?up/, 'pull-up jumper'],
  [/fade ?away/, 'fadeaway'],
  [/bank/, 'bank shot'],
  [/no shot/, 'shot'],
  [/jump|shot/, 'jumper'],
]);
/** Kinds that become "... three" on a three-point try (the rest become "three-point ..."). */
const JUMPER_THREES = Object.freeze({ jumper: 'three', 'step-back jumper': 'step-back three', 'pull-up jumper': 'pull-up three', fadeaway: 'fadeaway three', 'bank shot': 'banked three' });

/** Turnover kinds: [label pattern, verb phrase, steal clause allowed]. */
export const TURNOVERS = Object.freeze([
  [/out of bounds - bad pass/, 'threw the ball out of bounds', false],
  [/out of bounds - lost ball/, 'lost the ball out of bounds', false],
  [/out of bounds - step/, 'turned it over by stepping out', false],
  [/bad pass/, 'threw a bad pass', true],
  [/lost ball/, 'lost the ball', true],
  [/offensive foul/, 'turned it over on an offensive foul', false],
  [/shot clock/, 'ran out the shot clock', false],
  [/travel/, 'was called for traveling', false],
  [/back ?court/, 'was called for a backcourt violation', false],
  [/3-second/, 'was called for three seconds in the lane', false],
  [/5-second/, 'was called for a five-second violation', false],
  [/8-second/, 'was called for an eight-second violation', false],
  [/double dribble/, 'was called for a double dribble', false],
  [/disc dribble/, 'was called for a discontinued dribble', false],
  [/palming/, 'was called for carrying the ball', false],
  [/kicked ball/, 'turned it over on a kicked ball', false],
  [/inbound/, 'turned it over on the inbound', false],
  [/lane violation/, 'turned it over on a lane violation', false],
  [/illegal assist/, 'turned it over on an illegal assist', false],
  [/jumpball violation|jump ball violation/, 'turned it over on a jump-ball violation', false],
  [/goaltending/, 'was called for offensive goaltending', false],
  [/basket from below/, 'turned it over by shooting from below the basket', false],
  [/opposite basket/, 'turned it over by shooting at the wrong basket', false],
  [/^turnover$/, 'turned the ball over', true],
]);

/** Fouls: [label pattern, noun phrase]. Checked against the lower-case label. */
export const FOULS = Object.freeze([
  [/double technical/, 'a double technical'],
  [/double personal/, 'a double foul'],
  [/flopping/, 'a technical for flopping'],
  [/hanging/, 'a technical for hanging on the rim'],
  [/delay technical/, 'a technical for delay'],
  [/3-seconds technical/, 'a defensive three-second technical'],
  [/too many players/, 'a technical for too many players'],
  [/technical/, 'a technical foul'],
  [/flagrant foul type 2/, 'a flagrant 2 foul'],
  [/flagrant/, 'a flagrant 1 foul'],
  [/offensive charge/, 'a charge'],
  [/shooting/, 'a shooting foul'],
  [/offensive/, 'an offensive foul'],
  [/loose ball/, 'a loose-ball foul'],
  [/take/, 'a take foul'],
  [/clear path/, 'a clear-path foul'],
  [/away from play/, 'a foul away from the play'],
  [/personal|^foul$/, 'a personal foul'],
]);

/** Other violations: [label pattern, noun phrase]. */
export const VIOLATIONS = Object.freeze([
  [/kicked ball/, 'a kicked ball'],
  [/delay of game/, 'delay of game'],
  [/defensive goaltending|^goaltending$/, 'goaltending'],
  [/double lane/, 'a double lane violation'],
  [/^lane$/, 'a lane violation'],
]);

const REVIEW_RESULT = Object.freeze([
  [/overturned/, 'the call was overturned'],
  [/stands|supported/, 'the call stood'],
]);
export const REVIEW_SIDES = Object.freeze(['home', 'away', 'official', 'unknown']);

const FREE_THROW_KIND = Object.freeze([
  [/technical/, 'technical free throw'],
  [/flagrant/, 'flagrant free throw'],
  [/clear path/, 'clear-path free throw'],
]);

const pick = (table, label) => {
  for (const row of table) if (row[0].test(label)) return row;
  return null;
};

/** Every fixed phrase this table writes (for the banned-word test). */
export function phrases() {
  return [
    ...SHOT_KINDS.map((r) => r[1]), ...Object.values(JUMPER_THREES), 'three-point',
    ...TURNOVERS.map((r) => r[1]), ...FOULS.map((r) => r[1]), ...VIOLATIONS.map((r) => r[1]),
    ...REVIEW_RESULT.map((r) => r[1]), ...FREE_THROW_KIND.map((r) => r[1]),
    'made', 'missed', 'assisted by', 'blocked by', 'free throw', 'of', 'foot',
    'grabbed an offensive rebound', 'grabbed a defensive rebound', 'took a team rebound', 'grabbed a rebound',
    'came away with the steal', 'checked in for', 'checked in', 'went to the bench',
    'jumped for the ball against', 'won the tip to', 'controlled it', 'jump ball',
    'called a timeout', 'The officials stopped play for a timeout', 'A timeout was called', 'was called for', 'were called for',
    'was ejected', 'An ejection was called against the', 'An ejection was called',
    'challenged the call', 'A coach\'s challenge was reviewed', 'The officials reviewed the play',
    'The', 'quarter ended', 'overtime ended', 'The period ended', 'the', 'of', 'free throws', 'The game ended', 'Play logged for', 'Play logged',
    'A player', 'A shooter', 'turned the ball over', 'was called',
  ];
}

/**
 * @returns {{ text: string, tier: 'template' | 'generic', key: string }}
 */
export function describe(sport, row, game, g) {
  const block = g.isObj(row[sport]) ? row[sport] : {};
  const label = String(row.type ?? '').toLowerCase().replace(/\s+/g, ' ').trim();
  const names = Array.isArray(block.athleteNames) ? block.athleteNames.map((n) => g.str(n)) : [];
  const [A, B, C] = names;
  const team = g.teamName(game, row.side);
  const actor = A || team;
  const distance = g.intIn(block.distanceFt, 0, 94, `${sport}.distanceFt`);
  const reviewSide = g.oneOf(block.reviewSide, REVIEW_SIDES, `${sport}.reviewSide`);
  const made = g.flag(row.scoring, 'scoring');
  const done = (key, s, tier = 'template') => ({ key, tier, text: g.sentence(s) });

  // Free throws (before shots: a free throw row also carries shooting=true on some feeds).
  if (/^free throw/.test(label)) {
    const kind = (pick(FREE_THROW_KIND, label) || [null, 'free throw'])[1];
    const m = label.match(/(\d) of (\d)/);
    const n = m ? Number(m[1]) : null;
    const of = m ? Number(m[2]) : null;
    const what = m && of > 1 ? `the ${g.ordinalWord(n)} of ${g.numberWord(of)} ${kind}s` : `the ${kind}`;
    return done('free-throw', `${A || 'A shooter'} ${made ? 'made' : 'missed'} ${what}`);
  }

  if (!/turnover|foul|violation|technical/.test(label) && (block.shooting === true || /(^| )(shot|layup|dunk)( |$)/.test(label))) {
    let kind = (pick(SHOT_KINDS, label) || [null, 'shot'])[1];
    if (block.pointsAttempted === 3) kind = JUMPER_THREES[kind] || `three-point ${kind}`;
    const measured = distance !== null && distance > 0 ? `${distance}-foot ${kind}` : kind;
    const who = A || (team ? `${team}` : 'A player');
    if (made) return done('shot-made', `${who} made ${g.article(measured)}${B ? `, assisted by ${B}` : ''}`);
    return done('shot-missed', `${who} missed ${g.article(measured)}${B ? `, blocked by ${B}` : ''}`);
  }

  if (/rebound/.test(label)) {
    const kind = /offensive/.test(label) ? 'an offensive rebound' : /defensive/.test(label) ? 'a defensive rebound' : 'a rebound';
    if (A) return done('rebound', `${A} grabbed ${kind}`);
    return done('rebound-team', `${team || 'The team'} took a team rebound`);
  }

  if (label === 'substitution') {
    if (A && B) return done('substitution', `${A} checked in for ${B}`);
    if (A) return done('substitution', `${A} checked in`);
    if (B) return done('substitution', `${B} went to the bench`);
    return done('substitution', `${team || 'A team'} made a substitution`, 'generic');
  }

  if (/^jump ?ball$/.test(label)) {
    if (A && B) return done('jump-ball', `${A} jumped for the ball against ${B}${C ? `; ${C} controlled it` : ''}`);
    return done('jump-ball', `${A ? `${A} took part in a jump ball` : 'Jump ball'}`, A ? 'template' : 'generic');
  }

  if (/timeout/.test(label) && !/^no timeout$/.test(label)) {
    if (/official/.test(label)) return done('timeout-official', 'The officials stopped play for a timeout');
    if (!team) return done('timeout', 'A timeout was called');
    return done('timeout', `${team} called a timeout`);
  }

  if (label === 'end period') {
    // Overtime is any period past the league's regulation count. That count is fixed per league
    // (REGULATION_PERIODS); it is never read from the game, because `game.periods` is the number
    // of periods played, which already includes the overtimes (front-office#523).
    const regular = REGULATION_PERIODS[sport] ?? REGULATION_PERIODS.nba;
    const p = Number.isInteger(row.period) && row.period >= 1 ? row.period : null;
    if (p === null) return done('end-period', 'The period ended');
    return done('end-period', p <= regular ? `The ${g.ordinalWord(p)} quarter ended` : `The ${g.ordinalWord(p - regular)} overtime ended`);
  }
  if (label === 'end game') return done('end-game', 'The game ended');

  if (/challenge|review/.test(label)) {
    const result = (pick(REVIEW_RESULT, label) || [null, null])[1];
    const coach = /coach|^challenge/.test(label);
    const by = reviewSide || (row.side === 'home' || row.side === 'away' ? row.side : coach ? 'unknown' : 'official');
    const byTeam = by === 'home' || by === 'away' ? g.teamName(game, by) : null;
    const lead = byTeam ? `${byTeam} challenged the call` : coach ? 'A coach\'s challenge was reviewed' : 'The officials reviewed the play';
    return done('review', `${lead}${result ? `; ${result}` : ''}`);
  }

  if (/ejection/.test(label)) {
    if (A) return done('ejection', `${A} was ejected`);
    // No athlete: it may be a coach, so no player is implied.
    return done('ejection', team ? `An ejection was called against the ${team}` : 'An ejection was called');
  }

  if (/turnover|traveling/.test(label)) {
    const k = pick(TURNOVERS, label.replace(/ turnover$/, '').trim()) || pick(TURNOVERS, label);
    if (!k) return generic();
    const who = A || team || 'A player';
    return done('turnover', `${who} ${k[1]}${k[2] && A && B ? `; ${B} came away with the steal` : ''}`);
  }

  if (/foul|technical|flopping|offensive charge/.test(label)) {
    const k = pick(FOULS, label);
    if (!k) return generic();
    if (/double/.test(label) && A && B) return done('foul-double', `${A} and ${B} were called for ${k[1]}`);
    if (A) return done('foul', `${A} was called for ${k[1]}`);
    if (team) return done('foul-team', `${team} were called for ${k[1]}`);
    return done('foul-none', `${k[1]} was called`);
  }

  {
    const k = pick(VIOLATIONS, label);
    if (k && A) return done('violation', `${A} was called for ${k[1]}`);
    if (k && team) return done('violation', `${team} were called for ${k[1]}`);
    if (k) return done('violation', `${k[1]} was called`);
  }
  return generic();

  function generic() {
    return done('generic', actor ? `Play logged for ${actor}` : 'Play logged', 'generic');
  }
}
