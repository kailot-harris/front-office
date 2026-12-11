const sportSlug = 'mlb';
const repoBase = process.env.PAGES_BASE_PATH ?? '';
const basePath = `${repoBase}/${sportSlug}`;
// Test-only fixture pages (app/**/page.e2e.tsx, front-office#382) are pages only when
// FO_E2E_FIXTURES=1, which only the Playwright fixture server in playwright.config.ts
// sets. Any other build (CI, deploy, publish) never compiles them, so out/ has no route for them.
const e2eFixtures = process.env.FO_E2E_FIXTURES === '1';
const pageExtensions = ['tsx', 'ts', 'jsx', 'js'];

// scripts/run-test-suite.mjs sets FO_SUITE_BUILD_SKIP_CHECKS=1 for its build stage when the same
// run has its own TypeScript and ESLint stages (front-office#306), so `next build` does not repeat
// them. Every other build (a plain `npm run build`, the deploy) still type-checks and lints.
const skipBuildChecks = process.env.FO_SUITE_BUILD_SKIP_CHECKS === '1';

/** @type {import('next').NextConfig} */
const nextConfig = {
  output: 'export',
  pageExtensions: e2eFixtures ? ['e2e.tsx', ...pageExtensions] : pageExtensions,
  // Re-exposed so lib/basePath.ts's `process.env.PAGES_BASE_PATH` is inlined into the client
  // bundle at build time. Without this, Next only replaces NODE_ENV and NEXT_PUBLIC_* vars in
  // client code, so BASE_PATH silently fell back to '' in the browser and every hand-written
  // asset path resolved to /mlb/... instead of /front-office/mlb/... and 404'd.
  env: { PAGES_BASE_PATH: repoBase },
  trailingSlash: true,
  eslint: { ignoreDuringBuilds: skipBuildChecks },
  typescript: { ignoreBuildErrors: skipBuildChecks },
  basePath,
  images: {
    unoptimized: true,
    remotePatterns: [
      {
        protocol: 'https',
        hostname: 'a.espncdn.com',
        pathname: '/i/teamlogos/**',
      },
      {
        protocol: 'https',
        hostname: 'www.mlbstatic.com',
        pathname: '/team-logos/**',
      },
    ],
  },
};

export default nextConfig;
