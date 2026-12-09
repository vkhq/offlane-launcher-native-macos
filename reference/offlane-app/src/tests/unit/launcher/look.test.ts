// The launcher's look is one set of tokens, in launcher.css, that the native
// launcher is drawn from too. Every part takes its values from there, and
// every corner is a continuous one drawn at its token's size.
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, test } from 'node:test';

const launcherDir = path.join(
  import.meta.dirname,
  '../../../renderer/launcher',
);
const css = readFileSync(path.join(launcherDir, 'launcher.css'), 'utf8');

/** Every token launcher.css sets, by name, as written. */
const tokens = new Map(
  [...css.matchAll(/^\s*(--[a-z0-9-]+):\s*([^;]+);/gm)].map(
    ([, name, value]) => [
      name,
      value
        .replace(/\s+/g, ' ')
        .replace(/\(\s/g, '(')
        .replace(/\s\)/g, ')')
        .trim(),
    ],
  ),
);

/** The launcher's parts, and the class names in each. */
const parts = readdirSync(launcherDir, { recursive: true, encoding: 'utf8' })
  .filter((file) => file.endsWith('.tsx'))
  .map((file) => {
    const text = readFileSync(path.join(launcherDir, file), 'utf8');
    // The strings and templates that hold class names.
    const strings = [...text.matchAll(/(["'`])((?:(?!\1)[^\\]|\\.)*)\1/g)]
      .map(([, , body]) => body)
      .filter((body) => /\b(?:flex|rounded|text-|bg-|h-|size-)/.test(body));
    return { file, strings };
  });

/** Its pictures' tiles keep their own colours: they are artwork, drawn the
 *  same from row art in both launchers. */
const ART = 'RowIcon.tsx';

describe('the launcher’s tokens', () => {
  test('have the radii measured on the native launcher', () => {
    assert.equal(tokens.get('--radius-launcher-panel'), '26.5px');
    assert.equal(tokens.get('--radius-launcher-row'), '11px');
    assert.equal(tokens.get('--radius-launcher-pill'), '9999px');
  });

  test('draw each radius at 1.4 times its size, once, for the page', () => {
    const radii = [...tokens.keys()].filter(
      (name) => name.startsWith('--radius-launcher-') && !name.endsWith('-css'),
    );
    assert.ok(radii.length >= 10);
    for (const name of radii) {
      assert.equal(
        tokens.get(`${name}-css`),
        `calc(var(${name}) * 1.4)`,
        `${name} has its CSS radius`,
      );
    }
  });

  test('have a squircle utility of the continuous corner', () => {
    assert.match(
      css,
      /@utility squircle \{\s*corner-shape: superellipse\(1\.585\);\s*\}/,
    );
  });

  test('follow Increase Contrast and Reduce Motion', () => {
    const contrast = css.slice(css.indexOf('@media (prefers-contrast: more)'));
    assert.ok(contrast.length < css.length);
    for (const name of ['soft', 'faint', 'line', 'focus']) {
      assert.match(contrast, new RegExp(`--color-launcher-${name}:`));
    }
    assert.match(css, /@media \(prefers-reduced-motion: reduce\)/);
  });
});

describe('the launcher’s parts', () => {
  test('round every corner with a token, as a squircle', () => {
    let corners = 0;
    for (const { file, strings } of parts) {
      for (const classes of strings) {
        const rounded = classes.match(/(?<![\w-])rounded(?:-[\w.[\]-]+)?/g);
        if (!rounded) continue;
        for (const name of rounded) {
          corners += 1;
          const token = name.match(
            /^rounded(?:-[tblr]{1,2})?-(launcher-[a-z-]+-css)$/,
          );
          assert.ok(token, `${file}: ${name} is a launcher radius`);
          assert.ok(tokens.has(`--radius-${token[1]}`), `${file}: ${name}`);
        }
        assert.match(classes, /\bsquircle\b/, `${file}: ${classes}`);
      }
    }
    assert.ok(corners > 30);
  });

  test('use no sizes or colours of their own', () => {
    for (const { file, strings } of parts) {
      for (const classes of strings) {
        assert.doesNotMatch(
          classes,
          /(?<![\w-])[a-z-]+-\[\d[\d.]*px\]/,
          `${file}: ${classes}`,
        );
        assert.doesNotMatch(
          classes,
          /\b(?:shadow|leading|text)-\[/,
          `${file}: ${classes}`,
        );
        if (file === ART) continue;
        assert.doesNotMatch(
          classes,
          /\b(?:text|bg|border|ring|caret|accent|outline)-(?:white|black|(?:red|emerald|purple|indigo|green|blue)-\d+)\b/,
          `${file}: ${classes}`,
        );
      }
    }
  });

  test('name only tokens that are there', () => {
    // A class Tailwind doesn't know is dropped without a word, so a
    // mistyped token would quietly lose its look.
    const namespaces: [RegExp, string[]][] = [
      [/^rounded(?:-[tblr]{1,2})?-/, ['radius']],
      [/^text-/, ['text', 'color']],
      [
        /^(?:bg|border(?:-[tblr])?|ring|outline|caret|accent|decoration|fill)-/,
        ['color'],
      ],
      [
        /^(?:h|w|size|min-h|max-h|min-w|max-w|bottom|top|left|right|gap(?:-[xy])?|p[xytblr]?)-/,
        ['spacing'],
      ],
      [/^shadow-/, ['shadow']],
      [/^backdrop-blur-/, ['blur']],
      [/^leading-/, ['leading']],
    ];
    let named = 0;
    for (const { file, strings } of parts) {
      for (const classes of strings) {
        for (const word of classes.split(/[\s${}"'`<>=?]+/)) {
          // A value written out, such as the form's columns, by its tokens.
          const used = [...word.matchAll(/var\((--[a-z0-9-]+)\)/g)];
          if (used.length > 0) {
            for (const [, token] of used) {
              assert.ok(tokens.has(token), `${file}: ${token}`);
            }
            named += 1;
            continue;
          }
          const utility = word
            .split(':')
            .at(-1)!
            .replace(/\/\d+$/, '');
          const at = utility.indexOf('launcher-');
          if (at <= 0) continue;
          const name = utility.slice(at);
          const kinds = namespaces.find(([prefix]) => prefix.test(utility));
          assert.ok(kinds, `${file}: ${word}`);
          assert.ok(
            kinds[1].some((kind) => tokens.has(`--${kind}-${name}`)),
            `${file}: ${word} names a token`,
          );
          named += 1;
        }
      }
    }
    assert.ok(named > 100);
  });
});
