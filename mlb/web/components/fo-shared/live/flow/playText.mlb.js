/**
 * MLB wording table for playText.js. NBA_analytics#589.
 *
 * One row is one plate appearance (or a base-running event). Reads only structured fields:
 * `type` (the feed's event key such as `field_out`, used as a key and never echoed), and the
 * `mlb` block: `outs` and `bases` (after the play), and the approved new fields
 * `athleteNames` [batter, pitcher], `battedBall`, `fielderPos[]`, `strikeoutKind`, `runsScored`,
 * `reviewed`. Field tables: PLAY-TEXT-FIELDS.md (this folder) section 4.
 *
 * Runs: `runsScored` is the runs that crossed the plate on the play, not credited runs batted
 * in, so the wording says the runs scored and never credits the batter (owner, Q1).
 * Dropped on purpose (design 2.3): season running totals, coaches' names.
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

/** Batted ball as an adjective before the hit: "a line-drive single". */
export const BATTED_BALLS = Object.freeze({ ground: 'ground-ball', line: 'line-drive', fly: 'fly-ball', pop: 'pop-up', bunt: 'bunt' });
/** The fielder as a noun, for "caught by the center fielder". */
export const FIELDER_NOUNS = Object.freeze({
  pitcher: 'pitcher', catcher: 'catcher', first_base: 'first baseman', second_base: 'second baseman', third_base: 'third baseman',
  shortstop: 'shortstop', left_field: 'left fielder', center_field: 'center fielder', right_field: 'right fielder',
});
const HIT_NOUNS = Object.freeze({ single: 'single', double: 'double', triple: 'triple' });
export const POSITIONS = Object.freeze({
  pitcher: 'pitcher', catcher: 'catcher', first_base: 'first', second_base: 'second', third_base: 'third',
  shortstop: 'short', left_field: 'left', center_field: 'center', right_field: 'right',
});
export const STRIKEOUT_KINDS = Object.freeze({ swinging: 'swinging', looking: 'looking', bunt: 'on a bunt try', foul_tip: '; strike three was a foul tip', automatic: 'on an automatic strike' });
/** field_out wording by batted ball. */
const OUTS_BY_BALL = Object.freeze({ ground: 'grounded out', line: 'lined out', fly: 'flied out', pop: 'popped out', bunt: 'bunted out' });

/** Batter events: type -> verb phrase (the batter is the subject). */
export const BATTER = Object.freeze({
  single: 'singled', double: 'doubled', triple: 'tripled', home_run: 'homered',
  walk: 'walked', intent_walk: 'was walked intentionally', hit_by_pitch: 'was hit by a pitch',
  force_out: 'hit into a force out', grounded_into_double_play: 'grounded into a double play',
  double_play: 'hit into a double play', triple_play: 'hit into a triple play',
  sac_fly: 'hit a sacrifice fly', sac_bunt: 'laid down a sacrifice bunt',
  sac_fly_double_play: 'hit a sacrifice fly, and the defense turned a double play',
  sac_bunt_double_play: 'laid down a sacrifice bunt, and the defense turned a double play',
  field_error: 'reached base on an error', fielders_choice: 'reached on a fielder\'s choice',
  fielders_choice_out: 'was retired on a fielder\'s choice', catcher_interf: 'reached on catcher\'s interference',
  strikeout_double_play: 'struck out, and the defense turned a double play',
});
const HITS = new Set(['single', 'double', 'triple', 'home_run']);
const BASE = Object.freeze({ '2b': 'second', '3b': 'third', home: 'home', '1b': 'first' });

/** Every fixed phrase this table writes (for the banned-word test). */
export function phrases() {
  return [
    ...Object.values(BATTED_BALLS), ...Object.values(FIELDER_NOUNS), ...Object.values(HIT_NOUNS), ...Object.values(POSITIONS), ...Object.values(STRIKEOUT_KINDS), ...Object.values(OUTS_BY_BALL),
    ...Object.values(BATTER), ...Object.values(BASE),
    'struck out', 'was retired on a ball in play', 'to', 'A batter', 'The pitcher', 'A runner was thrown out trying to steal', 'after a pickoff throw',
    'A runner was picked off at', 'hit', 'caught by the', 'fielded by the', 'threw a wild pitch', 'A passed ball was charged',
    'balked', 'A runner stole', 'A runner was put out on the bases', 'with', 'batting', 'run scored', 'runs scored',
    'The call was reviewed', 'out', 'outs', 'bases empty', 'bases loaded', 'runner on', 'runners on', 'and', 'Play logged with',
  ];
}

/**
 * @returns {{ text: string, tier: 'template' | 'generic', key: string }}
 */
export function describe(sport, row, game, g) {
  const s = g.isObj(row.mlb) ? row.mlb : {};
  const t = String(row.type ?? '').trim();
  const names = Array.isArray(s.athleteNames) ? s.athleteNames : [];
  const batterName = g.str(names[0]);
  const pitcherName = g.str(names[1]);
  const batter = batterName || 'A batter';
  const pitcher = pitcherName || 'The pitcher';

  const ball = g.oneOf(s.battedBall, Object.keys(BATTED_BALLS), 'mlb.battedBall');
  const kind = g.oneOf(s.strikeoutKind, Object.keys(STRIKEOUT_KINDS), 'mlb.strikeoutKind');
  const runs = g.intIn(s.runsScored, 0, 4, 'mlb.runsScored');
  const reviewed = g.flag(s.reviewed, 'mlb.reviewed');
  let fielders = [];
  if (s.fielderPos !== undefined && s.fielderPos !== null) {
    if (!Array.isArray(s.fielderPos)) throw new g.PlayTextError('mlb.fielderPos: not an array');
    fielders = s.fielderPos.map((f, i) => {
      if (f === null || f === undefined) throw new g.PlayTextError(`mlb.fielderPos.${i}: empty entry`);
      return g.oneOf(f, Object.keys(POSITIONS), `mlb.fielderPos.${i}`);
    });
  }
  const outs = g.intIn(s.outs, 0, 3, 'mlb.outs');
  const bases = g.intIn(s.bases, 0, 7, 'mlb.bases');

  const state = () => {
    if (outs === null) return '';
    if (outs === 3) return ' (3 outs)';
    const on = bases === null ? null : [bases & 1 ? 'first' : null, bases & 2 ? 'second' : null, bases & 4 ? 'third' : null].filter(Boolean);
    const b = on === null ? '' : on.length === 3 ? ', bases loaded' : on.length ? `, ${on.length > 1 ? 'runners' : 'runner'} on ${g.joinList(on)}` : ', bases empty';
    return ` (${g.plural(outs, 'out')}${b})`;
  };
  const toWhere = fielders.length ? ` to ${POSITIONS[fielders[0]]}` : '';
  const chain = fielders.length > 1 ? `, ${fielders.map((f) => POSITIONS[f]).join(' to ')}` : toWhere;
  // "Juan Soto singled. 1 run scored. (1 out, runner on first)"
  const finish = (key, main, tier = 'template') => ({
    key, tier,
    text: g.sentences(g.sentence(main), runs ? `${g.plural(runs, 'run')} scored.` : '', reviewed ? 'The call was reviewed.' : '', state().trim()),
  });

  // One fielder: "caught by" (air) or "fielded by" (ground, bunt, unknown); two or more: the chain.
  const byWhom = fielders.length > 1 ? chain
    : fielders.length ? `; ${ball && ball !== 'ground' && ball !== 'bunt' ? 'caught' : 'fielded'} by the ${FIELDER_NOUNS[fielders[0]]}` : '';
  if (t === 'field_out') {
    if (ball) return finish('field-out', `${batter} ${OUTS_BY_BALL[ball]}${byWhom}`);
    return finish('field-out', `${batter} was retired on a ball in play${byWhom}`);
  }
  if (t === 'strikeout') return finish('strikeout', `${batter} struck out${kind ? `${STRIKEOUT_KINDS[kind].startsWith(';') ? '' : ' '}${STRIKEOUT_KINDS[kind]}` : ''}`);
  if (Object.hasOwn(BATTER, t)) {
    if (Object.hasOwn(HIT_NOUNS, t) && ball) return finish(t, `${batter} hit ${g.article(`${BATTED_BALLS[ball]} ${HIT_NOUNS[t]}`)}${toWhere}`);
    const where = HITS.has(t) || t === 'sac_fly' ? toWhere : /double_play|triple_play|force_out|fielders_choice/.test(t) ? chain : '';
    return finish(t, `${batter} ${BATTER[t]}${where}`);
  }

  // Base-running events: the runner is not in the fields, so the runner is not named.
  let m;
  // Pickoffs: the fielder who made the pickoff is not in the fields (it may be the catcher), so no one is named.
  if ((m = t.match(/^pickoff_caught_stealing_(2b|3b|home)$/))) return finish('pickoff-cs', `A runner was thrown out trying to steal ${BASE[m[1]]} after a pickoff throw`);
  // The batter is not named: what athleteNames[0] holds on runner events is not yet verified.
  if ((m = t.match(/^caught_stealing_(2b|3b|home)$/))) return finish('caught-stealing', `A runner was thrown out trying to steal ${BASE[m[1]]}`);
  if ((m = t.match(/^pickoff_(1b|2b|3b)$/))) return finish('pickoff', `A runner was picked off at ${BASE[m[1]]}`);
  if ((m = t.match(/^stolen_base_(2b|3b|home)$/))) return finish('stolen-base', `A runner stole ${BASE[m[1]]}`);
  if (t === 'wild_pitch') return finish('wild-pitch', `${pitcher} threw a wild pitch`);
  if (t === 'passed_ball') return finish('passed-ball', 'A passed ball was charged');
  if (t === 'balk') return finish('balk', `${pitcher} balked`);
  if (t === 'other_out') return finish('other-out', 'A runner was put out on the bases');
  return finish('generic', batterName ? `Play logged with ${batterName} batting` : 'Play logged', 'generic');
}
