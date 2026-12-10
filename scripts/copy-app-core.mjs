#!/usr/bin/env node
// Part of scripts/update-reference.sh: the Electron launcher imports much of
// its shared code from the offlane-core package (`offlane-core/shared/...`),
// at the version its package.json pins. This copies the files of that package
// which the reference's own files reach (and all of shared/launcher, which the
// generators and the harness read) into reference/offlane-app/offlane-core,
// where scripts/appCore.mjs points `offlane-core/...` imports.
//   node scripts/copy-app-core.mjs <extracted package dir> <reference dir>
import { cpSync, mkdirSync, readdirSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';

import * as esbuild from 'esbuild';

const [pkg, ref] = process.argv.slice(2);
if (!pkg || !ref) {
  console.error('usage: copy-app-core.mjs <package dir> <reference dir>');
  process.exit(2);
}

const sources = (dir) =>
  readdirSync(dir, { recursive: true })
    .filter((f) => /\.tsx?$/.test(f) && !f.endsWith('.d.ts'))
    .map((f) => join(dir, f));

// The page's side only: main and the tests import Electron and the app's
// main process, which the reference doesn't carry. Each tool's launch.ts,
// which the page finds with webpack's require.context (how a tool behaves
// with files held), as well.
const launches = sources(join(pkg, 'tools')).filter((f) => f.endsWith('/launch.ts'));
const entryPoints = [
  ...['src/renderer', 'src/shared', 'src/preload'].flatMap((d) => sources(join(ref, d))),
  ...sources(join(pkg, 'shared/launcher')),
  ...launches,
];

const toPackage = {
  name: 'offlane-core',
  setup(build) {
    build.onResolve({ filter: /^offlane-core(\/|$)/ }, async (args) => {
      const rest = args.path.slice('offlane-core'.length).replace(/^\//, '');
      return build.resolve(`./${rest || 'shared'}`, { kind: args.kind, resolveDir: pkg });
    });
  },
};

const result = await esbuild.build({
  entryPoints,
  bundle: true,
  write: false,
  metafile: true,
  outdir: '/nonexistent',
  packages: 'external',
  logLevel: 'error',
  plugins: [toPackage],
  loader: { '.svg': 'text', '.png': 'empty', '.css': 'empty', '.node': 'empty' },
});

const dest = join(ref, 'offlane-core');
let count = 0;
for (const input of Object.keys(result.metafile.inputs)) {
  const abs = join(process.cwd(), input);
  const rel = relative(pkg, abs);
  if (rel.startsWith('..')) continue;
  mkdirSync(dirname(join(dest, rel)), { recursive: true });
  cpSync(abs, join(dest, rel));
  count += 1;
}
for (const f of ['LICENSE', 'package.json']) cpSync(join(pkg, f), join(dest, f));
console.log(`reference/offlane-app/offlane-core: ${count} files`);
