/**
 * Reading the shared flow layer's sport list (sports.json; front-office#429). Types in
 * sports.d.ts. The landing page (#435) and the sport apps read the same file, so a sport
 * switches on everywhere at once when it passes its match check.
 */
export const FLAGS = ['modelPresent', 'archivesPresent', 'matchCheckPassed'];

/** Problems with a sport list ([] when valid). */
export function sportListProblems(list) {
  const out = [];
  if (list == null || typeof list !== 'object') return ['sport list: not an object'];
  if (list.schema_version !== 1) out.push('schema_version: not 1');
  if (list.sports == null || typeof list.sports !== 'object') return [...out, 'sports: not an object'];
  for (const [sport, e] of Object.entries(list.sports)) {
    if (e == null || typeof e !== 'object') { out.push(`sports.${sport}: not an object`); continue; }
    for (const f of FLAGS) if (typeof e[f] !== 'boolean') out.push(`sports.${sport}.${f}: not true or false`);
    if (e.matchCheckPassed === true && !(e.modelPresent === true && e.archivesPresent === true)) {
      out.push(`sports.${sport}.matchCheckPassed: true without a model and archives`);
    }
  }
  return out;
}

/** Whether a sport gets Replay and live win probability: all three flags true (false for an unknown sport). */
export function replayReady(list, sport) {
  const e = list && list.sports ? list.sports[sport] : null;
  return !!e && FLAGS.every((f) => e[f] === true);
}

/** The sports that are ready, in list order. */
export const readySports = (list) => Object.keys((list && list.sports) || {}).filter((s) => replayReady(list, s));
