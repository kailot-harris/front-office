// Removes files that the repo keeps but the site must not serve, after `next build` has copied
// public/ into the static export. The pipeline and tests still read them in the repo.
//   - The payroll sheet and the chart drawn from it, until the figures can be cited (MLB-Analytics#351).
//   - The clutch file, the spatial files and the player map folder, until they are rebuilt from real
//     data (front-office#334).
// Delete an entry here to publish the file again.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const UNPUBLISHED = [
  'data/cbt_payroll_sheet.json',
  'data/clutch_leverage_metrics.json',
  'data/spatial',
  'data/spatial_index.json',
  'data/statcast_spatial_analytics.json',
  'media/gif_payroll_efficiency_bubble.gif',
  'media/gif_payroll_efficiency_bubble.png',
];

export function stripUnpublished(outDir) {
  if (!fs.existsSync(outDir)) {
    throw new Error(`strip-unpublished: export folder not found: ${outDir}`);
  }
  for (const rel of UNPUBLISHED) fs.rmSync(path.join(outDir, rel), { recursive: true, force: true });

  // llms.txt links every file the manifest lists, so the removed ones leave it too.
  const manifestPath = path.join(outDir, 'data', 'data_manifest.json');
  if (!fs.existsSync(manifestPath)) return;
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf-8'));
  manifest.datasets = manifest.datasets.filter((d) => !UNPUBLISHED.includes(`data/${d.file}`));
  fs.writeFileSync(manifestPath, `${JSON.stringify(manifest, null, 2)}\n`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  stripUnpublished(path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'out'));
}
