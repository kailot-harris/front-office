/**
 * "Why the model said this" (WM-1, front-office#320): one block for the game detail panel,
 * the same in every sport. It is a drawer, closed to one line (the title, and the biggest
 * factor when it fits beside it) until the reader opens it. Inside: a headline sentence, then each factor as a bar pushing toward one
 * team or the other with its plain-language description. The top MODEL_REASONS_TOP factors
 * show; the rest fold behind "Show all". Under them, what the bars measure, the attribution
 * file's date (generated_at) and a link to the sport's methodology page.
 *
 *   <ModelReasonsBlock reasons={nbaModelReasons(file)} methodologyHref="/methodology" />
 *
 * `reasons` comes from the sport's adapter (shape in reasonShape.ts). When it is null or has
 * no factors, the block is one short line, "No breakdown for this game.", never an empty box.
 *
 * - Direction: away team on the left, home team on the right, as the sports' old waterfalls
 *   drew it. Home bars use --fo-accent, away bars --fo-text-muted; each row also names the
 *   team in words, so colour is never the only cue.
 * - The drawer and the "Show all" fold are native <details>, so the block has no hooks and
 *   renders in a server component (static export) as well as a client one.
 * - `id` (default 'why-the-model') is the anchor a deep link scrolls to (?section=why). The
 *   panel that handles that link also opens the drawer: `#why-the-model > details`.
 * - `reasons.second`, when set, is a second model's breakdown: its own h4, intro sentence,
 *   headline with that model's number, bars and fold, under the first. When the first has no
 *   factors, `missing_note` stands in its place and the second still shows.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import Link from 'next/link';
import { formatUpdatedStamp } from './freshness';
import {
  MODEL_REASONS_TOP,
  formatReasonSize,
  hasModelReasons,
  modelReasonsHeadline,
  reasonScaleNote,
  secondReasons,
  type ModelReasonFactor,
  type ModelReasons,
  type ModelReasonsHeadlineInput,
} from './reasonShape';

export interface ModelReasonsBlockProps {
  /** From the sport's adapter; null or no factors shows "No breakdown for this game." */
  reasons: ModelReasons | null;
  /** App-relative link to the sport's methodology page (Link adds the basePath). */
  methodologyHref: string;
  /** How to name a team in text; defaults to its code. */
  teamName?: (team: string) => string;
  /** Factors shown before "Show all". */
  top?: number;
  /** Anchor id for deep links. */
  id?: string;
}

export const MODEL_REASONS_CSS = `
.fo-why{border:1px solid var(--fo-border);
  border-radius:var(--fo-radius);background:var(--fo-surface);color:var(--fo-text);font-size:var(--fo-text-sm);line-height:var(--fo-leading)}
.fo-why-body{display:flex;flex-direction:column;gap:var(--fo-space-2);padding:0 var(--fo-space-3) var(--fo-space-3)}
.fo-why h3{margin:0;font-size:var(--fo-text-base);font-weight:var(--fo-weight-bold)}
.fo-why h4{margin:0;font-size:var(--fo-text-sm);font-weight:var(--fo-weight-bold)}
.fo-why-second{display:flex;flex-direction:column;gap:var(--fo-space-2);margin-top:var(--fo-space-2);padding-top:var(--fo-space-3);border-top:1px solid var(--fo-border)}
.fo-why p{margin:0}
.fo-why-muted{color:var(--fo-text-muted);font-size:var(--fo-text-xs)}
.fo-why-axis{display:flex;justify-content:space-between;font-family:var(--fo-font-mono);font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
.fo-why ol{margin:0;padding:0;list-style:none;display:flex;flex-direction:column;gap:var(--fo-space-2)}
.fo-why li{display:flex;flex-direction:column;gap:var(--fo-space-1);padding-top:var(--fo-space-2);border-top:1px solid var(--fo-border)}
.fo-why-row{display:flex;flex-wrap:wrap;align-items:baseline;justify-content:space-between;gap:var(--fo-space-2)}
.fo-why-label{font-weight:var(--fo-weight-bold)}
.fo-why-size{font-family:var(--fo-font-mono);font-size:var(--fo-text-xs);color:var(--fo-text-muted);white-space:nowrap}
.fo-why-track{position:relative;height:0.5rem;border-radius:var(--fo-radius-sm);background:var(--fo-surface-raised);overflow:hidden}
.fo-why-track::after{content:"";position:absolute;left:50%;top:0;bottom:0;width:1px;background:var(--fo-border)}
.fo-why-fill{position:absolute;top:0;bottom:0}
.fo-why-fill[data-favors="home"]{left:50%;background:var(--fo-accent)}
.fo-why-fill[data-favors="away"]{right:50%;background:var(--fo-text-muted)}
.fo-why details>summary{cursor:pointer;width:max-content;color:var(--fo-link, var(--fo-accent-text));font-weight:var(--fo-weight-medium)}
.fo-why details[open]>summary{margin-bottom:var(--fo-space-2)}
.fo-why details.fo-why-drawer>summary{display:flex;align-items:center;gap:var(--fo-space-2);width:auto;margin:0;padding:var(--fo-space-3);list-style:none;color:var(--fo-text)}
.fo-why-drawer>summary::-webkit-details-marker{display:none}
.fo-why-drawer>summary::after{content:"";flex:none;width:0.45rem;height:0.45rem;margin-right:0.2rem;border:solid var(--fo-text-muted);border-width:0 2px 2px 0;transform:rotate(45deg)}
.fo-why details.fo-why-drawer[open]>summary::after{transform:rotate(-135deg)}
.fo-why-line{flex:1;min-width:0;display:flex;flex-wrap:wrap;align-items:baseline;justify-content:space-between;column-gap:var(--fo-space-2);height:1.5rem;line-height:1.5rem;overflow:hidden;white-space:nowrap}
.fo-why-hint{color:var(--fo-text-muted);font-size:var(--fo-text-xs)}
.fo-why-foot{display:flex;flex-wrap:wrap;gap:var(--fo-space-2);align-items:baseline}
.fo-why-link{color:var(--fo-link, var(--fo-accent-text));text-decoration:underline;text-underline-offset:2px}
@media (forced-colors:active){.fo-why-fill{background:CanvasText!important}}
`;

function FactorItem({
  f,
  max,
  team,
  unit,
}: {
  f: ModelReasonFactor;
  max: number;
  team: string;
  unit: ModelReasons['unit'];
}): JSX.Element {
  const width = max > 0 ? Math.min(50, (f.size / max) * 50) : 0;
  const size = formatReasonSize(f.size, unit);
  return (
    <li data-testid="model-reasons-factor" data-key={f.key} data-favors={f.favors}>
      <div className="fo-why-row">
        <span className="fo-why-label">{f.label}</span>
        <span className="fo-why-size">
          Favors {team} · {size}
        </span>
      </div>
      <div className="fo-why-track" aria-hidden="true">
        <span className="fo-why-fill" data-favors={f.favors} style={{ width: `${width.toFixed(1)}%` }} />
      </div>
      {f.description ? <p className="fo-why-muted">{f.description}</p> : null}
    </li>
  );
}

/** One breakdown: headline, axis, the top factors, the fold, what the bars measure. */
function FactorSection({
  r,
  name,
  top,
  testId,
}: {
  r: ModelReasonsHeadlineInput & { unit: ModelReasons['unit'] };
  name: (team: string) => string;
  top: number;
  testId: string;
}): JSX.Element {
  const max = Math.max(...r.factors.map((f) => f.size));
  const shown = r.factors.slice(0, top);
  const rest = r.factors.slice(top);
  const teamOf = (f: ModelReasonFactor) => name(f.favors === 'home' ? r.home_team : r.away_team);
  const item = (f: ModelReasonFactor) => <FactorItem key={f.key} f={f} max={max} team={teamOf(f)} unit={r.unit} />;
  return (
    <>
      <p data-testid={`${testId}-headline`}>{modelReasonsHeadline(r, name)}</p>
      <div className="fo-why-axis" aria-hidden="true">
        <span>← {name(r.away_team)}</span>
        <span>{name(r.home_team)} →</span>
      </div>
      <ol data-testid={`${testId}-top`}>{shown.map(item)}</ol>
      {rest.length > 0 ? (
        <details data-testid={`${testId}-more`}>
          <summary>Show all {r.factors.length} factors</summary>
          <ol start={shown.length + 1}>{rest.map(item)}</ol>
        </details>
      ) : null}
      <p className="fo-why-muted">{reasonScaleNote(r.unit)}</p>
    </>
  );
}

export function ModelReasonsBlock({
  reasons,
  methodologyHref,
  teamName,
  top = MODEL_REASONS_TOP,
  id = 'why-the-model',
}: ModelReasonsBlockProps): JSX.Element {
  if (!hasModelReasons(reasons)) {
    return (
      <p
        id={id}
        data-testid="model-reasons-none"
        style={{ margin: 0, color: 'var(--fo-text-muted)', fontSize: 'var(--fo-text-sm)' }}
      >
        No breakdown for this game.
      </p>
    );
  }
  const name = teamName ?? ((t: string) => t);
  const second = secondReasons(reasons);
  const updated = formatUpdatedStamp(reasons.generated_at);
  // The hint under the title is the headline's biggest factor, from the first breakdown only.
  const biggest = reasons.factors[0];
  const headingId = `${id}-heading`;
  const secondHeadingId = `${id}-second-heading`;
  return (
    <section id={id} className="fo-why" aria-labelledby={headingId} data-testid="model-reasons" data-unit={reasons.unit}>
      <style dangerouslySetInnerHTML={{ __html: MODEL_REASONS_CSS }} />
      <details className="fo-why-drawer" data-testid="model-reasons-drawer">
        <summary>
          <span className="fo-why-line">
            <h3 id={headingId}>Why the model said this</h3>
            {biggest ? (
              <span className="fo-why-hint" data-testid="model-reasons-hint">
                {biggest.label} · {formatReasonSize(biggest.size, reasons.unit)}
              </span>
            ) : null}
          </span>
        </summary>
        <div className="fo-why-body">
          {reasons.factors.length > 0 ? (
            <FactorSection r={reasons} name={name} top={top} testId="model-reasons" />
          ) : (
            <p data-testid="model-reasons-missing">
              {reasons.missing_note || 'The main forecast’s breakdown isn’t available for this game.'}
            </p>
          )}
          {second ? (
            <section className="fo-why-second" aria-labelledby={secondHeadingId} data-testid="model-reasons-second" data-unit={second.unit}>
              <h4 id={secondHeadingId}>{second.title}</h4>
              {second.intro ? <p className="fo-why-muted" data-testid="model-reasons-second-intro">{second.intro}</p> : null}
              <FactorSection r={second} name={name} top={top} testId="model-reasons-second" />
            </section>
          ) : null}
          <p className="fo-why-foot fo-why-muted">
            {updated ? <span data-testid="model-reasons-generated">Breakdown from {updated}</span> : null}
            <Link className="fo-why-link" href={methodologyHref} data-testid="model-reasons-methodology">
              How the model works
            </Link>
          </p>
        </div>
      </details>
    </section>
  );
}

export default ModelReasonsBlock;
