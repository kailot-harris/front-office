/**
 * Freshness and source line for data pages (front-office#267, humanity rubric D4).
 *
 *   Updated 2026-12-08 · Source: ESPN via hoopR
 *   Updated 2026-12-08 · Source: ESPN via hoopR · 2 days old, a daily update was missed
 *
 * Framework-free ES module with no imports (like liveBudget.js), so the plain-HTML landing page
 * could load it too. Types live in freshness.d.ts beside this file. The React line is
 * DataFreshness.tsx.
 *
 * Rules:
 *   - The time is the payload's own generated_at (or generatedAt), never the build time. A payload
 *     without one shows no line at all, rather than a guessed time.
 *   - Stale means more than STALE_AFTER_HOURS old while the sport is in season: the same 26 h
 *     limit as the live-site freshness alert (tools/check_live_freshness.mjs, front-office#411),
 *     which allows a daily run plus a couple of hours. Off-season (season_state "offseason" in
 *     the sport's landing_digest.json) never counts as stale, because nothing is published daily
 *     then; the alert treats it the same way by default.
 *   - Age is measured in the visitor's browser against the clock at view time, not at build time:
 *     a static page goes on being served long after it was built, which is exactly the stale case.
 */

/** Hours after which in-season data counts as stale (front-office#411's DEFAULT_MAX_AGE_HOURS). */
export const STALE_AFTER_HOURS = 26;

const asIso = (v) => (typeof v === 'string' && v.trim() !== '' ? v.trim() : null);

function stampOf(item) {
  if (!item || typeof item !== 'object' || Array.isArray(item)) return null;
  // Most builders write generated_at; a few (clutch, defense, player DNA) write generatedAt.
  return asIso(item.generated_at) ?? asIso(item.generatedAt);
}

/**
 * The generated_at to show for one or more payloads: the latest valid stamp among them. An array
 * payload (one row per team or player) counts each row's stamp. Null when none has one.
 */
export function payloadGeneratedAt(...payloads) {
  let best = null;
  for (const p of payloads) {
    const stamps = Array.isArray(p) ? p.map(stampOf) : [stampOf(p)];
    for (const iso of stamps) {
      if (!iso) continue;
      const t = Date.parse(iso);
      if (Number.isNaN(t)) continue;
      if (!best || t > best.t) best = { iso, t };
    }
  }
  return best ? best.iso : null;
}

const pad = (n) => String(n).padStart(2, '0');
const DATE_ONLY = /^\d{4}-\d{2}-\d{2}$/;

/**
 * 'YYYY-MM-DD', the UTC date of the payload stamp, or null when it does not parse. The line
 * shows the date only (owner, 2026-12-11: "just the date"); the full timestamp stays in the
 * <time dateTime> attribute and the stale check still uses it. A date-only value is kept as is.
 */
export function formatUpdatedStamp(generatedAt) {
  const iso = asIso(generatedAt);
  if (!iso) return null;
  const t = Date.parse(iso);
  if (Number.isNaN(t)) return null;
  const d = new Date(t);
  const day = `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
  return DATE_ONLY.test(iso) ? iso : day;
}

/** True only for the one season_state that means nothing is published daily. */
export function isOffseason(seasonState) {
  return seasonState === 'offseason';
}

/**
 * Whether the data is stale at `nowMs`, and how old it is.
 *
 * @param {object} args
 * @param {string|null|undefined} args.generatedAt
 * @param {number} [args.nowMs]
 * @param {string|null} [args.seasonState]  the sport's landing_digest.json season_state
 * @param {number} [args.maxAgeHours]       defaults to STALE_AFTER_HOURS; never below 1
 * @returns {{ ageHours: number|null, stale: boolean }}
 */
export function freshnessState({ generatedAt, nowMs = Date.now(), seasonState = null, maxAgeHours = STALE_AFTER_HOURS }) {
  const iso = asIso(generatedAt);
  const t = iso ? Date.parse(iso) : NaN;
  if (Number.isNaN(t) || !Number.isFinite(nowMs)) return { ageHours: null, stale: false };
  // A date-only stamp means "some time that day": measure from the end of the day, so a payload
  // dated today is never called stale in the morning.
  const at = DATE_ONLY.test(iso) ? t + 86_400_000 : t;
  const ageHours = Math.max(0, (nowMs - at) / 3_600_000);
  const limit = Number.isFinite(maxAgeHours) ? Math.max(1, maxAgeHours) : STALE_AFTER_HOURS;
  return { ageHours, stale: !isOffseason(seasonState) && ageHours > limit };
}

/** '30 hours old' under two days, then '3 days old'. */
export function describeAge(ageHours) {
  if (!Number.isFinite(ageHours)) return null;
  if (ageHours < 48) {
    const h = Math.floor(ageHours);
    return `${h} hour${h === 1 ? '' : 's'} old`;
  }
  const d = Math.floor(ageHours / 24);
  return `${d} days old`;
}

/** The note shown after the source when the data is stale. */
export function staleNote(ageHours) {
  const age = describeAge(ageHours);
  return age ? `${age}, a daily update was missed` : null;
}
