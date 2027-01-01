// Removes files that the repo keeps but the site must not serve, after `next build` has copied
// public/ into the static export. The payroll sheet and the chart drawn from it are pulled until
// the figures can be cited (MLB-Analytics#351); the pipeline and tests still read them in the repo.
// Delete an entry here to publish the file again.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const UNPUBLISHED = [
  'data/cbt_payroll_sheet.json',
  'media/gif_payroll_efficiency_bubble.gif',
  'media/gif_payroll_efficiency_bubble.png',
];

export function stripUnpublished(outDir) {
  if (!fs.existsSync(outDir)) {
    throw new Error(`strip-unpublished: export folder not found: ${outDir}`);
  }
  for (const rel of UNPUBLISHED) fs.rmSync(path.join(outDir, rel), { force: true });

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
