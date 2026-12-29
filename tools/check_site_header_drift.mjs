#!/usr/bin/env node
/**
 * Site-header drift check (front-office#218).
 *
 * The shared site header is copied by hand into three pages (chosen over a JS injector so the
 * nav works without JavaScript). The copies must be identical except for which link carries
 * aria-current="page", and each page must mark exactly its own link.
 *
 * Also the settings gear (NBA_analytics#644): it is in the header and hidden until its script
 * runs, each page loads the scripts it needs, and the panel's styles in assets/site-header.css
 * are the same text as SETTINGS_CSS in shared-ui/SettingsPanel.tsx, the sport apps' panel.
 *
 * Usage: node tools/check_site_header_drift.mjs [repo-root]
 * Exit 0 when all copies match; 1 (with a >>> [FAIL] line per problem) otherwise.
 */
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

export const PAGES = [
  { file: 'index.html', current: '/front-office/' },
  { file: 'guide/index.html', current: '/front-office/guide/' },
  { file: 'how-it-works/index.html', current: '/front-office/how-it-works/' },
];

export function extractHeader(html) {
  const start = html.indexOf('<div class="site-header" data-site-header>');
  if (start === -1) return null;
  const end = html.indexOf('</div>', start);
  return end === -1 ? null : html.slice(start, end + '</div>'.length).replace(/\r\n/g, '\n');
}

const GEAR = /<button type="button" class="fo-set-gear" aria-label="Settings"[^>]* hidden>/;
const GEAR_SCRIPTS = ['fo-settings.js', 'fo-my-teams.js', 'fo-settings-panel.js'];

function panelStyleErrors(root) {
  const read = (f) => readFileSync(join(root, f), 'utf8').replace(/\r\n/g, '\n');
  let css, tsx;
  try { css = read('assets/site-header.css'); tsx = read('shared-ui/SettingsPanel.tsx'); } catch (e) { return [`settings panel styles: ${e.message}`]; }
  const landing = css.match(/\/\* settings-panel start[^\n]*\n([\s\S]*?)\/\* settings-panel end \*\//);
  if (!landing) return ['assets/site-header.css: no settings-panel start and end markers'];
  const react = tsx.match(/const SETTINGS_CSS = `\n([\s\S]*?)`;/);
  if (!react) return ['shared-ui/SettingsPanel.tsx: no SETTINGS_CSS'];
  return landing[1] === react[1] ? [] : ['assets/site-header.css: settings-panel styles differ from SETTINGS_CSS in shared-ui/SettingsPanel.tsx'];
}

export function check(root) {
  const errors = [];
  let reference = null;
  for (const p of PAGES) {
    let html;
    try { html = readFileSync(join(root, p.file), 'utf8'); } catch { errors.push(`${p.file}: missing`); continue; }
    const h = extractHeader(html);
    if (!h) { errors.push(`${p.file}: no site header`); continue; }
    const marked = [...h.matchAll(/<a href="([^"]+)" aria-current="page">/g)].map((m) => m[1]);
    if (marked.length !== 1 || marked[0] !== p.current) {
      errors.push(`${p.file}: aria-current should mark only ${p.current}, found [${marked.join(', ')}]`);
    }
    if (!GEAR.test(h)) errors.push(`${p.file}: no settings gear (hidden until its script runs) in the site header`);
    for (const s of GEAR_SCRIPTS) {
      if (!new RegExp(`<script src="[^"]*assets/${s.replace(/\./g, '\\.')}"`).test(html)) errors.push(`${p.file}: does not load assets/${s}`);
    }
    const norm = h.replace(/ aria-current="page"/g, '');
    if (reference === null) reference = { file: p.file, norm };
    else if (norm !== reference.norm) errors.push(`${p.file}: header differs from ${reference.file}`);
  }
  return errors.concat(panelStyleErrors(root));
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const root = process.argv[2] || join(dirname(fileURLToPath(import.meta.url)), '..');
  const errors = check(root);
  for (const e of errors) console.log(`>>> [FAIL] ${e}`);
  if (!errors.length) console.log(`>>> [OK] site header identical on ${PAGES.length} pages, with the settings gear`);
  process.exit(errors.length ? 1 : 0);
}
