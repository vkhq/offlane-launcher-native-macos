#!/usr/bin/env node
// Captures the reference: the real launcher page (built by build.mjs) in each
// fixture's state, at 750×475 @2x over a flat #1e1e1e backdrop that stands in
// for the panel's material. For each fixture in fixtures/ it writes
//   <out>/<name>.png         the panel
//   <out>/<name>.menu.png    a dropdown's menu window, when one is open
//   <out>/<name>.json        geometry: named probes and every element drawn,
//                            with its rect, font, colour, border, radius and
//                            opacity; for the launcher page, `shown`: what
//                            the list was given (the items the core will
//                            send), the selection, notes and scroll
//   <out>/text-widths.json   fixtures/text-widths.json's strings, measured in
//                            the page's font, for the native font to match
// Run: node reference/harness/capture-reference.mjs [--out dir] [names…]
// (default out: reference/shots). Chromium comes from Playwright.
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { chromium } from 'playwright';

import { build } from './build.mjs';
import { MENU_PROBES, PROBES, geometry } from './probes.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '../..');
const fixturesDir = join(root, 'fixtures');

/** The panel's size (plan Appendix A), and the backdrop under its tint. */
const PANEL = { width: 750, height: 475 };
const BACKDROP = { r: 30, g: 30, b: 30, a: 1 };
/** The screen a menu's window measures its room on: a 14-inch MacBook's
 *  default, with the panel where Appendix A puts it (22% down). */
const SCREEN = { width: 1512, height: 982 };
/** Every fixture is seen at this moment: frecency and clocks depend on it. */
const NOW = new Date('2026-12-03T10:00:00Z');

const args = process.argv.slice(2);
let out = join(root, 'reference/shots');
const only = [];
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--out') out = args[++i];
  else only.push(args[i]);
}

/** A fixture over fixtures/common.json (shared apps, files and the rest),
 *  unless it says `"common": false`. */
function loadFixture(name) {
  const own = JSON.parse(readFileSync(join(fixturesDir, `${name}.json`), 'utf8'));
  if (own.common === false) return own;
  const common = JSON.parse(readFileSync(join(fixturesDir, 'common.json'), 'utf8'));
  return {
    ...common,
    ...own,
    state: { ...common.state, ...own.state },
    run: { ...common.run, ...own.run },
  };
}

const names = readdirSync(fixturesDir)
  .filter((file) => /^\d\d-.*\.json$/.test(file))
  .map((file) => file.replace(/\.json$/, ''))
  .filter((name) => only.length === 0 || only.some((want) => name.startsWith(want)))
  .sort();

/**
 * Decision D4: every word as the reference has it, except words that name a
 * feature the native launcher leaves out (tools, plan 2.4). Made in the DOM
 * before the shot, so the layout reflows as the native one should. The
 * search's placeholder is the reference's own: dropping a file works in both.
 */
function applyD4() {
  // Settings › Launcher: the rows for tools and for what the native launcher
  // leaves out (plan 2.4), and the Finder section, which is only Use Finder
  // Selection.
  const LEFT_OUT_ROWS = ['Notify When Done', 'Return on a File', 'Save Results', 'Just Now'];
  for (const label of document.querySelectorAll('#settings-pane p.font-medium')) {
    if (!LEFT_OUT_ROWS.includes(label.textContent ?? '')) continue;
    let row = label;
    while (row.parentElement && !row.parentElement.className.includes('[&>*+*]:border-t')) {
      row = row.parentElement;
    }
    row.remove();
  }
  for (const heading of document.querySelectorAll('#settings-pane section > header > h2')) {
    if (heading.textContent === 'Finder') heading.closest('section')?.remove();
  }
  // "Hold ⇥" on a file's row in the footer: holding files is a tool feature.
  for (const span of document.querySelectorAll('span')) {
    if (span.textContent === 'Hold' && span.nextElementSibling?.textContent === '⇥') {
      span.nextElementSibling.remove();
      span.remove();
    }
  }
}

/**
 * What the launcher page shows, as the native views are given it: the
 * text typed, the sections the list draws (the items the core will send),
 * the selected row, whether ⌘ shows the numbers, the aliases of the rows
 * shown, the notes under the list and how far it is scrolled. Runs in the
 * page.
 */
function shown() {
  const list = window.__list ?? { sections: [], selected: 0, numbers: false, aliases: {} };
  const ids = new Set(list.sections.flatMap((s) => s.items.map((item) => item.id)));
  const scroller = document.querySelector('div.overflow-y-auto');
  return {
    query: document.querySelector('input[aria-label="Search Offlane"]')?.value ?? '',
    sections: list.sections,
    selected: list.selected,
    numbers: list.numbers,
    aliases: Object.fromEntries(Object.entries(list.aliases).filter(([id]) => ids.has(id))),
    notes: [...(scroller?.querySelectorAll(':scope > p') ?? [])].map((p) => ({
      text: p.textContent ?? '',
      // A note from a search under the rows, or the centred words for none.
      kind: p.classList.contains('text-center') ? 'empty' : 'note',
    })),
    scrollTop: scroller?.scrollTop ?? 0,
    footer: footer(),
    actions: actions(),
    ...access(),
  };

  /** The view that asks for access to files, when the page draws it (as
   *  main sent it), and the button the keys are on, if any. */
  function access() {
    const section = scroller?.querySelector(':scope > section[aria-labelledby]');
    if (!section) return {};
    const buttons = [...section.querySelectorAll('button')];
    const focus = buttons.indexOf(document.activeElement);
    return { access: window.__accessView?.() ?? null, ...(focus >= 0 && { accessFocus: focus }) };
  }

  /** The footer: what is said at the left, and in the pill at the right
   *  each label with the keys after it ("Open Application" ↵, "Reveal in
   *  Finder" ⌘↵, "Actions" ⌘K). */
  function footer() {
    const said = document.querySelector('span[role=status] > span')?.textContent ?? null;
    const pill = document.querySelector('div.absolute.bottom-0 > div.rounded-launcher-pill-css');
    if (!said && !pill) return null;
    const entries = [];
    for (const child of pill?.children ?? []) {
      if (child.tagName === 'KBD') entries.at(-1)?.keys.push(child.textContent ?? '');
      else entries.push({ label: child.textContent ?? '', keys: [] });
    }
    return { said, entries };
  }

  /** The ⌘K panel, if open: the item's name, what is typed in its field,
   *  the actions as the panel lists them for that (in their groups, each
   *  group's heading), which is selected and which awaits a second ↵. */
  function actions() {
    const given = window.__actions;
    const menu = document.querySelector('[role=menu][aria-label^="Actions for"]');
    const panel = menu?.parentElement;
    if (!given || !menu || !panel) return null;
    const input = panel.querySelector('input');
    const filter = input?.value ?? '';
    const { sections, more } = window.__panelList(given.actions, filter);
    // The field names the selected row (aria-activedescendant).
    const active = input?.getAttribute('aria-activedescendant') ?? '';
    return {
      title: given.title,
      filter,
      sections: sections.map((section) => ({
        heading: (section.group && window.__groupHeadings[section.group]) || null,
        actions: section.actions.map(action),
      })),
      more,
      // A row's own menu open beside the panel: the row that holds it.
      selected: active.startsWith('launcher-subaction-')
        ? Math.max(0, [...menu.querySelectorAll('[role=menuitem]:not([aria-disabled])')].findIndex(
            (row) => row.getAttribute('aria-expanded') === 'true'))
        : Number(active.match(/(\d+)$/)?.[1] ?? 0),
      confirming: given.confirming ?? null,
      scrollTop: menu.scrollTop ?? 0,
    };
  }

  /** An action as the native menu is given it: what it shows, what it is
   *  run with, and the actions in a menu of its own. */
  function action({ id, title, shortcut, destructive, toolId, choice, index, submenu }) {
    return {
      id,
      title,
      ...(shortcut ? { shortcut } : {}),
      ...(destructive ? { destructive } : {}),
      ...(toolId ? { toolId } : {}),
      ...(choice ? { choice } : {}),
      ...(index !== undefined ? { index } : {}),
      ...(submenu ? { submenu: submenu.map(action) } : {}),
    };
  }
}

async function settle(page) {
  await page.evaluate(() => document.fonts.ready);
  // Two frames: what React last rendered is drawn.
  await page.evaluate(
    () => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))),
  );
}

async function step(page, s) {
  if (s.type !== undefined) await page.keyboard.type(s.type, { delay: 15 });
  else if (s.press) await page.keyboard.press(s.press);
  else if (s.down) await page.keyboard.down(s.down);
  else if (s.up) await page.keyboard.up(s.up);
  else if (s.wait) await page.waitForTimeout(s.wait);
  else if (s.click) await page.click(s.click);
  else if (s.scroll) {
    await page.evaluate(({ selector, top }) => {
      const box = document.querySelector(selector);
      if (box) box.scrollTop = top;
    }, s.scroll);
  } else if (s.scrollTo) {
    await page.evaluate((text) => {
      const heading = [...document.querySelectorAll('h2, h3, p, span')].find(
        (el) => el.textContent?.trim() === text,
      );
      heading?.scrollIntoView({ block: 'start' });
    }, s.scrollTo);
  } else throw new Error(`unknown step ${JSON.stringify(s)}`);
  // Main answers on the next turn of the loop; let that land.
  await page.waitForTimeout(s.settle ?? 60);
}

async function capture(browser, name, build) {
  const fixture = loadFixture(name);
  const pageName = fixture.page ?? 'launcher';
  const viewport = { ...PANEL, ...fixture.viewport };
  // The overlays and the tray fade in; shoot them as they end up, not part way.
  const still = pageName === 'overlay' || pageName === 'edgeTray';
  const context = await browser.newContext({
    viewport,
    screen: SCREEN,
    deviceScaleFactor: 2,
    ...(still ? { reducedMotion: 'reduce' } : {}),
  });
  const page = await context.newPage();
  const problems = [];
  page.on('pageerror', (error) => problems.push(`page error: ${error.message}`));
  page.on('console', (message) => {
    if (message.type() === 'error') problems.push(`console: ${message.text()}`);
  });
  await page.clock.setFixedTime(NOW);
  await page.addInitScript((f) => {
    window.__fixture = f;
    // Where a menu's window asks to be, for the capture to size it so.
    const open = window.open.bind(window);
    window.open = (url, target, features) => {
      window.__menuFeatures = features;
      return open(url, target, features);
    };
  }, fixture);
  const backdrop = async (p) =>
    (await context.newCDPSession(p)).send('Emulation.setDefaultBackgroundColorOverride', {
      color: BACKDROP,
    });
  await backdrop(page);
  let menu = null;
  context.on('page', (popup) => {
    menu = popup;
  });

  const url = pathToFileURL(join(build, `${pageName}.html`));
  if (fixture.sheet) url.hash = fixture.sheet;
  await page.goto(url.href);
  if (pageName === 'launcher') {
    await page.waitForFunction(() => window.__harness.calls.some((c) => c.name === 'search'));
    await page.evaluate(() => window.__harness.show());
    await page.waitForTimeout(80);
  } else if (pageName === 'settings') {
    await page.waitForSelector('#settings-pane > *');
  } else {
    await page.waitForSelector('[data-cell], [data-sheet]', { state: 'attached' });
  }
  for (const s of fixture.steps ?? []) await step(page, s);
  await page.evaluate(applyD4);
  await settle(page);

  const result = {
    name,
    title: fixture.title,
    page: pageName,
    viewport,
    scale: 2,
    backdrop: '#1e1e1e',
    probes: await page.evaluate(geometry, PROBES),
  };
  if (pageName === 'launcher') result.shown = await page.evaluate(shown);
  await page.screenshot({ path: join(out, `${name}.png`) });

  if (menu) {
    await menu.waitForLoadState();
    const features = await page.evaluate(() => window.__menuFeatures ?? '');
    const asked = Object.fromEntries(
      features.split(',').map((pair) => pair.split('=').map((v) => v.trim())),
    );
    const heights = await page.evaluate(() =>
      window.__harness.calls.filter((c) => c.name === 'menuHeight').map((c) => c.args[0]),
    );
    const size = {
      width: Number(asked.width),
      height: heights.at(-1) ?? Number(asked.height),
    };
    await backdrop(menu);
    await menu.setViewportSize(size);
    await settle(menu);
    result.menu = {
      at: { x: Number(asked.left), y: Number(asked.top) },
      size,
      probes: await menu.evaluate(geometry, MENU_PROBES),
    };
    await menu.screenshot({ path: join(out, `${name}.menu.png`) });
  }
  result.problems = problems;
  writeFileSync(join(out, `${name}.json`), `${JSON.stringify(result, null, 1)}\n`);
  await context.close();
  return problems;
}

/**
 * How wide Chromium sets each string of fixtures/text-widths.json in the
 * launcher's font (the page's own fonts.css), as layout measures it.
 */
async function measureText(browser, build) {
  const fixture = JSON.parse(readFileSync(join(fixturesDir, 'text-widths.json'), 'utf8'));
  writeFileSync(
    join(build, 'text-widths.html'),
    '<!doctype html><html lang="en"><head><meta charset="utf-8" />' +
      '<link rel="stylesheet" href="fonts.css" /><link rel="stylesheet" href="launcher.css" />' +
      '</head><body></body></html>',
  );
  const context = await browser.newContext({ viewport: PANEL, deviceScaleFactor: 2 });
  const page = await context.newPage();
  await page.goto(pathToFileURL(join(build, 'text-widths.html')).href);
  const strings = await page.evaluate(async ({ family, strings }) => {
    const measured = [];
    for (const s of strings) {
      await document.fonts.load(`${s.weight} ${s.size}px "${family}"`, s.text);
      const span = document.createElement('span');
      span.textContent = s.text;
      span.style.cssText = `font-family: "${family}"; font-size: ${s.size}px; font-weight: ${s.weight}; white-space: pre;`;
      document.body.append(span);
      measured.push({ ...s, width: span.getBoundingClientRect().width });
      span.remove();
    }
    return measured;
  }, fixture);
  const result = { title: fixture.title, family: fixture.family, browser: browser.version(), strings };
  writeFileSync(join(out, 'text-widths.json'), `${JSON.stringify(result, null, 1)}\n`);
  await context.close();
}

mkdirSync(out, { recursive: true });
const built = await build();
const browser = await chromium.launch();
let failed = 0;
if (only.length === 0 || only.includes('text-widths')) {
  await measureText(browser, built);
  console.log('✓ text-widths');
}
for (const name of names) {
  const problems = await capture(browser, name, built);
  console.log(`${problems.length ? '!' : '✓'} ${name}${problems.length ? `\n    ${problems.join('\n    ')}` : ''}`);
  if (problems.some((p) => p.startsWith('page error'))) failed += 1;
}
await browser.close();
console.log(`${names.length} states → ${out}`);
if (failed) process.exit(1);
