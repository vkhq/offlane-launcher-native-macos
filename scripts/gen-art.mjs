#!/usr/bin/env node
// Generates the launcher's art from the reference copy of the Electron launcher:
//   Sources/LauncherApp/Resources/art.json
//     - rows: every row picture of rowArt.ts (tile, marks, badge), by group and id;
//     - tiles: each tile's gradient (sampled in Oklab, as Chromium draws it),
//       fill and cut colour, from RowIcon.tsx's classes and the tokens;
//     - tones, the white shade, the badge disc, the tile's box: rendered from
//       RowIcon.tsx itself;
//     - icons: the parts of each line icon the launcher and its Settings use
//       (components/icons.tsx), and quicklinks' icon names;
//     - glyphs: the ⌘K panel's action glyphs (ActionGlyph.tsx);
//     - placeholders: what a tall box's Insert Placeholder menu offers, for a
//       link and for a text (form/TextField.tsx).
//   Tests/LauncherKitTests/Fixtures/golden/svg-paths.json (unless --no-golden)
//     - every path's bounding box, length and points along it, measured by
//       Chromium (Playwright), for the Swift path parser's tests.
// Run: npm run gen:art (after npm run gen:tokens).
import { readdirSync, readFileSync, statSync, writeFileSync, mkdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import * as esbuild from 'esbuild';

import { appCorePlugin, appModule } from './appCore.mjs';

import { oklabStops, parseColor, encode } from './lib/color.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const ref = join(root, 'reference/offlane-app');
const renderer = join(ref, 'src/renderer');
const noGolden = process.argv.includes('--no-golden');
const GRADIENT_STOPS = 9;

const fail = (msg) => {
  console.error(`gen-art: ${msg}`);
  process.exit(1);
};

const tokens = JSON.parse(readFileSync(join(root, 'Tests/LauncherKitTests/Fixtures/tokens.json'), 'utf8'));
const classColor = (cls, prop) => {
  const decls = tokens.classes[cls] ?? fail(`no class ${cls} in tokens.json (run npm run gen:tokens)`);
  const css = decls[prop] ?? fail(`class ${cls} sets no ${prop}`);
  const c = parseColor(css) ?? fail(`not a colour: ${css} (${cls})`);
  return c;
};
const out = (c) => ({ ...encode(c) });

// ---------------------------------------------------------------------------
// 1. Load the reference modules, with a stub React that records elements.

const entry = `
export * as rowArt from ${JSON.stringify(join(renderer, 'launcher/rowArt.ts'))};
export * as rowIcon from ${JSON.stringify(join(renderer, 'launcher/RowIcon.tsx'))};
export * as icons from ${JSON.stringify(join(renderer, 'components/icons.tsx'))};
export * as actionGlyph from ${JSON.stringify(join(renderer, 'launcher/ActionGlyph.tsx'))};
export * as formParts from ${JSON.stringify(join(renderer, 'launcher/views/form/parts.tsx'))};
export * as textField from ${JSON.stringify(join(renderer, 'launcher/views/form/TextField.tsx'))};
export * as quicklinkIcons from ${JSON.stringify(appModule('shared/launcher/quicklinkIcons'))};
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
export default { Fragment, useId };
`;
// Module-private data the art needs, exported for this generator only (in
// memory; the reference files stay as they are).
const reveal = {
  'RowIcon.tsx': '\nexport const __tiles = tiles; export const __toneClasses = toneClasses;\n',
  'ActionGlyph.tsx': '\nexport const __glyphs = glyphs;\n',
  'TextField.tsx': '\nexport const __placeholders = LINK_PLACEHOLDERS; export const __textPlaceholders = TEXT_PLACEHOLDERS;\n',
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
      if (name === 'icons.tsx') {
        // Keep each icon's parts as well as its component.
        contents = contents.replace(
          /function makeIcon\(name: string, parts: Parts\): AppIcon \{/,
          (m) => `export const __parts: Record<string, Parts> = {};\n${m}\n  __parts[name] = parts;`,
        );
        if (!contents.includes('__parts[name] = parts')) fail('makeIcon in icons.tsx changed shape');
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
  plugins: [appCorePlugin, plugin],
  logLevel: 'error',
});
const tmp = join(root, 'node_modules/.cache/gen-art-bundle.mjs');
mkdirSync(dirname(tmp), { recursive: true });
writeFileSync(tmp, built.outputFiles[0].text);
const mod = await import(pathToFileURL(tmp).href + `?${Date.now()}`);

// Finds elements in a recorded tree.
function* elements(node) {
  if (!node || typeof node !== 'object') return;
  if (Array.isArray(node)) {
    for (const n of node) yield* elements(n);
    return;
  }
  if (node.type) yield node;
  yield* elements(node.props?.children);
}
const find = (tree, type) => [...elements(tree)].filter((e) => e.type === type);

// ---------------------------------------------------------------------------
// 2. Row pictures.

const rows = {};
for (const [key, value] of Object.entries(mod.rowArt)) {
  if (key === 'badges') continue;
  if (!key.endsWith('Art')) continue;
  const group = key.slice(0, -3);
  rows[group] = value.tile ? { [group]: value } : value;
}
const badgeNames = Object.keys(mod.rowArt.badges);
for (const [group, arts] of Object.entries(rows)) {
  for (const [id, art] of Object.entries(arts)) {
    if (!art.tile || !Array.isArray(art.marks)) fail(`${group}.${id} is not row art`);
    if (art.badge && !badgeNames.includes(art.badge)) fail(`${group}.${id}: unknown badge ${art.badge}`);
  }
}

// ---------------------------------------------------------------------------
// 3. Tiles, tones, the white shade and the badge, from RowIcon.tsx.

const tiles = {};
for (const [name, classes] of Object.entries(mod.rowIcon.__tiles)) {
  const list = classes.split(/\s+/);
  const from = list.find((c) => c.startsWith('from-'));
  const to = list.find((c) => c.startsWith('to-'));
  const bg = list.find((c) => c.startsWith('bg-') && !c.startsWith('bg-linear'));
  const text = list.find((c) => c.startsWith('text-'));
  const tile = { cut: out(classColor(text, 'color')) };
  if (from && to) {
    if (!list.includes('bg-linear-to-b')) fail(`tile ${name}: only top-to-bottom gradients are known`);
    const a = classColor(from, '--tw-gradient-from');
    const b = classColor(to, '--tw-gradient-to');
    tile.gradient = { from: out(a), to: out(b), space: 'oklab', stops: oklabStops(a, b, GRADIENT_STOPS) };
  } else if (bg) {
    tile.fill = out(classColor(bg, 'background-color'));
  }
  tiles[name] = tile;
}

const tones = { white: 'shade' };
for (const [tone, cls] of Object.entries(mod.rowIcon.__toneClasses)) {
  tones[tone] = cls ? out(classColor(cls, 'color')) : 'cut';
}

// Render a tile with every part once, and read its numbers.
const sample = mod.rowIcon.RowIcon({
  art: { tile: 'brand', marks: [['white', 'M0 0'], ['cut', 'M0 0', 1]], badge: badgeNames[0] },
});
const span = sample;
const spanClasses = span.props.className.split(/\s+/);
const size = spanClasses.find((c) => c.startsWith('size-'));
const rounded = spanClasses.find((c) => c.startsWith('rounded'));
const shadow = spanClasses.find((c) => c.startsWith('shadow-'));
const tokenOf = (group, cls) =>
  Object.entries(tokens.tokens[group]).find(([, v]) => v.source === cls)?.[0] ?? fail(`no ${group} token from ${cls}`);
const svg = find(span, 'svg')[0];
const grad = find(span, 'linearGradient')[0];
const stops = find(grad, 'stop');
const g = find(span, 'g')[0];
const disc = find(g, 'circle')[0];
const badgePath = find(g, 'path')[0];
const translate = g.props.transform.match(/translate\(([-\d.]+)[ ,]+([-\d.]+)\)/);
const camelOf = (t) => t.replace(/-([a-z0-9])/g, (_, c) => c.toUpperCase());
// The launcher's own tokens (launcher.css @theme): size-launcher-tile,
// rounded-launcher-tile-css (the page's stand-in for the continuous corner
// whose radius is --radius-launcher-tile) and shadow-launcher-tile.
const own = (prefix, cls, group, suffix = '') => {
  const m = cls?.match(new RegExp(`^${prefix}-launcher-([\\w-]+?)${suffix}$`));
  if (!m) fail(`the tile's ${prefix} class is ${cls}, not one of the launcher's tokens`);
  const name = camelOf(m[1]);
  const v = tokens.launcher[group][name] ?? fail(`no launcher ${group} token ${name} (${cls})`);
  return { name, v };
};
const sizeT = own('size', size, 'size');
const radiusT = own('rounded', rounded, 'radius', '-css');
const shadowT = own('shadow', shadow, 'shadow');
const tile = {
  size: sizeT.v.value,
  sizeToken: `Launcher.Size.${sizeT.name}`,
  radius: radiusT.v.value,
  radiusToken: `Launcher.Radius.${radiusT.name}`,
  shadowToken: `Launcher.Shadow.${shadowT.name}`,
  viewBox: svg.props.viewBox.split(/\s+/).map(Number),
  lineCap: svg.props.strokeLinecap,
  lineJoin: svg.props.strokeLinejoin,
};
if (!(tile.size > 0)) fail('could not read the tile size');
const whiteShade = {
  x1: Number(grad.props.x1),
  y1: Number(grad.props.y1),
  x2: Number(grad.props.x2),
  y2: Number(grad.props.y2),
  units: grad.props.gradientUnits,
  stops: stops.map((s) => ({ location: Number(s.props.offset ?? 0), ...out(parseColor(s.props.stopColor)) })),
};
const badge = {
  center: [Number(translate[1]), Number(translate[2])],
  radius: Number(disc.props.r),
  fill: out(classColor(disc.props.className, 'fill')),
  stroke: out(parseColor(badgePath.props.stroke)),
  lineWidth: Number(badgePath.props.strokeWidth),
  paths: mod.rowArt.badges,
};

// A line icon on a tile (LineIcon): its size and line width.
const lineIconTree = mod.rowIcon.LineIcon({ Icon: mod.icons.Search, tile: 'link' });
const lineSvg = find(lineIconTree, 'svg')[0];
const lineIcon = {
  size: Number(lineSvg.props.width),
  lineWidth: Number(lineSvg.props.strokeWidth),
  color: out(classColor(lineSvg.props.className, 'color')),
};

// ---------------------------------------------------------------------------
// 4. Line icons and action glyphs.

// The icons the reference's launcher files and Settings import.
const used = new Set();
const walkDir = (dir) => {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) walkDir(p);
    else if (/\.tsx?$/.test(name) && !p.endsWith('components/icons.tsx')) {
      const text = readFileSync(p, 'utf8');
      for (const m of text.matchAll(/import\s*\{([^}]*)\}\s*from\s*'[./]*(?:components\/)?icons'/g)) {
        for (const part of m[1].split(',')) {
          const n = part.trim();
          // Icons are components, named in capitals; the module's helpers
          // (`iconNamed`) are not icons.
          if (n && !n.startsWith('type ') && /^[A-Z]/.test(n)) used.add(n);
        }
      }
    }
  }
};
walkDir(join(ref, 'src'));
const parts = mod.icons.__parts;
const iconSet = {};
for (const name of [...used].sort()) {
  if (!parts[name]) fail(`icon ${name} is imported but not made by makeIcon`);
  iconSet[name] = parts[name];
}
const iconTree = mod.icons.Search({});
const iconSvg = find(iconTree, 'svg')[0];
const icons = {
  viewBox: iconSvg.props.viewBox.split(/\s+/).map(Number),
  size: Number(iconSvg.props.width),
  lineWidth: Number(iconSvg.props.strokeWidth),
  lineCap: iconSvg.props.strokeLinecap,
  lineJoin: iconSvg.props.strokeLinejoin,
  set: iconSet,
};
// Dots are drawn heavier than lines: read the factor from an icon with dots.
const withDots = Object.entries(parts).find(([, p]) => p.dots);
if (withDots) {
  const t = mod.icons[withDots[0]]({ strokeWidth: 10 });
  const dotPath = find(t, 'path').find((p) => p.props.d === withDots[1].dots);
  icons.dotFactor = Number(dotPath.props.strokeWidth) / 10;
}
const quicklinkIcons = Object.fromEntries(
  Object.entries(mod.formParts.quicklinkIcons).map(([id, Icon]) => [id, Icon.displayName]),
);
for (const name of Object.values(quicklinkIcons)) if (!iconSet[name]) iconSet[name] = parts[name];

// Each tool's own line icon, by the tool's id, as its manifest in the core
// names it (⌘K draws it for what is done in that tool).
const toolIcons = {};
const toolsDir = join(ref, 'offlane-core/tools');
for (const group of readdirSync(toolsDir)) {
  const groupDir = join(toolsDir, group);
  if (!statSync(groupDir).isDirectory()) continue;
  for (const tool of readdirSync(groupDir)) {
    let text;
    try {
      text = readFileSync(join(groupDir, tool, 'manifest.ts'), 'utf8');
    } catch {
      continue;
    }
    const id = text.match(/^\s*id: '([^']+)'/m)?.[1];
    const icon = text.match(/^\s*icon: '([^']+)'/m)?.[1];
    if (!id || !icon) fail(`tool ${group}/${tool}: no id or icon in its manifest`);
    if (!parts[icon]) fail(`tool ${id}: icon ${icon} is not made by makeIcon`);
    toolIcons[id] = icon;
    if (!iconSet[icon]) iconSet[icon] = parts[icon];
  }
}
if (Object.keys(toolIcons).length === 0) fail('no tools found in the core');

const glyphTree = mod.actionGlyph.ActionGlyph({ id: 'open' });
const glyphSvg = find(glyphTree, 'svg')[0];
const glyphs = {
  viewBox: glyphSvg.props.viewBox.split(/\s+/).map(Number),
  size: Number(glyphSvg.props.width),
  lineWidth: Number(glyphSvg.props.strokeWidth),
  lineCap: glyphSvg.props.strokeLinecap,
  lineJoin: glyphSvg.props.strokeLinejoin,
  paths: mod.actionGlyph.__glyphs,
};

// What a tall box's Insert Placeholder offers: each placeholder and its name.
const placeholderList = (list) => list.map(({ value, label }) => ({ value, label }));
const placeholders = {
  link: placeholderList(mod.textField.__placeholders),
  text: placeholderList(mod.textField.__textPlaceholders),
};
if (placeholders.link.length === 0 || placeholders.text.length === 0) fail('no placeholders in TextField.tsx');

// ---------------------------------------------------------------------------
// 5. Write art.json.

const appPin = readFileSync(join(root, 'APP_PIN'), 'utf8').trim();
const art = {
  generatedBy: 'scripts/gen-art.mjs',
  appPin,
  tile,
  tiles,
  tones,
  whiteShade,
  badge,
  lineIcon,
  rows,
  icons,
  quicklinkIcons,
  toolIcons,
  glyphs,
  placeholders,
};
const artPath = join(root, 'Sources/LauncherApp/Resources/art.json');
mkdirSync(dirname(artPath), { recursive: true });
writeFileSync(artPath, JSON.stringify(art, null, 1) + '\n');
const rowCount = Object.values(rows).reduce((n, g) => n + Object.keys(g).length, 0);
console.log(
  `art: ${rowCount} row pictures in ${Object.keys(rows).length} groups, ${Object.keys(tiles).length} tiles, ` +
    `${Object.keys(iconSet).length} icons, ${Object.keys(glyphs.paths).length} glyphs → ${relative(root, artPath)}`,
);

// ---------------------------------------------------------------------------
// 6. Goldens for the path parser, measured by Chromium.

if (noGolden) process.exit(0);

const paths = new Set();
for (const g of Object.values(rows)) for (const a of Object.values(g)) for (const [, d] of a.marks) paths.add(d);
for (const d of Object.values(badge.paths)) paths.add(d);
for (const p of Object.values(iconSet)) for (const d of Object.values(p)) paths.add(d);
for (const d of Object.values(glyphs.paths)) paths.add(d);
const list = [...paths].sort();

let chromium;
try {
  ({ chromium } = createRequire(import.meta.url)('playwright'));
} catch {
  fail('Playwright is not installed here; run with --no-golden to skip the goldens');
}
const browser = await chromium.launch();
const page = await browser.newPage();
await page.setContent('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"></svg>');
const measured = await page.evaluate((ds) => {
  const svg = document.querySelector('svg');
  return ds.map((d) => {
    const p = document.createElementNS('http://www.w3.org/2000/svg', 'path');
    p.setAttribute('d', d);
    svg.appendChild(p);
    const b = p.getBBox();
    const length = p.getTotalLength();
    const points = [0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875, 1].map((t) => {
      const q = p.getPointAtLength(length * t);
      return [q.x, q.y];
    });
    p.remove();
    return { d, bbox: [b.x, b.y, b.width, b.height], length, points };
  });
}, list);
const version = browser.version();
await browser.close();
const r6 = (v) => Number(v.toFixed(5)) + 0;
const golden = {
  generatedBy: 'scripts/gen-art.mjs',
  measuredBy: `Chromium ${version}: SVGGraphicsElement.getBBox, SVGPathElement.getTotalLength and getPointAtLength`,
  paths: measured.map((m) => ({
    d: m.d,
    bbox: m.bbox.map(r6),
    length: r6(m.length),
    points: m.points.map((p) => p.map(r6)),
  })),
};
const goldenPath = join(root, 'Tests/LauncherKitTests/Fixtures/golden/svg-paths.json');
mkdirSync(dirname(goldenPath), { recursive: true });
writeFileSync(goldenPath, JSON.stringify(golden, null, 1) + '\n');
console.log(`golden: ${golden.paths.length} paths → ${relative(root, goldenPath)}`);
