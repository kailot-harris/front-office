'use client';
/**
 * "Why the model said this" block for the game detail (WM-1, front-office#320).
 *
 * A headline sentence, then the factors as bars pushing toward one team or the other
 * (away to the left, home to the right), each with its size in words and its plain
 * description. The top factors show; the rest fold behind "Show all". The model run time
 * (`generated_at`) and a link to the sport's methodology page close the block.
 *
 * Input is one `WhyModelInput` (whyFactors.ts), built by each sport's adapter. When a game
 * has no factors (`input` null, or no factor with a size) the block is one short line,
 * "No breakdown for this game.", never an empty frame.
 *
 * Bars say their direction in text as well as by side, so nothing rests on colour; the
 * home side uses the sport accent, the away side the text colour. --fo-* tokens only.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import Link from 'next/link';
import { useId, useMemo, useState } from 'react';
import {
  factorSizeText,
  generatedAtText,
  sortFactors,
  whyHeadline,
  type WhyModelInput,
  type WhyTeamName,
} from './whyFactors';

export interface WhyModelBlockProps {
  /** The game's factors; null or undefined when the sport has none for this game. */
  input: WhyModelInput | null | undefined;
  /** Display name for a team code (e.g. "Boston"); defaults to the code. */
  teamName?: WhyTeamName;
  /** App-relative link to the sport's forecast methodology page (Link adds the basePath). */
  methodologyHref: string;
  /** Factors shown before "Show all". */
  topN?: number;
  /** Heading level for the block title. */
  headingLevel?: 2 | 3 | 4;
  /** True while the sport is still fetching the factors. */
  loading?: boolean;
}

const WHY_CSS = `
.fo-why{display:flex;flex-direction:column;gap:var(--fo-space-3);color:var(--fo-text);font-family:var(--fo-font-sans);font-size:var(--fo-text-sm)}
.fo-why p{margin:0}
.fo-why h2,.fo-why h3,.fo-why h4{margin:0;font-size:var(--fo-text-base);font-weight:var(--fo-weight-bold)}
.fo-why-headline{font-size:var(--fo-text-base);line-height:1.45}
.fo-why-muted{color:var(--fo-text-muted);font-size:var(--fo-text-xs)}
.fo-why-axis{display:grid;grid-template-columns:1fr 1fr;font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
.fo-why-axis span:last-child{text-align:right}
.fo-why-list{list-style:none;margin:0;padding:0;display:flex;flex-direction:column;gap:var(--fo-space-3)}
.fo-why-item{display:flex;flex-direction:column;gap:var(--fo-space-1);padding-top:var(--fo-space-2);border-top:1px solid var(--fo-border)}
.fo-why-row{display:flex;flex-wrap:wrap;align-items:baseline;justify-content:space-between;gap:var(--fo-space-2)}
.fo-why-label{font-weight:var(--fo-weight-bold)}
.fo-why-size{font-family:var(--fo-font-mono);font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
.fo-why-bar{display:block;width:100%;height:10px}
.fo-why-bar .track{fill:var(--fo-border);fill-opacity:.35}
.fo-why-bar .mid{stroke:var(--fo-text-muted);stroke-width:1}
.fo-why-bar .home{fill:var(--fo-accent)}
.fo-why-bar .away{fill:var(--fo-text);fill-opacity:.7}
.fo-why-desc{color:var(--fo-text-muted)}
.fo-why button{align-self:flex-start;min-height:44px;padding:0 var(--fo-space-3);border:1px solid var(--fo-border-strong);
  border-radius:var(--fo-radius);background:transparent;color:var(--fo-text);cursor:pointer;font:inherit}
.fo-why a{color:var(--fo-link, var(--fo-accent-text));text-decoration:underline;text-underline-offset:2px}
.fo-why :focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-focus, var(--fo-accent));outline-offset:2px}
.fo-why-foot{display:flex;flex-wrap:wrap;gap:var(--fo-space-3);justify-content:space-between;align-items:baseline}
`;

export function WhyModelBlock({
  input,
  teamName = (c) => c,
  methodologyHref,
  topN = 5,
  headingLevel = 3,
  loading = false,
}: WhyModelBlockProps): JSX.Element {
  const [showAll, setShowAll] = useState(false);
  const headingId = useId();
  const listId = useId();
  const factors = useMemo(() => (input ? sortFactors(input.factors) : []), [input]);
  const H = `h${headingLevel}` as 'h2' | 'h3' | 'h4';

  if (loading) {
    return (
      <p className="fo-why-muted" data-testid="why-model-loading">
        Loading the model&rsquo;s reasons…
      </p>
    );
  }
  if (!input || factors.length === 0) {
    return (
      <p data-testid="why-model-empty" style={{ margin: 0, color: 'var(--fo-text-muted)', fontSize: 'var(--fo-text-sm)' }}>
        No breakdown for this game.
      </p>
    );
  }

  const home = teamName(input.home_team);
  const away = teamName(input.away_team);
  const max = Math.max(...factors.map((f) => f.size));
  const shown = showAll ? factors : factors.slice(0, topN);
  const hidden = factors.length - shown.length;

  return (
    <section className="fo-why" aria-labelledby={headingId} data-testid="why-model" data-unit={input.unit}>
      <style dangerouslySetInnerHTML={{ __html: WHY_CSS }} />
      <H id={headingId}>Why the model said this</H>
      <p className="fo-why-headline" data-testid="why-model-headline">
        {whyHeadline(input, teamName)}
      </p>
      {input.note ? <p className="fo-why-muted" data-testid="why-model-note">{input.note}</p> : null}
      <div className="fo-why-axis" aria-hidden="true">
        <span>&larr; toward {away}</span>
        <span>toward {home} &rarr;</span>
      </div>
      <ul className="fo-why-list" id={listId} data-testid="why-model-factors">
        {shown.map((f) => {
          const w = max > 0 ? (f.size / max) * 50 : 0;
          const toward = f.favors === 'home' ? home : away;
          return (
            <li key={f.key} className="fo-why-item" data-testid="why-model-factor" data-key={f.key} data-favors={f.favors}>
              <div className="fo-why-row">
                <span className="fo-why-label">{f.label}</span>
                <span className="fo-why-size">
                  {factorSizeText(f, input)} toward {toward}
                </span>
              </div>
              <svg className="fo-why-bar" viewBox="0 0 100 10" preserveAspectRatio="none" aria-hidden="true">
                <rect className="track" x="0" y="0" width="100" height="10" />
                <rect className={f.favors} x={f.favors === 'home' ? 50 : 50 - w} y="1" width={w} height="8" />
                <line className="mid" x1="50" y1="0" x2="50" y2="10" />
              </svg>
              {f.description ? <p className="fo-why-desc">{f.description}</p> : null}
            </li>
          );
        })}
      </ul>
      {factors.length > topN ? (
        <button
          type="button"
          aria-expanded={showAll}
          aria-controls={listId}
          onClick={() => setShowAll((v) => !v)}
          data-testid="why-model-toggle"
        >
          {showAll ? `Show the top ${topN}` : `Show all ${factors.length} factors (${hidden} more)`}
        </button>
      ) : null}
      <p className="fo-why-muted">
        {input.unit === 'points'
          ? 'Each bar is points of the projected winning margin.'
          : 'Each bar is how far that factor moves the win chance on its own; together they make the forecast.'}
      </p>
      <div className="fo-why-foot">
        <span className="fo-why-muted" data-testid="why-model-generated">
          Model run {generatedAtText(input.generated_at)}
          {input.model_label ? ` · ${input.model_label}` : ''}
        </span>
        <Link href={methodologyHref} data-testid="why-model-methodology">
          How the forecast works
        </Link>
      </div>
    </section>
  );
}

export default WhyModelBlock;
