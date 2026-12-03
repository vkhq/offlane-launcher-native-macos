#!/usr/bin/env node
// Copies the launcher's font into the app's resources, as the reference
// loads it: Inter Variable from @fontsource-variable/inter (the package the
// Electron launcher's page imports, renderer/launcher/index.tsx), its plain
// `index.css`, which is the files with only the weight axis, one per script.
//   Sources/LauncherApp/Resources/Fonts/inter-<subset>-wght-normal.woff2
//   Sources/LauncherApp/Resources/Fonts/inter.json   the files in the CSS's
//                                                    order, with their ranges
//   Sources/LauncherApp/Resources/Fonts/OFL.txt      the font's licence
// The bytes are the package's own: CoreText reads WOFF2 as it is.
// Run: npm run gen:fonts
import { copyFileSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const require = createRequire(import.meta.url);
const pkg = dirname(require.resolve('@fontsource-variable/inter/package.json'));
const out = join(root, 'Sources/LauncherApp/Resources/Fonts');

const css = readFileSync(join(pkg, 'index.css'), 'utf8');
const faces = [...css.matchAll(/@font-face\s*{([^}]*)}/g)].map(([, body]) => {
  const field = (name) => body.match(new RegExp(`${name}:\\s*([^;]+);`))?.[1].trim();
  const file = field('src')?.match(/url\(\.\/files\/([^)]+)\)/)?.[1];
  return {
    family: field('font-family')?.replace(/'/g, ''),
    style: field('font-style'),
    weight: field('font-weight'),
    file,
    unicodeRange: field('unicode-range'),
  };
});
if (faces.length === 0) throw new Error('no @font-face in @fontsource-variable/inter/index.css');
for (const face of faces) {
  if (face.family !== 'Inter Variable' || face.style !== 'normal' || !/-wght-normal\.woff2$/.test(face.file ?? '')) {
    throw new Error(`unexpected face in index.css: ${JSON.stringify(face)}`);
  }
}

rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
for (const face of faces) copyFileSync(join(pkg, 'files', face.file), join(out, face.file));
copyFileSync(join(pkg, 'LICENSE'), join(out, 'OFL.txt'));
const version = JSON.parse(readFileSync(join(pkg, 'package.json'), 'utf8')).version;
const manifest = {
  source: `@fontsource-variable/inter ${version}, index.css`,
  family: 'Inter Variable',
  weights: faces[0].weight,
  axes: ['wght'],
  faces: faces.map(({ file, unicodeRange }) => ({ file, unicodeRange })),
};
writeFileSync(join(out, 'inter.json'), `${JSON.stringify(manifest, null, 1)}\n`);
console.log(`${faces.length} faces → ${out}: ${readdirSync(out).join(', ')}`);
