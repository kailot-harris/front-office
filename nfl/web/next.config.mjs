const sportSlug = 'nfl';
const repoBase = process.env.PAGES_BASE_PATH ?? '';
const basePath = `${repoBase}/${sportSlug}`;

// scripts/run-test-suite.mjs sets FO_SUITE_BUILD_SKIP_CHECKS=1 for its build stage when the same
// run has its own TypeScript and ESLint stages (front-office#306), so `next build` does not repeat
// them. Every other build (a plain `npm run build`, the deploy) still type-checks and lints.
const skipBuildChecks = process.env.FO_SUITE_BUILD_SKIP_CHECKS === '1';

/** @type {import('next').NextConfig} */
const nextConfig = {
  output: 'export',
  // Re-exposed so lib/basePath.ts's `process.env.PAGES_BASE_PATH` is inlined into the client
  // bundle at build time. Without this, Next only replaces NODE_ENV and NEXT_PUBLIC_* vars in
  // client code, so BASE_PATH silently fell back to '' in the browser and every hand-written
  // asset path resolved to /nfl/... instead of /front-office/nfl/... and 404'd.
  env: { PAGES_BASE_PATH: repoBase },
  trailingSlash: true,
  eslint: { ignoreDuringBuilds: skipBuildChecks },
  typescript: { ignoreBuildErrors: skipBuildChecks },
  basePath,
  // Test-only fixture pages are named page.e2e.tsx and exist only in a build with
  // FO_E2E_FIXTURES=1 (set by scripts/run-test-suite.mjs for the e2e export). The production
  // build never sets it, so those pages are not in the published site (front-office#382).
  pageExtensions: process.env.FO_E2E_FIXTURES === '1' ? ['e2e.tsx', 'tsx', 'ts', 'jsx', 'js'] : ['tsx', 'ts', 'jsx', 'js'],
  images: {
    unoptimized: true,
    remotePatterns: [
      {
        protocol: 'https',
        hostname: 'a.espncdn.com',
        pathname: '/**',
      },
      {
        protocol: 'https',
        hostname: 'static.www.nfl.com',
        pathname: '/**',
      },
      {
        protocol: 'https',
        hostname: 'static.nfl.com',
        pathname: '/**',
      },
    ],
  },
};

export default nextConfig;
