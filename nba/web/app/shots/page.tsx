import fs from 'fs';
import path from 'path';
import { PlayerCatalogEntry, ShotsMetadata } from '@/lib/shotTypes';
import { ShotsExplorerClient } from '@/components/ShotsExplorerClient';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';
import { SeasonSourceBadge } from '@/components/SeasonSourceBadge';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/GlossaryTerm';

export const metadata = {
  title: 'Player Shot Charts & Hot Zones',
  description:
    'Half-court spatial shot analytics with Empirical Bayes shrinkage, binomial z-scores, and thermal hot/cold zone classification for every rotation player.',
};

function getShotsCatalog(): PlayerCatalogEntry[] {
  const filePath = path.join(process.cwd(), 'public', 'data', 'shots_index.json');
  if (!fs.existsSync(filePath)) return [];
  const content = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(content) as PlayerCatalogEntry[];
}

function getShotsMetadata(): ShotsMetadata {
  const filePath = path.join(process.cwd(), 'public', 'data', 'shots_metadata.json');
  if (!fs.existsSync(filePath)) {
    return {
      updated_at: new Date().toISOString(),
      total_shots_sampled: 0,
      league_averages: [],
      zones: [],
    };
  }
  const content = fs.readFileSync(filePath, 'utf-8');
  return JSON.parse(content) as ShotsMetadata;
}

export default function ShotsPage() {
  const catalog = getShotsCatalog();
  const metadata = getShotsMetadata();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <h1 className="text-3xl font-black tracking-tight text-white flex flex-wrap items-center gap-3">
              <span><span className="text-orange-400">NBA</span> Player Shot Charts & Hot Zones</span>
              <span className="text-sm font-semibold px-2.5 py-0.5 rounded-full bg-indigo-500/10 text-indigo-400 border border-indigo-500/20">
                Prior N Rolling Horizon
              </span>
              <SeasonSourceBadge
                season={metadata.source_season_label}
                kind="fallback"
                label="Fallback: shots from"
                title={`Every shot on this page was taken in the ${metadata.source_season_label} season. The 2026-2027 shot sample is not yet large enough, so the page falls back to the last completed season.`}
              />
            </h1>
            <DataFreshness generatedAt={payloadGeneratedAt(metadata)} source={DATA_SOURCES.shots} className="mt-1" />
            <p className="text-slate-400 text-sm mt-1">
              Shots: where each player scores, zone by zone.{' '}
            <MethodologyLink href="/methodology/#shots" />
            </p>
          </div>
        </div>
        <div className="w-full h-[2px] bg-gradient-to-r from-orange-400 via-orange-500/40 to-transparent mt-4" />
      </div>

      <HowToReadDisclosure pageKey="shots">
        Raw shooting percentages in small court zones are noisy, so each zone&rsquo;s rate is
        pulled toward the league average using <GlossaryTerm term="Empirical Bayes" /> shrinkage —
        a zone with only a few attempts moves closer to average, while a zone with hundreds of
        attempts keeps closer to its raw number. A zone is colored hot or cold only when its
        shrunken rate&rsquo;s <GlossaryTerm term="z-score" /> clears a significance threshold, not
        just because the raw percentage looks high or low.
      </HowToReadDisclosure>

      <ShotsExplorerClient catalog={catalog} metadata={metadata} />
    </div>
  );
}
