#!/usr/bin/env node
// Builds the parity harness: the real launcher page (LauncherApp.tsx) and the
// real Settings › Launcher (LauncherSettings.tsx) from the reference copy,
// each with a stub in place of what Electron's preload gives the page. The
// stub plays back a fixture from fixtures/ (see src/stub.ts).
//   reference/harness/build/launcher.html   (the capture injects the fixture)
//   reference/harness/build/settings.html
//   reference/harness/build/sheets.html#tiles, #icons   contact sheets of the art
// Run: node reference/harness/build.mjs (capture-reference.mjs runs it too).
import { spawnSync } from 'node:child_process';
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import * as esbuild from 'esbuild';

import { appCorePlugin, appModule } from '../../scripts/appCore.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '../..');
const renderer = join(root, 'reference/offlane-app/src/renderer');
const out = join(here, 'build');

/** Webpack finds Offlane's tools with `require.context`; the native launcher
 *  has no tools (plan 2.4), so in the harness that finds none. The reference
 *  files stay as they are: only what is bundled reads so. */
const noTools = {
  name: 'no-tools',
  setup(build) {
    build.onLoad({ filter: /renderer\/launcher\/providers\/tools\.ts$/ }, (args) => ({
      contents: readFileSync(args.path, 'utf8').replaceAll(
        'require.context(',
        '((..._ignored) => Object.assign(() => ({}), { keys: () => [] }))(',
      ),
      loader: 'ts',
    }));
  },
};

/** The harness's own imports of the reference's shared/launcher, which the
 *  app has partly moved into the core package it imports: found wherever
 *  each is now. */
const movedShared = {
  name: 'moved-shared',
  setup(build) {
    build.onResolve({ filter: /offlane-app\/src\/shared\/launcher\/[^/]+$/ }, (args) => ({
      path: appModule(`shared/launcher/${args.path.split('/').pop()}`),
    }));
  },
};

/** LauncherApp.tsx's result list and ⌘K panel note what they draw
 *  (src/recordList.tsx, src/recordActions.tsx); the reference file itself
 *  is unchanged. */
const recordList = {
  name: 'record-list',
  setup(build) {
    build.onLoad({ filter: /renderer\/launcher\/LauncherApp\.tsx$/ }, (args) => {
      let source = readFileSync(args.path, 'utf8');
      for (const [from, to] of [
        ["from './ResultList'", 'src/recordList.tsx'],
        ["from './ActionPanel'", 'src/recordActions.tsx'],
      ]) {
        if (!source.includes(from)) throw new Error(`LauncherApp.tsx no longer imports ${from}`);
        source = source.replace(from, `from ${JSON.stringify(join(here, to))}`);
      }
      return { contents: source, loader: 'tsx' };
    });
  },
};

/** Compiles one of the reference's Tailwind entry files, scanning the
 *  reference's renderer for classes as its own build does. */
function tailwind(input, output) {
  const run = spawnSync(
    join(root, 'node_modules/.bin/tailwindcss'),
    ['-i', input, '-o', output],
    { cwd: renderer, encoding: 'utf8' },
  );
  if (run.status !== 0) {
    console.error(run.stderr);
    process.exit(1);
  }
}

export async function build() {
  rmSync(out, { recursive: true, force: true });
  mkdirSync(out, { recursive: true });

  tailwind('launcher/launcher.css', join(out, 'launcher.css'));
  tailwind('index.css', join(out, 'settings.css'));

  await esbuild.build({
    entryPoints: {
      launcher: join(here, 'src/launcher.tsx'),
      settings: join(here, 'src/settings.tsx'),
      sheets: join(here, 'src/sheets.tsx'),
      overlay: join(here, 'src/overlay.tsx'),
      edgeTray: join(here, 'src/edgeTray.tsx'),
      fonts: join(here, 'src/fonts.css'),
    },
    bundle: true,
    outdir: out,
    format: 'iife',
    jsx: 'automatic',
    target: 'chrome130',
    loader: { '.woff2': 'file', '.woff': 'file' },
    // The fonts are found from the harness, where node_modules is the repo's.
    nodePaths: [join(root, 'node_modules')],
    define: { 'process.env.NODE_ENV': '"production"' },
    plugins: [noTools, recordList, movedShared, appCorePlugin],
    logLevel: 'warning',
  });

  const page = (name) => `<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <link rel="stylesheet" href="fonts.css" />
    <link rel="stylesheet" href="${name}.css" />
  </head>
  <body>
    <div id="root"></div>
    <script src="${name}.js"></script>
  </body>
</html>
`;
  writeFileSync(join(out, 'launcher.html'), page('launcher'));
  writeFileSync(join(out, 'settings.html'), page('settings'));
  // The contact sheets are drawn on the launcher's page and stylesheet.
  writeFileSync(
    join(out, 'sheets.html'),
    page('launcher').replace('launcher.js', 'sheets.js'),
  );
  // An overlay's page too, as in Electron.
  writeFileSync(
    join(out, 'overlay.html'),
    page('launcher').replace('launcher.js', 'overlay.js'),
  );
  // The Top-Edge Tray's page, as in Electron.
  writeFileSync(
    join(out, 'edgeTray.html'),
    page('launcher').replace('launcher.js', 'edgeTray.js'),
  );
  return out;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  await build();
  console.log(`harness built in ${out}`);
}
