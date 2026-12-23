import { HotPlayersRedirect } from '@/components/HotPlayersRedirect';
import { BASE_PATH } from '@/lib/basePath';
import { LEADERS_TARGET } from '@/lib/leadersTarget';

export const metadata = {
  title: 'League Leaders',
  description: 'The Hot Players board is now part of the League Leaders panel, with last 5, 9 and 18 game windows.',
};

// The meta refresh is a plain browser navigation, so it needs the site's base path;
// the router and <Link> in the client component add it themselves.
export default function HotPlayersPage() {
  return (
    <div className="mx-auto max-w-7xl space-y-4 px-4 py-8 sm:px-6 lg:px-8">
      <meta httpEquiv="refresh" content={`0; url=${BASE_PATH}${LEADERS_TARGET}`} />
      <h1 className="text-3xl font-black tracking-tight text-white">Moved to League Leaders</h1>
      <HotPlayersRedirect />
    </div>
  );
}
