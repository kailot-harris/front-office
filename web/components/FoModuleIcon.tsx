import React from 'react';
import set1 from '@/lib/fo-icon-sets/set1.json';
import set2 from '@/lib/fo-icon-sets/set2.json';

/**
 * Front Office module icons (the two Icon Studio sets the footer icons button cycles).
 * Renders both sets; app/fo-site.css shows one according to <html data-icons> and the
 * theme's --fo-icon-display, so nothing redraws on a switch and there is no flash.
 * When icons are off, the sidebar's own lucide icon shows instead (see .fo-lucide in
 * lib/themePalette.ts).
 *
 * Same drawing as the aggregator's tools/icon_sets/build_icon_sets.mjs render(), which
 * draws these icons on the landing page; keep the two in step.
 */
type IconSet = {
  style: {
    stroke: number; cap: string; join: string; scale: number; slant: number; rx: number; dash: number;
    duo: number; cont: string; cstyle: string; crad: number; marks: string; size: number;
  };
  glyphs: Record<string, string>;
};
const SETS = [set1, set2] as unknown as IconSet[];
const num = (x: number) => +(+x).toFixed(3);

function container(s: IconSet['style']): string {
  if (!s.cont || s.cont === 'none') return '';
  const a = s.cstyle === 'outline' ? `fill="none" stroke="currentColor" stroke-width="${s.stroke}"`
    : s.cstyle === 'tint' ? 'fill="color-mix(in oklch, var(--fo-accent) 22%, transparent)" stroke="none"'
    : 'fill="var(--fo-accent)" stroke="none"';
  if (s.cont === 'circle') return `<circle cx="12" cy="12" r="11" ${a}/>`;
  if (s.cont === 'square') return `<rect x="1" y="1" width="22" height="22" rx="${s.crad}" ${a}/>`;
  if (s.cont === 'squircle') return `<path d="M12 1C20 1 23 4 23 12s-3 11-11 11S1 20 1 12 4 1 12 1z" ${a}/>`;
  if (s.cont === 'diamond') return `<path d="M12 .8L23.2 12 12 23.2.8 12z" ${a}/>`;
  throw new Error(`unknown container "${s.cont}"`);
}

/** Inner SVG markup (container plus glyph group) for one set and module key. */
export function iconMarkup(set: IconSet, key: string): string {
  const s = set.style;
  const g = set.glyphs[key];
  if (!g) throw new Error(`icon set has no drawing for "${key}"`);
  const inner = g
    .replace(/<rect\b([^>]*?)\s*\/>/g, (_m, a: string) => `<rect${a.replace(/\srx="[^"]*"/, '')} rx="${s.rx}"/>`)
    .replace(/stroke-dasharray="[^"]*"/g, `stroke-dasharray="${(2 * s.dash).toFixed(2)} ${(2.5 * s.dash).toFixed(2)}"`);
  const tf = s.slant || s.scale !== 1
    ? ` transform="translate(12 12) skewX(${num(-s.slant)}) scale(${s.scale}) translate(-12 -12)"` : '';
  const solid = s.cont && s.cont !== 'none' && s.cstyle === 'solid';
  return container(s) +
    `<g${tf}${solid ? ' stroke="currentColor" style="color:var(--fo-on-accent)"' : ''} stroke-width="${num(s.stroke / s.scale)}" stroke-linecap="${s.cap}" stroke-linejoin="${s.join}">${inner}</g>`;
}

function styleVars(set: IconSet): React.CSSProperties {
  const s = set.style;
  const v: Record<string, string> = { '--fo-ic-size': `${s.size}px` };
  if (s.duo) v['--fo-ic-duo'] = String(s.duo);
  if (s.marks === 'accent') v['--fo-ic-mark'] = 'var(--fo-accent)';
  return v as React.CSSProperties;
}

export const FO_ICON_KEYS = Object.keys(SETS[0].glyphs);

export function FoModuleIcon({ ic, className = '' }: { ic: string; className?: string }) {
  return (
    <>
      {SETS.map((set, i) => (
        <svg
          key={i}
          className={`fo-icon tab-ic fo-set${i + 1} ${className}`}
          data-ic={ic}
          viewBox="0 0 24 24"
          aria-hidden="true"
          focusable="false"
          style={styleVars(set)}
          dangerouslySetInnerHTML={{ __html: iconMarkup(set, ic) }}
        />
      ))}
    </>
  );
}
