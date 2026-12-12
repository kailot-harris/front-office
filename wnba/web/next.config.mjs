const sportSlug = 'wnba';
const repoBase = process.env.PAGES_BASE_PATH ?? '';
const basePath = `${repoBase}/${sportSlug}`;
// Test-only pages (app/**/page.e2e.tsx) are routes only in the e2e fixture build that
// tests/e2e/fixture-server.mjs runs with WNBA_E2E_FIXTURES=1. Every other build (deploy,
// the suite's production build, `next dev`) ignores them, so they never reach out/.
// The fixture build exports to its own folder so it never replaces the real out/.
const e2eFixtures = process.env.WNBA_E2E_FIXTURES === '1';

// scripts/run-test-suite.mjs sets FO_SUITE_BUILD_SKIP_CHECKS=1 for its build stage when the same
// run has its own TypeScript and ESLint stages (front-office#306), so `next build` does not repeat
// them. Every other build (a plain `npm run build`, the deploy) still type-checks and lints.
const skipBuildChecks = process.env.FO_SUITE_BUILD_SKIP_CHECKS === '1';

/** @type {import('next').NextConfig} */
const nextConfig = {
  output: 'export',
  pageExtensions: e2eFixtures ? ['e2e.tsx', 'tsx', 'ts', 'jsx', 'js'] : ['tsx', 'ts', 'jsx', 'js'],
  ...(e2eFixtures ? { distDir: 'test-results/e2e-fixture-export' } : {}),
  // Re-exposed so lib/basePath.ts's `process.env.PAGES_BASE_PATH` is inlined into the client
  // bundle at build time. Without this, Next only replaces NODE_ENV and NEXT_PUBLIC_* vars in
  // client code, so BASE_PATH silently fell back to '' in the browser and every hand-written
  // asset path resolved to /wnba/... instead of /front-office/wnba/... and 404'd.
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
    ],
  },
};

export default nextConfig;
