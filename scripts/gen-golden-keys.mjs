#!/usr/bin/env node
// What each key does in the launcher, from the reference's own rules
// (reference/offlane-app at APP_PIN), for the native launcher's
// presentation state to match step for step:
//   Tests/LauncherKitTests/Fixtures/golden/keys.json
//     - constants: the rules' times and counts;
//     - escape, tab: escapeStep and tabStep over their inputs (tools off);
//     - recall: recallStep and startsRecall over lists and places;
//     - rowShortcut, rowOfKey;
//     - sequences: scripted key sequences (and seeded random ones) played
//       through the page's key handling, with what is shown after each step
//       and what each step asks of the core.
//
// The rules are the reference's own files, bundled as they are: escape.ts,
// commandHold.ts, confirm.ts, undo.ts, pastSearches.ts, finished.ts,
// commands.ts and the page's keys.ts. What strings them together is
// LauncherApp.tsx's field `onKeyDown`, `onChange`, the ⌘-hold listeners, the
// confirm timer and `onWillHide`, transcribed below in its order, with the
// tool cases (held files, a tool picked first, job cards) left out as the
// native launcher leaves them out. Two places differ on purpose, both the
// core's to decide now: ⌘↵ asks the core for the row's secondary action
// (the page looked it up with secondaryOf, recorded as `secondaryRef`), and
// rows are the core's as given (no ranking or merging here).
// Run: npm run gen:keys (after scripts/update-reference.sh).
import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import * as esbuild from 'esbuild';

import { appCorePlugin, appModule } from './appCore.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const src = join(root, 'reference/offlane-app/src');
const outFile = join(root, 'Tests/LauncherKitTests/Fixtures/golden/keys.json');

const work = join(tmpdir(), `offlane-keys-${process.pid}`);
mkdirSync(work, { recursive: true });
const entry = join(work, 'entry.ts');
const from = (path) => JSON.stringify(appModule(path));
writeFileSync(
  entry,
  [
    `export { escapeStep, tabStep } from ${from('shared/launcher/escape')};`,
    `export { CommandHold, COMMAND_HOLD_MS, rowOfKey, rowShortcut } from ${from('shared/launcher/commandHold')};`,
    `export { confirmTime, setConfirmTime, CONFIRM_MS, CONFIRM_TIMES } from ${from('shared/launcher/confirm')};`,
    `export { UNDO_KEY_MS } from ${from('shared/launcher/undo')};`,
    `export { recallStep, startsRecall } from ${from('shared/launcher/pastSearches')};`,
    `export { firstSelected } from ${from('shared/launcher/finished')};`,
    `export { secondaryOf } from ${from('shared/launcher/commands')};`,
    `export { keyStep } from ${from('renderer/launcher/keys')};`,
  ].join('\n'),
);
const bundle = join(work, 'rules.mjs');
await esbuild.build({
  entryPoints: [entry],
  bundle: true,
  platform: 'node',
  format: 'esm',
  outfile: bundle,
  plugins: [appCorePlugin],
  logLevel: 'error',
});
const rules = await import(pathToFileURL(bundle).href);
rmSync(work, { recursive: true, force: true });

const {
  escapeStep,
  tabStep,
  CommandHold,
  COMMAND_HOLD_MS,
  rowOfKey,
  rowShortcut,
  confirmTime,
  setConfirmTime,
  CONFIRM_MS,
  CONFIRM_TIMES,
  UNDO_KEY_MS,
  recallStep,
  startsRecall,
  firstSelected,
  secondaryOf,
  keyStep,
} = rules;

// ---------------------------------------------------------------- the rows

const ROWS = {
  safari: { id: 'app:/Applications/Safari.app', source: 'app', actions: ['open', 'reveal', 'copy-path'] },
  slack: { id: 'app:/Applications/Slack.app', source: 'app', actions: ['open', 'reveal'] },
  report: { id: 'file:/Users/a/report.pdf', source: 'file', actions: ['open', 'reveal', 'copy-file'] },
  notes: { id: 'file:/Users/a/notes.txt', source: 'file', actions: ['open', 'reveal'] },
  search: { id: 'quicklink:google', source: 'quicklink', actions: ['open', 'fill'] },
  trash: { id: 'command:empty-trash', source: 'command', actions: ['run'] },
  sleep: { id: 'command:sleep', source: 'command', actions: ['run'] },
  bare: { id: 'context:front', source: 'context', actions: [] },
};
const rowsOf = (names) => names.map((name) => ROWS[name]);

// ------------------------------------------- the page's handling, in order

/** The page, as far as keys go: LauncherApp.tsx's state for the search
 *  field, with its timers on a clock that only moves when told. */
function page() {
  let now = 1_000_000;
  let nextTimer = 1;
  let timers = [];
  const clock = {
    set: (fn, ms) => {
      const id = nextTimer++;
      timers.push({ id, at: now + ms, fn });
      return id;
    },
    clear: (id) => {
      timers = timers.filter((t) => t.id !== id);
    },
  };
  const s = {
    query: '',
    rows: [],
    selectedId: null,
    pressed: false,
    recall: null,
    past: [],
    panel: false,
    views: 0,
    confirming: null,
    confirmTimer: null,
    lastEdit: 0,
    numbers: false,
    lastRun: null,
  };
  const hold = new CommandHold((shown) => {
    s.numbers = shown;
  }, clock);

  // The selection, as each render works it out.
  const selected = () => {
    const chosen = s.rows.findIndex((item) => item.id === s.selectedId);
    return chosen === -1 ? firstSelected(s.rows) : chosen;
  };
  const selectedItem = () => s.rows[selected()]?.id ?? null;
  const select = (index) => {
    s.selectedId = s.rows[index]?.id ?? null;
  };

  // As the confirm effect: a timer while confirming, reset only when it
  // changes to another action.
  const setConfirming = (action) => {
    if (action === s.confirming) return;
    if (s.confirmTimer !== null) clock.clear(s.confirmTimer);
    s.confirmTimer = null;
    s.confirming = action;
    if (action) {
      s.confirmTimer = clock.set(() => {
        s.confirmTimer = null;
        s.confirming = null;
      }, confirmTime());
    }
  };

  const run = (intents, item, action, secondary = false) => {
    // The page ran nothing for a row with no actions (`chosen`).
    if (!item || !(action ?? item.actions[0])) return;
    const chosen = action ?? (secondary ? 'secondary' : item.actions[0]);
    if (s.views === 0 && s.query.trim()) intents.push({ searched: s.query });
    intents.push({ run: item.id, action: action ?? null, secondary });
    s.lastRun = secondary ? 'secondary' : chosen;
  };

  const press = (event) => {
    const intents = [];
    const e = {
      key: event.key,
      metaKey: !!event.meta,
      ctrlKey: !!event.ctrl,
      shiftKey: !!event.shift,
      altKey: false,
      repeat: !!event.repeat,
    };
    // The window's capture listener first: ⌘ held alone.
    hold.down(e.key, e.repeat);
    if (s.panel) {
      // ActionPanel.tsx has the keys: Esc (and ⌘K) close it.
      if (e.key === 'Escape' || (e.metaKey && e.key === 'k')) {
        s.panel = false;
        setConfirming(null);
        intents.push({ closeActions: true });
      }
      return intents;
    }
    if (s.views > 0) {
      // A view's own fields have the keys; Esc anywhere goes back.
      if (e.key === 'Escape' && escapeStep({ panel: false, view: true, inJobs: false, text: '', held: false }) === 'back')
        intents.push({ back: true });
      return intents;
    }
    // The field's onKeyDown.
    if (!s.pressed) {
      s.pressed = true;
      s.selectedId = s.selectedId ?? selectedItem();
    }
    const step = keyStep(e);
    if (e.key !== 'ArrowUp' && e.key !== 'ArrowDown') s.recall = null;
    const sel = selected();
    const recalled =
      step !== 0 &&
      (s.recall !== null ||
        (step < 0 && startsRecall({ query: s.query, selected: sel, cards: false, busy: s.views > 0 })))
        ? recallStep(s.past, s.recall, step < 0 ? -1 : 1)
        : null;
    const item = s.rows[sel];
    const commandOnly = e.metaKey && !e.ctrlKey && !e.altKey;
    if (recalled) {
      s.recall = recalled.at;
      s.query = recalled.text;
      s.selectedId = null;
      intents.push({ search: recalled.text });
    } else if (step !== 0) {
      const count = s.rows.length;
      if (count > 0) select((sel + step + count) % count);
    } else if (e.key === 'Tab') {
      if (e.repeat) return intents;
      const action = tabStep({ shift: e.shiftKey, item, held: false, jobs: false });
      if (action === 'fill' && item) run(intents, item, 'fill');
    } else if (commandOnly && !e.shiftKey && e.key === 'z' && !s.query && now - s.lastEdit > UNDO_KEY_MS) {
      if (!e.repeat) intents.push({ undo: true });
    } else if (commandOnly && e.key === 'k') {
      if (item && item.actions.length > 0) intents.push({ openActions: item.id });
    } else if (commandOnly && rowOfKey(e.key) !== null) {
      if (!e.repeat) run(intents, s.rows[rowOfKey(e.key) ?? -1]);
    } else if (e.key === 'Enter') {
      if (!item || e.repeat) return intents;
      if (!e.metaKey) run(intents, item);
      else run(intents, item, undefined, true);
    } else if (e.key === 'Escape') {
      const esc = escapeStep({ panel: false, view: false, inJobs: false, text: s.query, held: false });
      if (esc === 'clear-text') {
        s.query = '';
        s.selectedId = null;
        intents.push({ search: '' });
      } else if (esc === 'hide') intents.push({ hide: true });
    }
    return intents;
  };

  const apply = (step) => {
    let intents = [];
    if ('rows' in step) s.rows = rowsOf(step.rows);
    else if ('type' in step) {
      // A character's keydown, then the field's onChange.
      intents = press({ key: step.key ?? 'a' });
      s.recall = null;
      s.lastEdit = now;
      s.query = step.type;
      s.selectedId = null;
      intents.push({ search: step.type });
    } else if ('key' in step) intents = press(step);
    else if ('up' in step) hold.up(step.up);
    else if ('wait' in step) {
      const until = now + step.wait;
      for (;;) {
        timers.sort((a, b) => a.at - b.at || a.id - b.id);
        const due = timers[0];
        if (!due || due.at > until) break;
        timers.shift();
        now = due.at;
        due.fn();
      }
      now = until;
    } else if ('answer' in step) {
      // launcher.run answered, for the last run.
      if (step.answer.confirm) setConfirming(s.lastRun);
      else setConfirming(null);
    } else if ('panel' in step) {
      s.panel = step.panel;
      if (!step.panel) setConfirming(null);
    } else if ('view' in step) {
      s.views = step.view === 'push' ? s.views + 1 : Math.max(0, s.views - 1);
    } else if ('blur' in step) hold.stop();
    else if ('shown' in step) {
      s.past = step.shown.past;
      setConfirmTime(step.shown.confirmMs);
    } else if ('hide' in step) {
      hold.stop();
      s.query = '';
      s.rows = [];
      s.selectedId = null;
      s.panel = false;
      setConfirming(null);
      s.pressed = false;
      s.lastEdit = 0;
      s.recall = null;
      s.views = 0;
    } else throw new Error(`unknown step ${JSON.stringify(step)}`);
    const at = selected();
    return {
      query: s.query,
      selected: at,
      selectedId: s.rows[at]?.id ?? null,
      numbers: s.numbers,
      recall: s.recall,
      panel: s.panel,
      views: s.views,
      confirming: s.confirming,
      intents,
    };
  };

  return { apply };
}

// --------------------------------------------------------- the sequences

const key = (k, mods = {}) => ({ key: k, ...mods });
const down = key('ArrowDown');
const up = key('ArrowUp');
const enter = key('Enter');
const esc = key('Escape');
const meta = key('Meta');
const cmd = (k, mods = {}) => key(k, { meta: true, ...mods });
const wait = (ms) => ({ wait: ms });
const rows = (...names) => ({ rows: names });
const type = (text) => ({ type: text });
const show = (past = ['saf', 'report', 'notes'], confirmMs = 2000) => ({ shown: { past, confirmMs } });

const scripted = {
  'down wraps': [show(), rows('safari', 'slack', 'report'), down, down, down, down],
  'up wraps from the first': [show([]), rows('safari', 'slack', 'report'), up, up],
  'ctrl-n and ctrl-p move': [rows('safari', 'slack', 'report'), key('n', { ctrl: true }), key('n', { ctrl: true }), key('p', { ctrl: true })],
  'shifted arrows do not move': [rows('safari', 'slack'), key('ArrowDown', { shift: true }), key('ArrowDown', { meta: true })],
  'moving with no rows': [down, up, enter],
  'a late row before a key takes the first place': [type('re'), rows('report'), rows('safari', 'report')],
  'typing is a key: what it finds later takes the first place': [type('re'), rows('report'), key('Shift'), rows('safari', 'report')],
  'the first key of a show pins the selection': [show(), rows('report'), key('Shift'), rows('safari', 'report')],
  'the first key pins even an arrow that moved nothing': [rows('report'), down, rows('safari', 'report', 'notes')],
  'a late row after moving keeps the chosen row': [type('s'), rows('safari', 'slack'), down, rows('notes', 'safari', 'slack')],
  'the chosen row gone: the first': [type('s'), rows('safari', 'slack'), down, rows('safari', 'report')],
  'typing selects the first of what it finds': [rows('safari', 'slack'), down, type('sl'), rows('slack', 'safari')],
  'enter runs the selected row': [type('saf'), rows('safari', 'slack'), down, enter],
  'command-enter asks for the secondary': [type('saf'), rows('safari'), cmd('Enter')],
  'enter held repeats nothing': [type('saf'), rows('safari'), key('Enter', { repeat: true })],
  'enter on a row with no actions': [rows('bare'), enter],
  'nothing typed is not kept as searched': [show(), rows('safari'), enter],
  'spaces are not a search': [type('  '), rows('safari'), enter],
  'command-number runs a row': [type('s'), rows('safari', 'slack', 'report'), cmd('3'), cmd('9'), cmd('0')],
  'command-number held': [rows('safari', 'slack'), cmd('2', { repeat: true })],
  'command held shows the numbers': [rows('safari'), meta, wait(299), wait(1), { up: 'Meta' }],
  'command chord never shows them': [rows('safari'), meta, wait(100), cmd('k'), wait(400)],
  'command held then a key puts them away': [rows('safari'), meta, wait(400), key('x')],
  'command repeat does not restart': [meta, wait(200), key('Meta', { repeat: true }), wait(100)],
  'blur puts the numbers away': [meta, wait(350), { blur: true }],
  'hide puts the numbers away': [meta, wait(350), { hide: true }],
  'escape clears then hides': [type('saf'), rows('safari'), esc, esc],
  'escape closes the panel first': [type('saf'), rows('safari'), cmd('k'), { panel: true }, esc, esc, esc],
  'command-k toggles': [rows('safari'), cmd('k'), { panel: true }, cmd('k'), cmd('k')],
  'command-k on nothing': [rows('bare'), cmd('k'), rows(), cmd('k')],
  'escape in a view goes back': [rows('safari'), { view: 'push' }, esc, down, { view: 'pop' }, esc],
  'tab fills a quicklink': [type('goo'), rows('search', 'safari'), key('Tab'), down, key('Tab'), key('Tab', { shift: true })],
  'tab on a file stays (holding is a tool)': [type('rep'), rows('report'), key('Tab')],
  'tab held': [rows('search'), key('Tab', { repeat: true })],
  'up recalls in an empty field': [show(), rows('safari'), up, up, up, up],
  'down comes back to empty': [show(), rows('safari'), up, up, down, down, down],
  'up with nothing kept moves': [show([]), rows('safari', 'slack'), up],
  'up away from the first row moves': [show(), rows('safari', 'slack'), down, up, up],
  'typing ends recalling': [show(), up, type('saft'), up],
  'another key ends recalling': [show(), up, key('Shift'), down],
  'down does not start recalling': [show(), rows('safari'), down],
  'recall then move through rows': [show(), up, rows('safari', 'slack'), down],
  'recall in a view does nothing': [show(), { view: 'push' }, up],
  'undo with nothing typed': [show(), rows('safari'), cmd('z')],
  'undo just after typing is the field\'s': [type('a'), type(''), cmd('z'), wait(10_001), cmd('z')],
  'undo with text is the field\'s': [type('a'), wait(20_000), cmd('z'), cmd('z', { shift: true })],
  'undo held': [cmd('z', { repeat: true })],
  'confirm waits two seconds': [show(), type('emp'), rows('trash'), enter, { answer: { confirm: true } }, wait(1999), wait(1)],
  'confirm waits five when chosen': [show(['x'], 5000), type('emp'), rows('trash'), enter, { answer: { confirm: true } }, wait(2500), wait(2500)],
  'a time not offered is not taken': [show(['x'], 3000), rows('trash'), enter, { answer: { confirm: true } }, wait(2000)],
  'confirm asked again keeps its time': [rows('trash'), enter, { answer: { confirm: true } }, wait(1500), enter, { answer: { confirm: true } }, wait(500)],
  'confirm then done': [rows('trash'), enter, { answer: { confirm: true } }, enter, { answer: { confirm: false } }],
  'confirm ends when the panel closes': [rows('trash'), cmd('k'), { panel: true }, { answer: { confirm: true } }, esc],
  'hide resets all': [show(), type('saf'), rows('safari', 'slack'), down, meta, wait(400), { hide: true }, rows('slack', 'safari'), up],
  'after hide a late row takes the first place again': [type('x'), rows('report'), down, { hide: true }, rows('report'), rows('safari', 'report')],
};

// Seeded random sequences over the same steps.
function seeded(seed) {
  let x = seed >>> 0;
  return () => {
    x ^= x << 13;
    x >>>= 0;
    x ^= x >>> 17;
    x ^= x << 5;
    x >>>= 0;
    return x / 0x100000000;
  };
}
const pool = [
  () => down,
  () => up,
  () => enter,
  () => cmd('Enter'),
  () => esc,
  () => meta,
  () => ({ up: 'Meta' }),
  () => cmd('k'),
  () => cmd('1'),
  () => cmd('4'),
  () => cmd('z'),
  () => key('Tab'),
  () => key('x'),
  () => wait(150),
  () => wait(2100),
  () => ({ answer: { confirm: true } }),
  () => ({ answer: { confirm: false } }),
  () => ({ panel: true }),
  () => ({ panel: false }),
  () => ({ blur: true }),
];
const textPool = ['s', 'sa', 'saf', 'rep', 'goo', '', ' '];
const rowPool = [['safari', 'slack'], ['report', 'notes'], ['search', 'safari', 'report'], ['trash'], [], ['slack', 'safari', 'search', 'notes']];
const random = {};
for (let n = 0; n < 40; n += 1) {
  const r = seeded(0x5eed + n * 7919);
  const pick = (list) => list[Math.floor(r() * list.length)];
  const steps = [show(pick([[], ['saf'], ['saf', 'rep', 'goo']]), pick([2000, 5000]))];
  const length = 12 + Math.floor(r() * 14);
  for (let i = 0; i < length; i += 1) {
    const roll = r();
    if (roll < 0.15) steps.push(type(pick(textPool)));
    else if (roll < 0.3) steps.push(rows(...pick(rowPool)));
    else if (roll < 0.33) steps.push({ hide: true });
    else if (roll < 0.36) steps.push({ view: r() < 0.5 ? 'push' : 'pop' });
    else steps.push(pick(pool)());
  }
  random[`random ${n + 1}`] = steps;
}

const sequences = Object.entries({ ...scripted, ...random }).map(([name, steps]) => {
  // Each sequence starts at the reference's own default time.
  setConfirmTime(CONFIRM_MS);
  const p = page();
  return { name, steps, states: steps.map((step) => p.apply(step)) };
});

// ------------------------------------------------------------- one rules

const escape = [];
for (const panel of [false, true])
  for (const view of [false, true])
    for (const text of ['', 'a'])
      escape.push({ panel, view, text, step: escapeStep({ panel, view, inJobs: false, text, held: false }) });

const tab = [];
for (const shift of [false, true])
  for (const name of Object.keys(ROWS).concat([null])) {
    const item = name ? ROWS[name] : undefined;
    tab.push({ shift, row: name, actions: item?.actions ?? null, step: tabStep({ shift, item, held: false, jobs: false }) });
  }

const recall = [];
const pasts = [[], ['a'], ['a', 'b', 'c']];
for (const past of pasts)
  // Places that can be: none, or within the list.
  for (const at of [null, 0, 1, 2])
    for (const step of [-1, 1]) {
      if (at !== null && at >= Math.max(past.length, 1)) continue;
      recall.push({ past, at, step, result: recallStep(past, at, step) });
    }
const starts = [];
for (const query of ['', 'a'])
  for (const selected of [0, 1])
    for (const busy of [false, true]) starts.push({ query, selected, view: busy, starts: startsRecall({ query, selected, cards: false, busy }) });

const keySteps = [];
for (const k of ['ArrowDown', 'ArrowUp', 'n', 'p', 'a'])
  for (const ctrl of [false, true])
    for (const shift of [false, true])
      for (const meta of [false, true]) {
        const e = { key: k, ctrlKey: ctrl, shiftKey: shift, metaKey: meta, altKey: false };
        keySteps.push({ key: k, ctrl, shift, meta, step: keyStep(e) });
      }

// What the page's secondaryOf said for each row: the core says it now.
const secondaryRef = Object.fromEntries(Object.entries(ROWS).map(([name, item]) => [name, secondaryOf(item)]));

const golden = {
  generatedBy: 'scripts/gen-golden-keys.mjs',
  constants: {
    commandHoldMs: COMMAND_HOLD_MS,
    confirmMs: CONFIRM_MS,
    confirmTimes: [...CONFIRM_TIMES],
    undoKeyMs: UNDO_KEY_MS,
  },
  rows: ROWS,
  secondaryRef,
  escape,
  tab,
  recall,
  starts,
  keySteps,
  rowShortcut: [-1, 0, 1, 8, 9, 20].map((index) => ({ index, key: rowShortcut(index) })),
  rowOfKey: ['0', '1', '5', '9', 'a', '10', 'k'].map((k) => ({ key: k, row: rowOfKey(k) })),
  sequences,
};
mkdirSync(dirname(outFile), { recursive: true });
writeFileSync(outFile, JSON.stringify(golden, null, 1) + '\n');
console.log(`keys.json: ${sequences.length} sequences, ${sequences.reduce((n, s) => n + s.steps.length, 0)} steps`);
