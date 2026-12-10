/**
 * Charts for Compare (CT-1, front-office#319): two overlaid skill shapes and paired bars.
 *
 * Player A is drawn in the sport accent with a solid line, player B in the text colour
 * with a dashed line, so the two never rest on colour alone; every value is also printed
 * in the table beside the shape. Both are plain SVG with --fo-* design tokens only.
 * No hooks, so they render in a server or client component.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import type { CompareScore } from './compareStats';

export const COMPARE_CHART_CSS = `
.fo-cmp-shape{display:block;width:100%;max-width:360px;height:auto;margin:0 auto}
.fo-cmp-shape .grid{fill:none;stroke:var(--fo-border);stroke-width:1}
.fo-cmp-shape .axis-label{fill:var(--fo-text-muted);font-size:10px;font-family:var(--fo-font-sans)}
.fo-cmp-shape .a{fill:var(--fo-accent);fill-opacity:.18;stroke:var(--fo-accent);stroke-width:2}
.fo-cmp-shape .b{fill:var(--fo-text);fill-opacity:.06;stroke:var(--fo-text);stroke-width:2;stroke-dasharray:5 4}
.fo-cmp-bars{display:flex;flex-direction:column;gap:var(--fo-space-3);margin:0;padding:0;list-style:none}
.fo-cmp-bar-row{display:grid;grid-template-columns:minmax(7rem,1fr) 3fr;gap:var(--fo-space-2);align-items:center}
.fo-cmp-bar-label{font-size:var(--fo-text-sm);color:var(--fo-text)}
.fo-cmp-bar-pair{display:flex;flex-direction:column;gap:2px}
.fo-cmp-bar-track{display:flex;align-items:center;gap:var(--fo-space-2)}
.fo-cmp-bar-track svg{flex:1;height:10px}
.fo-cmp-bar-track .track{fill:var(--fo-border);fill-opacity:.4}
.fo-cmp-bar-track .a{fill:var(--fo-accent)}
.fo-cmp-bar-track .b{fill:none;stroke:var(--fo-text);stroke-width:1.5;stroke-dasharray:3 2}
.fo-cmp-bar-val{min-width:3.5rem;text-align:right;font-family:var(--fo-font-mono);font-size:var(--fo-text-xs);color:var(--fo-text)}
.fo-cmp-key{display:flex;flex-wrap:wrap;gap:var(--fo-space-4);font-size:var(--fo-text-sm);color:var(--fo-text)}
.fo-cmp-key span{display:inline-flex;align-items:center;gap:var(--fo-space-2)}
.fo-cmp-key svg{width:28px;height:10px}
.fo-cmp-key .a{stroke:var(--fo-accent);stroke-width:3}
.fo-cmp-key .b{stroke:var(--fo-text);stroke-width:3;stroke-dasharray:5 3}
`;

/** Legend for the two series: names, line style and colour together. */
export function CompareKey({ aName, bName }: { aName: string; bName: string }): JSX.Element {
  return (
    <div className="fo-cmp-key" data-testid="compare-key">
      <span>
        <svg aria-hidden="true" viewBox="0 0 28 10">
          <line className="a" x1="0" y1="5" x2="28" y2="5" />
        </svg>
        {aName}
      </span>
      <span>
        <svg aria-hidden="true" viewBox="0 0 28 10">
          <line className="b" x1="0" y1="5" x2="28" y2="5" />
        </svg>
        {bName}
      </span>
    </div>
  );
}

const SIZE = 320;
const R = 110;
const C = SIZE / 2;

function point(i: number, n: number, v: number): [number, number] {
  const ang = -Math.PI / 2 + (2 * Math.PI * i) / n;
  const r = (Math.max(0, Math.min(100, v)) / 100) * R;
  return [C + r * Math.cos(ang), C + r * Math.sin(ang)];
}

const pts = (list: [number, number][]) => list.map(([x, y]) => `${x.toFixed(1)},${y.toFixed(1)}`).join(' ');

export interface SkillShapesProps {
  /** Axes in order, with their labels. */
  axes: { key: string; label: string }[];
  a: CompareScore[];
  b: CompareScore[];
  aName: string;
  bName: string;
}

/**
 * Two skill shapes on one radar, over the axes both players have. Needs 3 or more axes
 * (fewer cannot make a shape); the caller shows bars instead below that.
 */
export function SkillShapes({ axes, a, b, aName, bName }: SkillShapesProps): JSX.Element | null {
  const n = axes.length;
  if (n < 3) return null;
  const va = new Map(a.map((s) => [s.key, s.value ?? 0]));
  const vb = new Map(b.map((s) => [s.key, s.value ?? 0]));
  const ring = (v: number) => pts(axes.map((_, i) => point(i, n, v)));
  return (
    <svg
      className="fo-cmp-shape"
      viewBox={`0 0 ${SIZE} ${SIZE}`}
      role="img"
      aria-label={`Skill shapes: ${aName} (solid) and ${bName} (dashed) on ${n} skills, 0 to 100`}
      data-testid="compare-skill-shapes"
    >
      {[25, 50, 75, 100].map((v) => (
        <polygon key={v} className="grid" points={ring(v)} />
      ))}
      {axes.map((ax, i) => {
        const [x, y] = point(i, n, 100);
        return <line key={ax.key} className="grid" x1={C} y1={C} x2={x} y2={y} />;
      })}
      <polygon className="a" points={pts(axes.map((ax, i) => point(i, n, va.get(ax.key) ?? 0)))} data-testid="compare-shape-a" />
      <polygon className="b" points={pts(axes.map((ax, i) => point(i, n, vb.get(ax.key) ?? 0)))} data-testid="compare-shape-b" />
      {axes.map((ax, i) => {
        const [x, y] = point(i, n, 118);
        const anchor = Math.abs(x - C) < 4 ? 'middle' : x > C ? 'start' : 'end';
        return (
          <text key={ax.key} className="axis-label" x={x} y={y} textAnchor={anchor} dominantBaseline="middle">
            {ax.label.length > 18 ? `${ax.label.slice(0, 17)}…` : ax.label}
          </text>
        );
      })}
    </svg>
  );
}

export interface PairedBarsProps {
  rows: { key: string; label: string; a: number | null; b: number | null }[];
  aName: string;
  bName: string;
  /** Scale maximum; scores are 0-100. */
  max?: number;
  testId?: string;
}

/** One row per measure: A's bar (filled) over B's bar (dashed outline), values printed. */
export function PairedBars({ rows, aName, bName, max = 100, testId = 'compare-bars' }: PairedBarsProps): JSX.Element {
  const w = (v: number | null) => (typeof v === 'number' ? Math.max(0, Math.min(1, v / max)) * 100 : 0);
  const fmt = (v: number | null) => (typeof v === 'number' ? v.toFixed(1) : '—');
  return (
    <ul className="fo-cmp-bars" data-testid={testId}>
      {rows.map((r) => (
        <li key={r.key} className="fo-cmp-bar-row" data-key={r.key}>
          <span className="fo-cmp-bar-label">{r.label}</span>
          <span className="fo-cmp-bar-pair">
            <span className="fo-cmp-bar-track" aria-label={`${aName}: ${fmt(r.a)}`}>
              <svg aria-hidden="true" viewBox="0 0 100 10" preserveAspectRatio="none">
                <rect className="track" x="0" y="0" width="100" height="10" />
                <rect className="a" x="0" y="0" width={w(r.a)} height="10" />
              </svg>
              <span className="fo-cmp-bar-val">{fmt(r.a)}</span>
            </span>
            <span className="fo-cmp-bar-track" aria-label={`${bName}: ${fmt(r.b)}`}>
              <svg aria-hidden="true" viewBox="0 0 100 10" preserveAspectRatio="none">
                <rect className="track" x="0" y="0" width="100" height="10" />
                <rect className="b" x="0.75" y="0.75" width={Math.max(0, w(r.b) - 1.5)} height="8.5" />
              </svg>
              <span className="fo-cmp-bar-val">{fmt(r.b)}</span>
            </span>
          </span>
        </li>
      ))}
    </ul>
  );
}
