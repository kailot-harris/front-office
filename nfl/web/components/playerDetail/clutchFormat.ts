/**
 * Clutch rules shared by the Clutch page and the player panel's Clutch section, so the
 * two cannot drift apart. Moved out of ClutchClient.tsx unchanged (front-office#285).
 */
import type { ClutchProfile } from '@/lib/types';

/** Below the builder's MIN_CLUTCH_PASS_ATTEMPTS a QB has no metrics, rank or archetype (NFL#80). */
export const isClutchQualified = (p: Pick<ClutchProfile, 'provenance'>) => p.provenance === 'REAL_CURRENT_SEASON';

/** Reads the honest #168 field name while remaining compatible with pre-rebuild JSON. */
export const getFourthDownConversionRate = (p: ClutchProfile): number | null =>
  p.fourthDownConversionRate ?? p.fourthDownAggressiveness ?? null;

export const getArchetypeBadgeClass = (archetype: string) => {
  switch (archetype) {
    case 'Elite Ice-in-Veins Finisher':
      return 'bg-emerald-500/10 text-emerald-400 border-emerald-500/30';
    case 'High-Leverage Shotmaker':
      return 'bg-cyan-500/10 text-cyan-400 border-cyan-500/30';
    case 'Poised Late-Game Closer':
      return 'bg-amber-500/10 text-amber-400 border-amber-500/30';
    case 'Fragile Under Pressure':
      return 'bg-rose-500/10 text-rose-400 border-rose-500/30';
    case 'Efficient Situational Closer':
      return 'bg-teal-500/10 text-teal-400 border-teal-500/30';
    case 'Game Manager Under Pressure':
      return 'bg-blue-500/10 text-blue-400 border-blue-500/30';
    default:
      return 'bg-slate-800/80 text-slate-400 border-slate-700';
  }
};
