// The hand-written footers on the landing page, the guide and how-it-works
// (NBA_analytics#645) must say what shared-ui/footerContent.js says, which is what the
// sport sites render. Run: node --test tools/test_footer_content.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { FOOTER_LINKS, FOOTER_SENTENCE } from '../shared-ui/footerContent.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');

function footerOf(file) {
  const found = readFileSync(join(root, file), 'utf8').match(/<footer[\s>][\s\S]*?<\/footer>/g) ?? [];
  assert.equal(found.length, 1, `${file}: expected one <footer>`);
  return found[0];
}
const linksIn = (footer) => {
  const nav = /<nav [^>]*aria-label="About this site"[^>]*>([\s\S]*?)<\/nav>/.exec(footer);
  assert.ok(nav, 'no <nav aria-label="About this site"> in the footer');
  return [...nav[1].matchAll(/<a ([^>]*)>([^<]*)<\/a>/g)].map((m) => ({ attrs: m[1], label: m[2].trim() }));
};

for (const [file, prefix] of [['index.html', ''], ['guide/index.html', '../'], ['how-it-works/index.html', '../']]) {
  test(`${file}: the four shared links, resolved from its own folder`, () => {
    const links = linksIn(footerOf(file));
    assert.deepEqual(links.map((l) => l.label), FOOTER_LINKS.map((l) => l.label));
    links.forEach((got, i) => {
      const want = FOOTER_LINKS[i];
      assert.equal(/href="([^"]*)"/.exec(got.attrs)?.[1], want.url ?? prefix + want.path.slice(1), want.label);
      if (want.type) assert.match(got.attrs, new RegExp(`type="${want.type}"`));
      if (want.url) assert.match(got.attrs, /target="_blank" rel="noopener noreferrer"/);
    });
  });

  // The gear panel in the header holds these controls now (NBA_analytics#644).
  test(`${file}: no theme strip in the footer`, () => {
    assert.doesNotMatch(footerOf(file), /fo-themes|fo-temp|data-theme=/);
  });

  test(`${file}: no date line, old tag line or site map in the footer`, () => {
    const footer = footerOf(file);
    assert.doesNotMatch(footer, /Data and forecasts|updates? (daily|weekly)|update (daily|weekly)/i);
    assert.doesNotMatch(footer, /data-sport=|id="hubs-/);
  });
}

test('the landing headline carries the sentence, so its footer does not repeat it', () => {
  const html = readFileSync(join(root, 'index.html'), 'utf8');
  assert.ok(html.replace(footerOf('index.html'), '').includes(FOOTER_SENTENCE), 'headline is missing the sentence');
  assert.ok(!footerOf('index.html').includes(FOOTER_SENTENCE));
});

for (const file of ['guide/index.html', 'how-it-works/index.html']) {
  test(`${file}: the footer says the sentence`, () => assert.ok(footerOf(file).includes(FOOTER_SENTENCE)));
}
