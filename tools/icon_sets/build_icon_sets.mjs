#!/usr/bin/env node
/**
 * Landing-page module icon sets: the footer icons button cycles set 1, set 2, off.
 *
 * set1.json and set2.json hold one Icon Studio look each: `style` (the studio's
 * "Copy settings" values) and `glyphs` (one drawing per module key). This script
 * renders both sets the way the studio draws them and writes them into
 * index.html, replacing every <svg class="fo-icon tab-ic ..." data-ic="KEY">
 * with a set-1 and a set-2 copy. Which copy shows is CSS (assets/fo-site.css,
 * keyed on <html data-icons>), so there is no flash and no script needed to draw.
 *
 * Colour is deliberately left to the site: strokes use currentColor (the sport
 * colour) and accent marks use the theme accent, not the look's own hue.
 *
 * Usage:
 *   node tools/icon_sets/build_icon_sets.mjs           # rewrite index.html
 *   node tools/icon_sets/build_icon_sets.mjs --check   # exit 1 if index.html is stale
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const INDEX = join(HERE, '..', '..', 'index.html');
const SETS = [1, 2].map((n) => JSON.parse(readFileSync(join(HERE, `set${n}.json`), 'utf8')));

const num = (x) => +(+x).toFixed(3);

// The studio's container shapes (contSvg), recoloured with theme tokens.
function container(s) {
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

function render(n, set, key) {
  const s = set.style, g = set.glyphs[key];
  if (!g) throw new Error(`${set.name} has no drawing for "${key}"`);
  // Studio CSS sets every glyph rect's corner radius and every dashed line's pattern; bake them in.
  const inner = g
    .replace(/<rect\b([^>]*?)\s*\/>/g, (m, a) => `<rect${a.replace(/\srx="[^"]*"/, '')} rx="${s.rx}"/>`)
    .replace(/stroke-dasharray="[^"]*"/g, `stroke-dasharray="${(2 * s.dash).toFixed(2)} ${(2.5 * s.dash).toFixed(2)}"`);
  const tf = s.slant || s.scale !== 1
    ? ` transform="translate(12 12) skewX(${num(-s.slant)}) scale(${s.scale}) translate(-12 -12)"` : '';
  const solid = s.cont && s.cont !== 'none' && s.cstyle === 'solid';
  const vars = [`--fo-ic-size:${s.size}px`];
  if (s.duo) vars.push(`--fo-ic-duo:${s.duo}`);
  if (s.marks === 'accent') vars.push('--fo-ic-mark:var(--fo-accent)');
  return `<svg class="fo-icon tab-ic fo-set${n}" data-ic="${key}" viewBox="0 0 24 24" aria-hidden="true" focusable="false" style="${vars.join(';')}">` +
    container(s) +
    `<g${tf}${solid ? ' stroke="currentColor" style="color:var(--fo-on-accent)"' : ''} stroke-width="${num(s.stroke / s.scale)}" stroke-linecap="${s.cap}" stroke-linejoin="${s.join}">${inner}</g></svg>`;
}

const html = readFileSync(INDEX, 'utf8');
const ICONS = /(?:<svg class="fo-icon tab-ic[^"]*" data-ic="([a-z]+)"[^>]*>[\s\S]*?<\/svg>)+/g;
let count = 0;
const out = html.replace(ICONS, (m, key) => { count++; return SETS.map((set, i) => render(i + 1, set, key)).join(''); });
if (!count) { console.error('build_icon_sets: no <svg class="fo-icon tab-ic" data-ic=...> icons found in index.html'); process.exit(1); }

if (process.argv.includes('--check')) {
  if (out !== html) { console.error('build_icon_sets: index.html is out of date with tools/icon_sets/*.json. Run node tools/icon_sets/build_icon_sets.mjs'); process.exit(1); }
  console.log(`build_icon_sets: OK, ${count} icons match ${SETS.map((s) => s.name).join(' / ')}`);
} else {
  writeFileSync(INDEX, out);
  console.log(`build_icon_sets: wrote ${count} icons x ${SETS.length} sets (${SETS.map((s) => s.name).join(' / ')})`);
}
