#!/usr/bin/env node
// Writes the key list from shared-ui/settingsKeys.js into assets/fo-settings.js, between its
// "KEYS" markers. The store runs as a plain <head> script, so it cannot import the module.
// Run: node tools/build_fo_settings.mjs          (tools/test_fo_settings.mjs checks it was run)
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { SETTINGS_KEYS } from '../shared-ui/settingsKeys.js';

const FILE = join(dirname(fileURLToPath(import.meta.url)), '..', 'assets', 'fo-settings.js');
const BLOCK = /(\/\* KEYS:start[^\n]*\n)[\s\S]*?([ \t]*\/\* KEYS:end \*\/)/;

/** The store's source with the current key list in it; keeps the file's own line endings. */
export function applyKeyList(source, keys = SETTINGS_KEYS) {
  if (!BLOCK.test(source)) throw new Error('assets/fo-settings.js has no KEYS markers');
  const eol = source.includes('\r\n') ? '\r\n' : '\n';
  const rows = Object.entries(keys).map(([k, v]) => `    ${JSON.stringify(k)}: ${JSON.stringify(v)}`);
  const list = ['  var KEYS = {', rows.join(',' + eol), '  };', ''].join(eol);
  return source.replace(BLOCK, (_, start, end) => start + list + end);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  writeFileSync(FILE, applyKeyList(readFileSync(FILE, 'utf8')));
  console.log('build_fo_settings: wrote the key list into assets/fo-settings.js');
}
