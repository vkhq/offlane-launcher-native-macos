#!/usr/bin/env node
// Generates the design tokens from the reference copy of the Electron launcher:
// compiles its launcher.css (with theme.css) with the Tailwind v4 CLI over the
// reference's own sources, resolves every utility class the launcher and its
// Settings use, and writes
//   Sources/LauncherKit/Design/Tokens.swift      colours (Display P3 and sRGB),
//                                                spacing, lengths, radii, type,
//                                                shadows, blurs, opacities, panel
//   Tests/LauncherKitTests/Fixtures/tokens.json  the same, plus every class's
//                                                resolved declarations
// Run: npm run gen:tokens (after scripts/update-reference.sh).
import { spawnSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import * as esbuild from 'esbuild';

import { appCorePlugin } from './appCore.mjs';
import { encode, parseColor, splitTop } from './lib/color.mjs';
import { parseCss, unescapeClass } from './lib/css.mjs';
import { swiftHeader, swiftNumber, swiftIdent } from './lib/swift.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const renderer = join(root, 'reference/offlane-app/src/renderer');
const REM = 16;

// ---------------------------------------------------------------------------
// 1. Compile.

const tw = spawnSync(join(root, 'node_modules/.bin/tailwindcss'), ['-i', 'launcher/launcher.css'], {
  cwd: renderer,
  encoding: 'utf8',
  maxBuffer: 64 << 20,
});
if (tw.status !== 0) {
  console.error(tw.stderr);
  process.exit(1);
}
const css = parseCss(tw.stdout);

// ---------------------------------------------------------------------------
// 2. Theme variables, @property initial values, and the utilities.

const theme = new Map();
const initial = new Map();
const utilities = new Map(); // class → { decls: Map, selector }

function walk(node, layer) {
  for (const child of node.children) {
    if (child.type === 'at') {
      const m = child.prelude.match(/^@layer\s+([\w-]+)$/);
      if (m) walk(child, m[1]);
      else if (child.prelude.startsWith('@property')) {
        const name = child.prelude.split(/\s+/)[1];
        const iv = child.decls.find(([p]) => p === 'initial-value');
        if (iv) initial.set(name, iv[1]);
      } else if (child.prelude.startsWith('@supports') && layer === 'properties') {
        walk(child, layer);
      }
      continue;
    }
    if (/(^|,)\s*:root\b/.test(child.prelude)) {
      // Theme first; unlayered :root rules (the launcher's own) come later and win.
      for (const [p, v] of child.decls) if (p.startsWith('--')) theme.set(p, v);
      continue;
    }
    if (layer === 'properties') {
      for (const [p, v] of child.decls) if (p.startsWith('--') && !initial.has(p)) initial.set(p, v);
      continue;
    }
    if (layer !== 'utilities') continue;
    const m = child.prelude.match(/^\.((?:\\.|[^\s:.>+~,[])+(?:\\.|[^\s>+~,])*?)(?=$|[\s>+~,]|:(?![^\s]*\\))/);
    if (!m) continue;
    let cls = unescapeClass(m[1]);
    const decls = new Map();
    const take = (n) => {
      for (const [p, v] of n.decls) decls.set(p, v);
      // Nested @supports and @media: Chromium takes the modern branch.
      for (const c of n.children) if (c.type === 'at') take(c);
    };
    take(child);
    const prev = utilities.get(cls);
    utilities.set(cls, {
      selector: child.prelude,
      decls: prev ? new Map([...prev.decls, ...decls]) : decls,
    });
  }
}
walk(css, null);

// ---------------------------------------------------------------------------
// 3. Resolving values.

/** A value on one line: a declaration written over several lines (a
 *  `color-mix(` with its arguments below it) reads as one. */
const oneLine = (value) => value.replace(/\s+/g, ' ').replace(/\(\s+/g, '(').replace(/\s+\)/g, ')').trim();

function resolveVars(value, local, seen = new Set()) {
  return oneLine(resolveVarsAsWritten(value, local, seen));
}

function resolveVarsAsWritten(value, local, seen) {
  let out = '';
  let i = 0;
  while (i < value.length) {
    const at = value.indexOf('var(', i);
    if (at < 0) {
      out += value.slice(i);
      break;
    }
    out += value.slice(i, at);
    let depth = 0;
    let j = at + 3;
    for (; j < value.length; j++) {
      if (value[j] === '(') depth++;
      if (value[j] === ')' && --depth === 0) break;
    }
    const inner = value.slice(at + 4, j);
    const [name, ...rest] = splitTop(inner, ',');
    const key = name.trim();
    const fallback = rest.length ? rest.join(',') : undefined;
    let v;
    if (seen.has(key)) v = undefined;
    else if (local.has(key)) v = local.get(key);
    else if (theme.has(key)) v = theme.get(key);
    else if (fallback !== undefined) v = fallback;
    else if (initial.has(key)) v = initial.get(key);
    out += v === undefined ? '' : resolveVars(v, local, new Set([...seen, key]));
    i = j + 1;
  }
  return out.trim();
}

/** A length in points (px), or null. Handles px, rem, unitless 0, calc(). */
function length(text) {
  const t = text.trim();
  if (/^-?[\d.]+(px)?$/.test(t)) return parseFloat(t);
  if (/^-?[\d.]+rem$/.test(t)) return parseFloat(t) * REM;
  const m = t.match(/^calc\((.*)\)$/s);
  if (m) {
    const expr = m[1]
      .replace(/calc\(/g, '(')
      .replace(/(-?[\d.]+)rem/g, `($1*${REM})`)
      .replace(/(-?[\d.]+)px/g, '($1)')
      .replace(/infinity/g, 'Infinity');
    if (/^[\d.\s()+\-*/eInfity]*$/.test(expr)) {
      const v = Function(`"use strict"; return (${expr});`)();
      if (typeof v === 'number' && !Number.isNaN(v)) return v;
    }
  }
  return null;
}

const resolved = new Map(); // class → { prop: value }
for (const [cls, { decls }] of utilities) {
  const local = new Map([...decls].filter(([p]) => p.startsWith('--')));
  const out = {};
  for (const [p, v] of decls) {
    if (p.startsWith('--') && !/^--tw-(gradient-(from|to)|shadow|ring-color|leading|font-weight|blur|mask-bottom-from-position)$/.test(p)) continue;
    out[p] = resolveVars(v, local);
  }
  resolved.set(cls, out);
}

// ---------------------------------------------------------------------------
// 4. Tokens.

const fail = (msg) => {
  console.error(`gen-tokens: ${msg}`);
  process.exit(1);
};
const camel = (s) => s.replace(/[-_]+([a-z0-9])/gi, (_, c) => c.toUpperCase());
/** `9.5` → `9_5`. */
const step = (n) => String(n).replace('.', '_').replace('-', '');

const tokens = {
  color: {},
  spacing: {},
  length: {},
  radius: {},
  fontSize: {},
  lineHeight: {},
  weight: {},
  shadow: {},
  blur: {},
  opacity: {},
  borderWidth: {},
  fontFamily: {},
  panel: {},
};

function addColor(name, text, source) {
  const c = parseColor(text);
  if (!c) fail(`not a colour: ${text} (${source})`);
  const value = { ...encode(c), css: text, source };
  const prev = tokens.color[name];
  if (prev && JSON.stringify(prev.p3) !== JSON.stringify(value.p3)) {
    fail(`two colours named ${name}: ${prev.css} (${prev.source}) and ${text} (${source})`);
  }
  if (!prev) tokens.color[name] = value;
}

// Every theme colour Tailwind kept, by its theme name.
const themeColors = {};
for (const [k, v] of theme) {
  if (!k.startsWith('--color-')) continue;
  const name = k.slice('--color-'.length);
  // A theme colour may name another (`--color-link: var(--color-green-900)`).
  const text = resolveVars(v, new Map());
  themeColors[name] = { ...encode(parseColor(text)), css: text };
  addColor(camel(name), text, k);
}

const COLOR_PROPS = new Set([
  'color',
  'background-color',
  'border-color',
  'fill',
  'stroke',
  'caret-color',
  'accent-color',
  'text-decoration-color',
  'outline-color',
  '--tw-ring-color',
  '--tw-gradient-from',
  '--tw-gradient-to',
]);
const UTILITY_PREFIX =
  /^(?:text|bg|border(?:-[trblxy])?|fill|stroke|caret|accent|decoration|outline|ring|from|to|via)-/;

// Arbitrary shadows need a name here: the generator can't invent one.
const SHADOW_NAMES = {
  'shadow-[inset_0_0.5px_0_rgb(255_255_255/0.35),inset_0_0_0_0.5px_rgb(255_255_255/0.1)]': 'tileInset',
};

function parseShadows(text) {
  return splitTop(text, ',')
    .map((s) => s.trim())
    .filter(Boolean)
    .map((s) => {
      const inset = /\binset\b/.test(s);
      const body = s.replace(/\binset\b/, '').trim();
      // The colour is the one part that isn't a length.
      const parts = splitTop(body, ' ').filter(Boolean);
      const lens = [];
      let color = null;
      for (const p of parts) {
        const l = length(p);
        if (l !== null) lens.push(l);
        else color = p;
      }
      const [x = 0, y = 0, blur = 0, spread = 0] = lens;
      const c = color ? parseColor(color) : null;
      return { x, y, blur, spread, inset, color: c ? { ...encode(c), css: color } : null };
    })
    .filter((s) => s.color && s.color.p3[3] > 0);
}

for (const [cls, decls] of resolved) {
  // Variants before the utility, and an attribute selector a variant adds
  // after it (`aria-expanded:bg-ink/5[aria-expanded="true"]`).
  const bare = cls.replace(/^(?:[a-z-]+:|\[[^\]]*\]:)+/, '').replace(/\[(?:aria|data)-[^\]]*\]$/, '');
  const value = bare.replace(UTILITY_PREFIX, '');

  for (const [p, v] of Object.entries(decls)) {
    if (!COLOR_PROPS.has(p)) continue;
    if (/^(currentcolor|transparent|inherit)$/i.test(v)) continue;
    let name;
    const arb = value.match(/^\[#([0-9a-f]{3,8})\]$/i);
    if (arb) name = `hex${arb[1].toUpperCase()}`;
    else {
      const m = value.match(/^([a-z0-9-]+?)(?:\/(\d+|\[[\d.]+\]))?$/);
      if (!m) fail(`can't name the colour of ${cls}`);
      let pct = m[2];
      if (pct?.startsWith('[')) pct = String(Math.round(parseFloat(pct.slice(1, -1)) * 100));
      name = camel(m[1]) + (pct ?? '');
    }
    addColor(name, v, cls);
  }

  // Spacing steps, from calc(var(--spacing) * n), whatever the property.
  for (const v of Object.values(utilities.get(cls).decls)) void v;
  for (const [, v] of utilities.get(cls).decls) {
    for (const m of v.matchAll(/calc\(var\(--spacing\)\s*\*\s*(-?[\d.]+)\)/g)) {
      const n = Math.abs(parseFloat(m[1]));
      tokens.spacing[`s${step(n)}`] = { value: n * 4, source: cls };
    }
    // One step is written without the multiplication: `pt-1` is var(--spacing).
    if (/(?<!calc\()var\(--spacing\)(?!\s*\*)/.test(v)) {
      tokens.spacing.s1 ??= { value: 4, source: cls };
    }
  }
  // Arbitrary px lengths in the class name, e.g. grid-cols-[178px_364px].
  for (const m of cls.matchAll(/\[([^\]]+)\]/g)) {
    for (const px of m[1].matchAll(/(-?[\d.]+)px/g)) {
      const n = Math.abs(parseFloat(px[1]));
      if (/^(rounded|text|leading|shadow)/.test(bare)) continue;
      tokens.length[`px${step(n)}`] = { value: n, source: cls };
    }
  }

  if (decls['border-radius'] !== undefined && /^rounded/.test(bare)) {
    const r = length(decls['border-radius']);
    const key = bare === 'rounded' ? 'base' : bare.replace(/^rounded-(?:[trbl]{1,2}-)?/, '');
    const name = key.startsWith('[') ? `px${step(r)}` : camel(key);
    tokens.radius[name] = { value: r, source: cls };
  }
  for (const side of ['border-top-left-radius', 'border-bottom-left-radius']) {
    if (decls[side] !== undefined && /^rounded-[lr]-/.test(bare)) {
      tokens.radius[camel(bare.replace(/^rounded-[lr]-/, ''))] = { value: length(decls[side]), source: cls };
    }
  }

  if (decls['font-size'] !== undefined) {
    const size = length(decls['font-size']);
    const name = value.startsWith('[') ? `px${step(size)}` : camel(value);
    const lh = decls['line-height'];
    const lineHeight = lh === undefined ? null : length(`calc(${lh} * ${size})`) ?? length(lh);
    tokens.fontSize[name] = { value: size, lineHeight, source: cls };
  }
  if (decls['line-height'] !== undefined && /^leading-/.test(bare)) {
    const key = bare.replace(/^leading-/, '');
    const v = decls['line-height'];
    if (key.startsWith('[')) tokens.lineHeight[`px${step(length(v))}`] = { value: length(v), relative: false, source: cls };
    else if (/(px|rem)$/.test(v.trim())) tokens.lineHeight[camel(key)] = { value: length(v), relative: false, source: cls };
    else tokens.lineHeight[camel(key)] = { value: parseFloat(v), relative: true, source: cls };
  }
  if (decls['font-weight'] !== undefined) {
    tokens.weight[camel(bare.replace(/^font-/, ''))] = { value: Number(decls['font-weight']), source: cls };
  }
  if (decls['font-family'] !== undefined) {
    const families = splitTop(decls['font-family'], ',').map((f) => f.trim().replace(/^['"]|['"]$/g, ''));
    tokens.fontFamily[camel(bare.replace(/^font-/, ''))] = { value: families, source: cls };
  }
  if (decls['--tw-shadow'] !== undefined && /^shadow-/.test(bare)) {
    const name = SHADOW_NAMES[bare] ?? (bare.includes('[') ? fail(`name the shadow ${bare} in SHADOW_NAMES`) : camel(bare.replace(/^shadow-/, '')));
    tokens.shadow[name] = { layers: parseShadows(decls['--tw-shadow']), source: cls };
  }
  if (/^ring-\d+$/.test(bare)) {
    tokens.borderWidth[`ring${bare.slice(5)}`] = { value: Number(bare.slice(5)), source: cls };
  }
  if (bare !== 'sr-only' && (decls['border-width'] !== undefined || decls['border-top-width'] !== undefined || decls['border-left-width'] !== undefined)) {
    const w = length(decls['border-width'] ?? decls['border-top-width'] ?? decls['border-left-width']);
    tokens.borderWidth[`px${step(w)}`] = { value: w, source: cls };
  }
  if (decls['--tw-blur'] !== undefined || decls['backdrop-filter'] !== undefined) {
    const m = (decls['--tw-blur'] ?? decls['backdrop-filter']).match(/blur\(([^)]+)\)/);
    if (m) tokens.blur[bare === 'blur' ? 'base' : camel(bare.replace(/^(backdrop-)?blur-/, ''))] = { value: length(m[1]), source: cls };
  }
  if (decls.opacity !== undefined && /^opacity-/.test(bare)) {
    tokens.opacity[`o${bare.slice(8)}`] = { value: parseFloat(decls.opacity) / (decls.opacity.endsWith('%') ? 100 : 1), source: cls };
  }
  if (decls['--tw-mask-bottom-from-position'] !== undefined) {
    tokens.opacity.fadeFrom = { value: parseFloat(decls['--tw-mask-bottom-from-position']) / 100, source: cls };
  }
}

// The body's own type, from launcher.css.
for (const node of css.children) {
  if (node.type === 'rule' && /^body$/.test(node.prelude)) {
    for (const [p, v] of node.decls) {
      if (p === 'font-size') tokens.fontSize.body = { value: length(resolveVars(v, new Map())), lineHeight: null, source: 'body' };
    }
  }
}
// The line height everything inherits that sets none (the search field's
// 17 px text in a 25.5 px line box): Tailwind's preflight, on html.
{
  const find = (node) => {
    for (const child of node.children) {
      if (child.type === 'rule' && child.prelude.split(',').map((s) => s.trim()).includes('html')) {
        const lh = child.decls.find(([p]) => p === 'line-height');
        if (lh) return resolveVars(lh[1], new Map());
      }
      if (child.type === 'at') {
        const found = find(child);
        if (found) return found;
      }
    }
    return null;
  };
  const lh = find(css);
  if (lh === null || !Number.isFinite(parseFloat(lh))) throw new Error('No line height on html in the compiled CSS');
  tokens.lineHeight.base = { value: parseFloat(lh), relative: true, source: 'html (preflight)' };
}
// The launcher's own sans (Inter) replaces the app's (Noto Sans).
{
  const sans = resolveVars('var(--font-sans)', new Map());
  tokens.fontFamily.sans = {
    value: splitTop(sans, ',').map((f) => f.trim().replace(/^['"]|['"]$/g, '')),
    source: ':root --font-sans',
  };
}

// The panel's size, from shared/launcher/size.ts.
{
  const out = await esbuild.build({
    stdin: {
      contents:
        "export * from './reference/offlane-app/src/shared/launcher/size.ts';\n" +
        "export { INTERFACE_SCALE, INTERFACE_SIZES, SHOW_ON, displayFor } from 'offlane-core/shared/launcher/panel';\n",
      resolveDir: root,
      loader: 'ts',
    },
    bundle: true,
    format: 'esm',
    platform: 'node',
    write: false,
    plugins: [appCorePlugin],
  });
  const file = join(root, 'node_modules/.cache/gen-tokens-size.mjs');
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, out.outputFiles[0].text);
  const size = await import(pathToFileURL(file).href + `?${Date.now()}`);
  tokens.panel.width = { value: size.PANEL_WIDTH, source: 'size.ts PANEL_WIDTH' };
  tokens.panel.height = { value: size.PANEL_HEIGHT, source: 'size.ts PANEL_HEIGHT' };
  tokens.panel.maxShare = { value: size.PANEL_MAX_SHARE, source: 'size.ts PANEL_MAX_SHARE' };
  tokens.panel.slimHeight = { value: size.SLIM_HEIGHT, source: 'size.ts SLIM_HEIGHT' };
  for (const name of size.INTERFACE_SIZES) {
    tokens.panel[`scale${name[0].toUpperCase()}${name.slice(1)}`] = {
      value: size.INTERFACE_SCALE[name],
      source: `panel.ts INTERFACE_SCALE.${name}`,
    };
  }
  // The reference's own answers, for the placement rules' tests: the panel's
  // bounds on work areas at each size, slim and not, and the display chosen.
  const areas = [
    { x: 0, y: 25, width: 1512, height: 949 },
    { x: 0, y: 0, width: 1024, height: 600 },
    { x: -1920, y: 40, width: 1920, height: 1040 },
    { x: 1512, y: 0, width: 2561, height: 1415 },
  ];
  tokens.panel.bounds = {
    source: 'size.ts panelBounds, panelRadius',
    value: areas.flatMap((area) =>
      size.INTERFACE_SIZES.flatMap((name) =>
        [false, true].map((slim) => ({
          area,
          size: name,
          slim,
          bounds: size.panelBounds(area, name, slim),
          radius: size.panelRadius(name),
        })),
      ),
    ),
  };
  const displays = [
    { bounds: { x: 0, y: 0, width: 1512, height: 982 }, primary: true },
    { bounds: { x: 1512, y: -200, width: 2560, height: 1440 } },
  ];
  const facts = [
    { cursor: { x: 10, y: 10 }, frontWindow: null },
    { cursor: { x: 2000, y: 10 }, frontWindow: null },
    { cursor: { x: 10, y: 10 }, frontWindow: { x: 1400, y: 100, width: 800, height: 600 } },
    { cursor: { x: 2000, y: 10 }, frontWindow: { x: 100, y: 100, width: 800, height: 600 } },
    { cursor: { x: 2000, y: 10 }, frontWindow: { x: -900, y: 100, width: 800, height: 600 } },
    { cursor: { x: 700, y: 2000 }, frontWindow: null },
  ];
  tokens.panel.displays = {
    source: 'panel.ts displayFor',
    value: {
      displays,
      cases: size.SHOW_ON.flatMap((showOn) =>
        facts.map((fact) => ({ showOn, ...fact, index: displays.indexOf(size.displayFor(showOn, displays, fact)) })),
      ),
    },
  };
}

// The launcher's own design, whole: launcher.css's @theme block of
// --*-launcher-* tokens, as the source writes them (Tailwind keeps only the
// ones some class uses), and what Increase Contrast changes of them. The
// native launcher draws with these as they are; the *-css radii are the
// page's stand-ins for a continuous corner and are left out.
const launcher = {
  color: {},
  contrastColor: {},
  contrastShadow: {},
  text: {},
  leading: {},
  size: {},
  radius: {},
  shadow: {},
  blur: {},
  fontFamily: null,
  squircle: null,
};
{
  const source = parseCss(readFileSync(join(renderer, 'launcher/launcher.css'), 'utf8'));
  // Tailwind's own theme, for the palette colours the tokens name.
  const twTheme = new Map();
  const twSource = parseCss(readFileSync(join(root, 'node_modules/tailwindcss/theme.css'), 'utf8'));
  const collect = (node, into) => {
    for (const c of node.children) {
      if (c.type === 'at' && /^@theme\b/.test(c.prelude)) for (const [p, v] of c.decls) into.set(p, v);
      else if (c.type === 'at' && /^@layer\b/.test(c.prelude)) collect(c, into);
    }
  };
  collect(twSource, twTheme);
  const own = new Map();
  collect(source, own);
  if (own.size === 0) fail('launcher.css has no @theme block');
  const lookup = new Map([...twTheme, ...theme, ...own]);
  const resolve = (v) => {
    const saved = new Map(theme);
    theme.clear();
    for (const [k, x] of lookup) theme.set(k, x);
    const out = resolveVars(v, new Map());
    theme.clear();
    for (const [k, x] of saved) theme.set(k, x);
    return out;
  };
  const colorOf = (text, where) => {
    const c = parseColor(text) ?? fail(`not a colour: ${text} (${where})`);
    return { ...encode(c), css: text, source: where };
  };
  const len = (text, where) => length(text) ?? fail(`not a length: ${text} (${where})`);
  for (const [prop, raw] of own) {
    const m = prop.match(/^--(color|text|leading|spacing|radius|shadow|blur)-launcher-([\w-]+)$/);
    if (!m) continue;
    const [, kind, rawName] = m;
    const value = resolve(raw);
    const name = camel(rawName);
    if (kind === 'color') launcher.color[name] = colorOf(value, prop);
    else if (kind === 'text') launcher.text[name] = { value: len(value, prop), source: prop };
    else if (kind === 'leading') launcher.leading[name] = { value: len(value, prop), source: prop };
    else if (kind === 'spacing') launcher.size[name] = { value: len(value, prop), source: prop };
    else if (kind === 'radius') {
      if (rawName.endsWith('-css')) continue;
      launcher.radius[name] = { value: len(value, prop), source: prop };
    } else if (kind === 'shadow') launcher.shadow[name] = { layers: parseShadows(value), source: prop };
    else if (kind === 'blur') launcher.blur[name] = { value: len(value, prop), source: prop };
  }
  // Increase Contrast: the :root inside @media (prefers-contrast: more).
  for (const c of source.children) {
    if (c.type !== 'at' || !/prefers-contrast:\s*more/.test(c.prelude)) continue;
    for (const r of c.children) {
      if (!/^:root$/.test(r.prelude)) continue;
      for (const [prop, raw] of r.decls) {
        const sh = prop.match(/^--shadow-launcher-([\w-]+)$/);
        if (sh) {
          const name = camel(sh[1]);
          if (!launcher.shadow[name]) fail(`Increase Contrast changes ${prop}, which @theme lacks`);
          launcher.contrastShadow[name] = { layers: parseShadows(resolve(raw)), source: `${prop} (prefers-contrast: more)` };
          continue;
        }
        const m = prop.match(/^--color-launcher-([\w-]+)$/);
        if (!m) fail(`Increase Contrast changes ${prop}, which the generator doesn't take`);
        const name = camel(m[1]);
        if (!launcher.color[name]) fail(`Increase Contrast changes ${prop}, which @theme lacks`);
        launcher.contrastColor[name] = colorOf(resolve(raw), `${prop} (prefers-contrast: more)`);
      }
    }
  }
  if (Object.keys(launcher.contrastColor).length === 0) fail('launcher.css has no Increase Contrast colours');
  // The font: what launcher.css sets --font-sans to.
  const sans = resolve('var(--font-sans)');
  let sansHere = null;
  for (const c of source.children) {
    if (c.type === 'rule' && c.prelude === ':root') {
      for (const [p, v] of c.decls) if (p === '--font-sans') sansHere = resolve(v);
    }
  }
  launcher.fontFamily = {
    value: splitTop(sansHere ?? sans, ',').map((f) => f.trim().replace(/^['"]|['"]$/g, '')),
    source: 'launcher.css :root --font-sans',
  };
  // The squircle utility's exponent (CSS corner-shape), for the record.
  const sq = readFileSync(join(renderer, 'launcher/launcher.css'), 'utf8').match(/@utility squircle\s*\{[^}]*superellipse\(([\d.]+)\)/);
  if (!sq) fail('launcher.css has no squircle utility');
  launcher.squircle = { value: parseFloat(sq[1]), source: '@utility squircle (corner-shape: superellipse)' };
  for (const need of ['tint', 'ink', 'soft', 'faint', 'active', 'line', 'menu', 'field', 'focus']) {
    if (!launcher.color[need]) fail(`launcher.css lacks --color-launcher-${need}`);
  }
  for (const need of ['panel', 'row', 'pill', 'menu', 'keycap', 'field']) {
    if (!launcher.radius[need]) fail(`launcher.css lacks --radius-launcher-${need}`);
  }
}

// ---------------------------------------------------------------------------
// 5. Write.

const sortObj = (o) => Object.fromEntries(Object.entries(o).sort(([a], [b]) => a.localeCompare(b, 'en', { numeric: true })));
for (const k of Object.keys(tokens)) tokens[k] = sortObj(tokens[k]);

const json = {
  generatedBy: 'scripts/gen-tokens.mjs',
  tokens,
  launcher: Object.fromEntries(Object.entries(launcher).map(([k, v]) => [k, v && !('value' in v) ? sortObj(v) : v])),
  themeColors: sortObj(themeColors),
  classes: sortObj(Object.fromEntries(resolved)),
};
const jsonPath = join(root, 'Tests/LauncherKitTests/Fixtures/tokens.json');
mkdirSync(dirname(jsonPath), { recursive: true });
writeFileSync(jsonPath, JSON.stringify(json, null, 2) + '\n');

const rgba = (a) => `RGBA(${a.map(swiftNumber).join(', ')})`;
const color = (c) => `TokenColor(p3: ${rgba(c.p3)}, sRGB: ${rgba(c.srgb)}, isInSRGB: ${c.inSRGB})`;
const doc = (s) => `    /// \`${s.replace(/`/g, "'")}\``;
const lines = [swiftHeader('scripts/gen-tokens.mjs', 'reference/offlane-app (launcher.css, theme.css, size.ts)')];
lines.push('import Foundation', '', '/// The Electron launcher\'s design tokens, resolved from its Tailwind classes.', 'public enum Tokens {');

const section = (name, comment, entries) => {
  lines.push(`    /// ${comment}`, `    public enum ${name} {`);
  for (const e of entries) lines.push(...e.map((l) => `    ${l}`));
  lines.push('    }', '');
};

section('Color', 'Colours: Display P3 for drawing, sRGB (clipped) for comparing with screenshots.', [
  ...Object.entries(tokens.color).map(([k, c]) => [doc(`${c.source}: ${c.css}`), `    public static let ${swiftIdent(k)} = ${color(c)}`]),
  [
    '    /// Every colour above, by name.',
    '    public static let all: [String: TokenColor] = [',
    ...Object.keys(tokens.color).map((k) => `        ${JSON.stringify(k)}: ${swiftIdent(k)},`),
    '    ]',
  ],
]);
const numbers = (name, comment, obj, type = 'CGFloat') =>
  section(name, comment, Object.entries(obj).map(([k, v]) => [doc(v.source), `    public static let ${swiftIdent(k)}: ${type} = ${swiftNumber(v.value)}`]));
numbers('Spacing', 'Tailwind spacing steps (4 pt each) the launcher uses, named by step: s9_5 is 9.5 steps.', tokens.spacing);
numbers('Length', 'Arbitrary lengths in the launcher\'s classes, in points.', tokens.length);
numbers('Radius', 'Corner radii, in points. `full` is a capsule.', tokens.radius);
section('FontSize', 'Text sizes, in points, with the line height a class sets with it (nil when it sets none).',
  Object.entries(tokens.fontSize).map(([k, v]) => [doc(v.source), `    public static let ${swiftIdent(k)} = TokenFontSize(size: ${swiftNumber(v.value)}, lineHeight: ${v.lineHeight == null ? 'nil' : swiftNumber(v.lineHeight)})`]));
section('LineHeight', 'Line heights: relative ones multiply the font size; px ones are points.',
  Object.entries(tokens.lineHeight).map(([k, v]) => [doc(v.source), `    public static let ${swiftIdent(k)} = TokenLineHeight(value: ${swiftNumber(v.value)}, isRelative: ${v.relative})`]));
numbers('Weight', 'Font weights, as CSS numbers (500 is medium).', tokens.weight, 'Int');
numbers('BorderWidth', 'Border and ring widths, in points.', tokens.borderWidth);
numbers('Blur', 'Blur radii, in points (CSS blur() standard deviations).', tokens.blur);
numbers('Opacity', 'Opacities; fadeFrom is where the list\'s bottom fade starts, as a share of its height.', tokens.opacity, 'Double');
section('Shadow', 'Box shadows, outermost layer first, as CSS lists them.',
  Object.entries(tokens.shadow).map(([k, v]) => [
    doc(v.source),
    `    public static let ${swiftIdent(k)}: [ShadowLayer] = [`,
    ...v.layers.map((l) => `        ShadowLayer(x: ${swiftNumber(l.x)}, y: ${swiftNumber(l.y)}, blur: ${swiftNumber(l.blur)}, spread: ${swiftNumber(l.spread)}, isInset: ${l.inset}, color: ${color(l.color)}),`),
    '    ]',
  ]));
// How long things take to show (theme.css --animate-*), in seconds.
const motion = {};
for (const [name, value] of theme) {
  const m = name.match(/^--animate-([\w-]+)$/);
  const ms = value.match(/(\d+(?:\.\d+)?)ms/);
  if (m && ms) motion[camel(m[1])] = { value: Number(ms[1]) / 1000, source: `animate-${m[1]}: ${value}` };
}
numbers('Motion', 'How long each of the launcher\'s animations takes (theme.css --animate-*), in seconds; drawn without them under Reduce Motion.', motion, 'Double');
section('FontFamily', 'Font families, first choice first.',
  Object.entries(tokens.fontFamily).map(([k, v]) => [doc(v.source), `    public static let ${swiftIdent(k)}: [String] = [${v.value.map((f) => JSON.stringify(f)).join(', ')}]`]));
section('Panel', 'The panel\'s size: width and height in points, and the most of a display\'s work area it may take.',
  [
    [doc(tokens.panel.width.source), `    public static let width: CGFloat = ${swiftNumber(tokens.panel.width.value)}`],
    [doc(tokens.panel.height.source), `    public static let height: CGFloat = ${swiftNumber(tokens.panel.height.value)}`],
    [doc(tokens.panel.maxShare.source), `    public static let maxShare: Double = ${swiftNumber(tokens.panel.maxShare.value)}`],
    [doc(tokens.panel.slimHeight.source), `    public static let slimHeight: CGFloat = ${swiftNumber(tokens.panel.slimHeight.value)}`],
    [doc(tokens.panel.scaleSmall.source), `    public static let scaleSmall: Double = ${swiftNumber(tokens.panel.scaleSmall.value)}`],
    [doc(tokens.panel.scaleDefault.source), `    public static let scaleDefault: Double = ${swiftNumber(tokens.panel.scaleDefault.value)}`],
    [doc(tokens.panel.scaleLarge.source), `    public static let scaleLarge: Double = ${swiftNumber(tokens.panel.scaleLarge.value)}`],
  ]);
{
  const inner = [];
  const sub = (name, comment, entries) => {
    inner.push(`    /// ${comment}`, `    public enum ${name} {`);
    for (const e of entries) inner.push(...e.map((l) => `    ${l}`));
    inner.push('    }', '');
  };
  const colors = (obj) => [
    ...Object.entries(obj).map(([k, c]) => [doc(`${c.source}: ${c.css}`), `    public static let ${swiftIdent(k)} = ${color(c)}`]),
    [
      '    /// Every colour above, by name.',
      '    public static let all: [String: TokenColor] = [',
      ...Object.keys(obj).map((k) => `        ${JSON.stringify(k)}: ${swiftIdent(k)},`),
      '    ]',
    ],
  ];
  const nums = (obj) => Object.entries(obj).map(([k, v]) => [doc(v.source), `    public static let ${swiftIdent(k)}: CGFloat = ${swiftNumber(v.value)}`]);
  sub('Color', 'Its colours (white over the dark tint, in strengths).', colors(launcher.color));
  sub('IncreaseContrast', 'The colours Increase Contrast changes, by the same names.', colors(launcher.contrastColor));
  sub('Text', 'Text sizes, in points (Inter).', nums(launcher.text));
  sub('Leading', 'Line heights set on their own, in points.', nums(launcher.leading));
  sub('Size', 'Sizes of its parts, in points.', nums(launcher.size));
  sub('Radius', 'Corner radii, in points, each drawn as a continuous corner. `pill` is fully round.', nums(launcher.radius));
  sub('Blur', 'Blur radii, in points (CSS blur()).', nums(launcher.blur));
  sub('Shadow', 'Box shadows, outermost layer first, as CSS lists them.',
    Object.entries(launcher.shadow).map(([k, v]) => [
      doc(v.source),
      `    public static let ${swiftIdent(k)}: [ShadowLayer] = [`,
      ...v.layers.map((l) => `        ShadowLayer(x: ${swiftNumber(l.x)}, y: ${swiftNumber(l.y)}, blur: ${swiftNumber(l.blur)}, spread: ${swiftNumber(l.spread)}, isInset: ${l.inset}, color: ${color(l.color)}),`),
      '    ]',
    ]));
  sub('IncreaseContrastShadow', 'The shadows Increase Contrast changes, by the same names.',
    Object.entries(launcher.contrastShadow).map(([k, v]) => [
      doc(v.source),
      `    public static let ${swiftIdent(k)}: [ShadowLayer] = [`,
      ...v.layers.map((l) => `        ShadowLayer(x: ${swiftNumber(l.x)}, y: ${swiftNumber(l.y)}, blur: ${swiftNumber(l.blur)}, spread: ${swiftNumber(l.spread)}, isInset: ${l.inset}, color: ${color(l.color)}),`),
      '    ]',
    ]));
  inner.push(
    `    ${doc(launcher.fontFamily.source).trim()}`,
    `    public static let fontFamily: [String] = [${launcher.fontFamily.value.map((f) => JSON.stringify(f)).join(', ')}]`,
    `    ${doc(launcher.squircle.source).trim()}`,
    `    public static let squircleExponent: Double = ${swiftNumber(launcher.squircle.value)}`,
  );
  lines.push(
    '    /// The launcher\'s own design (launcher.css\'s @theme --*-launcher-* tokens): every colour,',
    '    /// size, radius, shadow and material its parts use.',
    '    public enum Launcher {',
    ...inner.map((l) => (l ? `    ${l}` : l)),
    '    }',
  );
}
lines.push('}', '');
const swiftPath = join(root, 'Sources/LauncherKit/Design/Tokens.swift');
mkdirSync(dirname(swiftPath), { recursive: true });
writeFileSync(swiftPath, lines.join('\n'));

const count = (k) => Object.keys(tokens[k]).length;
console.log(
  `tokens: ${count('color')} colours, ${count('spacing')} spacing steps, ${count('length')} lengths, ${count('radius')} radii, ` +
    `${count('fontSize')} sizes, ${count('shadow')} shadows, ${resolved.size} classes`,
);
