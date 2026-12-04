#!/usr/bin/env node
// Generates the panel's design tokens from the owner's design
// (design/launcher-spec.md, as numbers in design/launcher-tokens.json):
//   Sources/LauncherKit/Design/Design.swift  colours (Display P3 and sRGB),
//                                            sizes, fonts, shadows, gradients
// Run: npm run gen:tokens (after changing design/launcher-tokens.json).
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { encode, parseColor } from './lib/color.mjs';
import { swiftHeader, swiftIdent, swiftNumber } from './lib/swift.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const source = JSON.parse(readFileSync(join(root, 'design/launcher-tokens.json'), 'utf8'));

const spec = readFileSync(join(root, 'design/launcher-spec.md'), 'utf8');

function fail(message) {
  console.error(`gen-design: ${message}`);
  process.exit(1);
}

function color({ hex, alpha = 1 }, where) {
  if (!/^#[0-9a-fA-F]{6}$/.test(hex ?? '')) fail(`${where}: not a #rrggbb colour: ${hex}`);
  if (!(alpha >= 0 && alpha <= 1)) fail(`${where}: alpha out of range: ${alpha}`);
  const parsed = parseColor(hex.toLowerCase());
  const c = encode({ lin: parsed.lin, alpha });
  const rgba = (a) => `RGBA(${a.map(swiftNumber).join(', ')})`;
  return `TokenColor(p3: ${rgba(c.p3)}, sRGB: ${rgba(c.srgb)}, isInSRGB: ${c.inSRGB})`;
}

// What is transcribed from the spec must be in it: each colour's hex (and
// alpha) and each number, somewhere in launcher-spec.md.
const ours = (entry) => entry.spec?.startsWith('ours:');
const said = (text) => spec.toLowerCase().includes(String(text).toLowerCase());
function check(where, entry, values) {
  if (ours(entry)) return;
  for (const v of values) if (!said(v)) fail(`${where}: ${v} is not in design/launcher-spec.md`);
}
for (const [k, v] of Object.entries(source.colors ?? {})) check(k, v, [v.alpha !== undefined && v.alpha !== 1 ? `${v.hex}@${String(v.alpha).replace(/^0(?=\.)/, '0')}` : v.hex]);
for (const [k, v] of Object.entries(source.sizes ?? {})) check(k, v, [v.value]);
for (const [k, v] of Object.entries(source.fonts ?? {})) check(k, v, [`**${v.size}**`, v.lineHeight, v.weight]);
for (const [k, v] of Object.entries(source.shadows ?? {})) check(k, v, [`y ${v.y}`, `blur ${v.blur}`]);

const doc = (entry, extra = '') => {
  if (!entry.spec) fail(`an entry without \`spec\`: ${JSON.stringify(entry)}`);
  return `        /// ${entry.spec}${extra}`;
};
const lines = [swiftHeader('scripts/gen-design.mjs', 'design/launcher-tokens.json (design/launcher-spec.md)')];
lines.push(
  'import Foundation',
  '',
  "/// The owner's design for the panel (design/launcher-spec.md): colours,",
  '/// sizes in points, SF Pro sizes and weights, shadows and the bottom fade.',
  '/// Entries the spec does not give are marked "ours".',
  'public enum Design {',
);
const section = (name, comment, body) => {
  lines.push(`    /// ${comment}`, `    public enum ${name} {`, ...body, '    }', '');
};

const colors = source.colors ?? {};
section('Color', 'Colours, sRGB hex as the spec gives them.', [
  ...Object.entries(colors).flatMap(([k, v]) => [
    doc(v, `: \`${v.hex}${v.alpha !== undefined && v.alpha !== 1 ? `@${v.alpha}` : ''}\``),
    `        public static let ${swiftIdent(k)} = ${color(v, k)}`,
  ]),
]);
section('Size', 'Sizes, in points.', [
  ...Object.entries(source.sizes ?? {}).flatMap(([k, v]) => {
    if (typeof v.value !== 'number') fail(`size ${k}: no value`);
    return [doc(v), `        public static let ${swiftIdent(k)}: CGFloat = ${swiftNumber(v.value)}`];
  }),
]);
section('Font', 'Text in SF Pro (the system font): size and line height in points, weight as a number (400 regular, 510 between regular and semibold, 590 semibold).', [
  ...Object.entries(source.fonts ?? {}).flatMap(([k, v]) => [
    doc(v),
    `        public static let ${swiftIdent(k)} = DesignFont(size: ${swiftNumber(v.size)}, lineHeight: ${swiftNumber(v.lineHeight)}, weight: ${swiftNumber(v.weight)})`,
  ]),
]);
section('Shadow', "Drop shadows, as the design tool gives them (its blur is CSS's: twice the Gaussian's deviation).", [
  ...Object.entries(source.shadows ?? {}).flatMap(([k, v]) => {
    const c = colors[v.color];
    if (!c) fail(`shadow ${k}: no colour ${v.color}`);
    return [
      doc(v),
      `        public static let ${swiftIdent(k)} = ShadowLayer(x: ${swiftNumber(v.x)}, y: ${swiftNumber(v.y)}, blur: ${swiftNumber(v.blur)}, spread: ${swiftNumber(v.spread)}, isInset: false, color: ${color(c, k)})`,
    ];
  }),
]);
section('Gradient', 'Gradients, as stops top to bottom.', [
  ...Object.entries(source.gradients ?? {}).flatMap(([k, v]) => [
    doc(v),
    `        public static let ${swiftIdent(k)}: [DesignStop] = [`,
    ...v.stops.map((s, i) => `            DesignStop(location: ${swiftNumber(s.location)}, color: ${color(s, `${k}[${i}]`)}),`),
    '        ]',
  ]),
]);
lines.pop();
lines.push('}', '');
writeFileSync(join(root, 'Sources/LauncherKit/Design/Design.swift'), lines.join('\n'));
console.log(
  `design: ${Object.keys(colors).length} colours, ${Object.keys(source.sizes ?? {}).length} sizes, ` +
    `${Object.keys(source.fonts ?? {}).length} fonts`,
);
