/**
 * "How this is computed" link on every live card that shows a win probability
 * (front-office#352). It points at the live model's section of the matchups
 * methodology page (app/matchups/methodology/page.tsx, section id "live").
 */
import Link from 'next/link';

/** The live win-probability methodology section. `trailingSlash` is on, so the slash before the hash is deliberate. */
export const LIVE_METHODOLOGY_HREF = '/matchups/methodology/#live';

export const HOW_COMPUTED_TEXT = 'How this is computed';

export function HowComputedLink({ testId }: { testId?: string }) {
  return (
    <Link
      href={LIVE_METHODOLOGY_HREF}
      data-testid={testId}
      className="inline-flex min-h-6 items-center text-[11px] font-mono underline underline-offset-2"
      style={{ color: 'var(--fo-link, var(--fo-accent-text))' }}
    >
      {HOW_COMPUTED_TEXT}
    </Link>
  );
}
