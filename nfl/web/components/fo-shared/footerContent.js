/**
 * The words and links every Front Office footer shares (NBA_analytics#645).
 * Plain JavaScript so tools/test_footer_content.mjs can hold the hand-written landing,
 * guide and how-it-works footers to it. SiteFooter.tsx renders it in the sport apps.
 */
export const FOOTER_SENTENCE =
  'Front Office forecasts NBA, NFL, WNBA and MLB games, shows its reasoning, and keeps score on itself.';

/** `path` is relative to the site root; `url` is absolute and opens in a new tab. */
export const FOOTER_LINKS = [
  { label: 'Start here', path: '/guide/' },
  { label: 'How the models work', path: '/how-it-works/' },
  { label: 'For AI agents', path: '/llms.txt', type: 'text/markdown' },
  { label: 'Source code', url: 'https://github.com/kailot-harris/front-office' },
];
