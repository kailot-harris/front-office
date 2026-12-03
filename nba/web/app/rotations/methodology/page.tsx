import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { RotationMethodology } from '@/components/rotations/RotationMethodology';

export const metadata = {
  title: 'Rotation Analysis Methodology | NBA Analytics',
  description:
    'How the team rotation analysis is built: the stats, the adjusted model, intervals, the bar a card must clear, the ranked pairings list, minute floors and the explorer.',
};

/** generated_at of rotations/index.json at build time, or null when it has not been published. */
async function getRotationsGeneratedAt(): Promise<string | null> {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'rotations', 'index.json');
    const index = JSON.parse(await fs.readFile(filePath, 'utf8')) as { generated_at?: unknown };
    return typeof index.generated_at === 'string' ? index.generated_at : null;
  } catch {
    return null;
  }
}

export default async function RotationsMethodologyPage() {
  const generatedAt = await getRotationsGeneratedAt();
  return (
    <div className="max-w-5xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      <RotationMethodology generatedAt={generatedAt} />
    </div>
  );
}
