#!/usr/bin/env node
// The held rows' pictures and words, as the Electron launcher draws them
// (reference/offlane-app at APP_PIN, ResultList.tsx's lookOf and labelOf),
// for the native launcher's RowLook tests:
//   Tests/LauncherKitTests/Fixtures/golden/held-looks.json
// Every row the core can offer for files held: each File row, each folder's
// row, the row that does two runs again, and every tool in the core's
// catalogue as a held row (plain, with a choice, for one kind among
// several), with ↵ running it and opening it. A picture is named as
// art.json names it (`group/id`), or `icon/<Name>@<tile>` for a line icon
// on a tile. Then the sections a video held from Finder's selection
// gives before anything is typed (the core's own rowsForFiles, with each
// tool's launch.ts, then the File section's rows), for the panel's golden.
// Run: npm run gen:held (part of npm run gen).
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import * as esbuild from 'esbuild';

import { appCore, appCorePlugin, appModule } from './appCore.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const renderer = join(root, 'reference/offlane-app/src/renderer');
const out = join(root, 'Tests/LauncherKitTests/Fixtures/golden/held-looks.json');

const fail = (msg) => {
  console.error(`gen-golden-held: ${msg}`);
  process.exit(1);
};

/** Each tool's launch.ts in the core package's copy, by tool id. */
function launchFiles() {
  const tools = join(appCore, 'tools');
  return readdirSync(tools, { recursive: true })
    .filter((f) => f.endsWith('/launch.ts'))
    .sort()
    .map((f) => [f.split('/').at(-2), join(tools, f)]);
}

const entry = `
export * as rowArt from ${JSON.stringify(join(renderer, 'launcher/rowArt.ts'))};
export * as resultList from ${JSON.stringify(join(renderer, 'launcher/ResultList.tsx'))};
export * as held from ${JSON.stringify(appModule('shared/launcher/held'))};
export * as toolsProvider from ${JSON.stringify(join(renderer, 'launcher/providers/tools.ts'))};
export * as heldRows from ${JSON.stringify(appModule('shared/launcher/heldRows'))};
export * as fileRows from ${JSON.stringify(appModule('shared/launcher/fileRows'))};
export * as fileTools from ${JSON.stringify(appModule('shared/launcher/fileTools'))};
export { catalog } from 'offlane-core/shared';
${launchFiles().map(([id, file], at) => `import launch${at} from ${JSON.stringify(file)};`).join('\n')}
export const launches = { ${launchFiles().map(([id], at) => `${JSON.stringify(id)}: launch${at}`).join(', ')} };
`;
const react = `
export const Fragment = Symbol.for('fragment');
export const jsx = (type, props) => (typeof type === 'function' ? type(props) : { type, props });
export const jsxs = jsx;
export const useId = () => 'id';
const noop = () => {};
export const useState = (v) => [typeof v === 'function' ? v() : v, noop];
export const useRef = (v) => ({ current: v });
export const useEffect = noop;
export const useLayoutEffect = noop;
export const useMemo = (f) => f();
export const useCallback = (f) => f;
export const memo = (f) => f;
export const forwardRef = (f) => f;
export const createContext = (v) => ({ Provider: noop, _v: v });
export const useContext = (c) => c?._v;
export const useSyncExternalStore = (s, get) => get();
export default { Fragment, useId };
`;
// Module-private functions, exported for this generator only (in memory;
// the reference files stay as they are).
const reveal = {
  'ResultList.tsx': '\nexport const __lookOf = lookOf; export const __labelOf = labelOf;\n',
};
const plugin = {
  name: 'reference',
  setup(build) {
    build.onResolve({ filter: /^react(\/jsx-runtime)?$/ }, () => ({ path: 'react', namespace: 'stub' }));
    build.onResolve({ filter: /^react-dom$/ }, () => ({ path: 'react-dom', namespace: 'stub' }));
    build.onLoad({ filter: /.*/, namespace: 'stub' }, (args) => ({
      contents: args.path === 'react-dom' ? 'export const createPortal = (node) => node; export const flushSync = (f) => f();' : react,
      loader: 'js',
    }));
    build.onLoad({ filter: /\.(ts|tsx)$/ }, (args) => {
      let contents = readFileSync(args.path, 'utf8');
      const name = args.path.split('/').pop();
      if (reveal[name]) contents += reveal[name];
      // Webpack finds each tool's launch.ts with require.context: none
      // here, which changes no picture (a row's `does` is given).
      if (args.path.endsWith('renderer/launcher/providers/tools.ts')) {
        contents = contents.replaceAll(
          'require.context(',
          '((..._ignored) => Object.assign(() => ({}), { keys: () => [] }))(',
        );
      }
      return { contents, loader: name.endsWith('x') ? 'tsx' : 'ts' };
    });
  },
};
const built = await esbuild.build({
  stdin: { contents: entry, resolveDir: root, loader: 'js' },
  bundle: true,
  format: 'esm',
  platform: 'node',
  write: false,
  jsx: 'automatic',
  loader: { '.css': 'empty', '.svg': 'text', '.png': 'empty' },
  plugins: [appCorePlugin, plugin],
  logLevel: 'error',
});
const tmp = join(root, 'node_modules/.cache/gen-golden-held-bundle.mjs');
mkdirSync(dirname(tmp), { recursive: true });
writeFileSync(tmp, built.outputFiles[0].text);
const mod = await import(pathToFileURL(tmp).href + `?${Date.now()}`);
const { __lookOf: lookOf, __labelOf: labelOf } = mod.resultList;
if (!lookOf || !labelOf) fail('lookOf or labelOf missing from ResultList.tsx');

// Each row picture by the object rowArt.ts makes it, named as art.json is.
const names = new Map();
for (const [key, value] of Object.entries(mod.rowArt)) {
  if (key === 'badges' || !key.endsWith('Art')) continue;
  const group = key.slice(0, -3);
  if (value.tile) names.set(value, `${group}/${group}`);
  else for (const [id, art] of Object.entries(value)) names.set(art, `${group}/${id}`);
}
const nameOf = (look) => {
  if (names.has(look)) return names.get(look);
  if (look?.Icon) {
    const icon = look.Icon.displayName ?? look.Icon.name;
    if (!icon) fail(`a line icon without a name: ${JSON.stringify(look)}`);
    return `icon/${icon}@${look.tile}`;
  }
  fail(`a look that isn't row art: ${JSON.stringify(look)}`);
};

// The rows.
const hold = 'h1';
const ids = [];
for (const action of ['open', 'reveal', 'quick-look', 'copy-file', 'copy-path', 'privacy', 'open-link', 'copy-link']) {
  ids.push({ id: mod.held.heldRowId(hold, mod.held.heldFileKey(action)) });
}
for (const inside of ['video', 'audio', 'image', 'pdf', 'file', 'all']) {
  ids.push({ id: mod.held.heldRowId(hold, mod.held.heldInsideKey(inside)) });
}
ids.push({ id: mod.held.heldRowId(hold, mod.held.AGAIN_KEY) });
const tools = [...mod.catalog].map((tool) => tool.id ?? tool.manifest?.id).filter(Boolean).sort();
if (tools.length < 40) fail(`only ${tools.length} tools in the core's catalogue`);
for (const tool of tools) {
  for (const does of ['run', 'open']) ids.push({ id: mod.held.heldRowId(hold, tool), does });
  ids.push({ id: mod.held.heldRowId(hold, `${tool}:small`), does: 'run' });
  ids.push({ id: mod.held.heldRowId(hold, `${tool}@video`), does: 'run' });
}
// One the launcher doesn't know.
ids.push({ id: mod.held.heldRowId(hold, 'no-such-tool'), does: 'open' });

const rows = ids.map(({ id, does }) => {
  if (!mod.held.parseHeldRowId(id)) fail(`${id} isn't a held row's id`);
  const item = { id, source: 'held', title: id, actions: [], ...(does && { does }) };
  return { id, ...(does && { does }), picture: nameOf(lookOf(item)), label: labelOf(item) };
});

// A video held from Finder's selection: the core's rows for it, nothing
// used yet, every toolkit there; then the File section; each found and
// said as the page's tool words say (its subtitle).
const launches = mod.launches;
if (Object.keys(launches).length < 10) fail(`only ${Object.keys(launches).length} launch.ts files`);
const infos = [...mod.catalog].map(({ manifest }) => ({
  id: manifest.id,
  name: manifest.name,
  accepts: manifest.accepts ?? [],
  ...(manifest.oneFile && { oneFile: true }),
  ...(manifest.enabledBy && { enabledBy: manifest.enabledBy }),
}));
const name = 'Holiday.mov';
const toolRows = mod.fileRows.rowsForFiles(hold, ['video'], [mod.heldRows.namedFacts(name, 'video')], {
  toolsFor: (kinds) => mod.fileTools.toolsForKinds(kinds, infos, [], {}, 0),
  launchOf: (id) => launches[id],
});
const fileActions = ['open', 'reveal', 'quick-look', 'copy-file', 'copy-path'];
const fileRowsHeld = fileActions.map((file) => ({
  id: mod.held.heldRowId(hold, mod.held.heldFileKey(file)),
  file,
  title: mod.held.heldFileTitle(file),
  section: 'file',
  // The contract's HeldRow always says what ↵ does; a File row's is done.
  does: 'run',
}));
const state = {
  id: hold, what: 'files', origin: 'finder', label: name, kind: 'video', count: 1,
  rows: [...toolRows, ...fileRowsHeld],
};
const video = mod.held.heldSections(state, '', mod.toolsProvider.toolWords).filter((section) => section.items.length > 0).map((section) => ({
  heading: section.heading,
  items: section.items.map(({ keywords, description, ...item }) => ({
    ...item,
    picture: nameOf(lookOf(item)),
    label: labelOf(item),
  })),
}));
const videoRows = video.flatMap((section) => section.items);
if (!videoRows.some((item) => item.id.startsWith(`held:${hold}:compress-video`))) {
  fail('no Compress Video row for a video held');
}

const appPin = readFileSync(join(root, 'APP_PIN'), 'utf8').trim();
writeFileSync(
  out,
  JSON.stringify({ generatedBy: 'scripts/gen-golden-held.mjs', appPin, rows, video, videoHeld: state }, null, 2) + '\n',
);
console.log(`held looks: ${rows.length} rows, ${tools.length} tools; a video held: ${videoRows.length} rows -> ${out}`);
