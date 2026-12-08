#!/usr/bin/env node
// What each key does in the launcher, from the reference's own rules
// (reference/offlane-app at APP_PIN), for the native launcher's
// presentation state to match step for step:
//   Tests/LauncherKitTests/Fixtures/golden/keys.json
//     - constants: the rules' times and counts;
//     - escape, tab: escapeStep and tabStep over their inputs (tools off);
//     - moves, movedIndex, undo: moveFor, movedIndex and undoKeyIsLaunchers
//       over their inputs; keysView: the Launcher Keys page for each
//       setting of the ⌃ keys;
//     - recall: recallStep and startsRecall over lists and places;
//     - rowShortcut, rowOfKey;
//     - sequences: scripted key sequences (and seeded random ones) played
//       through the page's key handling, with what is shown after each step
//       and what each step asks of the core.
//
// The rules are the reference's own files, bundled as they are: escape.ts,
// commandHold.ts, confirm.ts, undo.ts, pastSearches.ts, finished.ts,
// commands.ts, undoKey.ts and the page's keys.ts. What strings them together is
// LauncherApp.tsx's field `onKeyDown`, `onChange`, the ⌘-hold listeners, the
// confirm timer and `onWillHide`, transcribed below in its order, with the
// tool cases (held files, a tool picked first, job cards) left out as the
// native launcher leaves them out. Two places differ on purpose, both the
// core's to decide now: ⌘↵ asks the core for the row's secondary action
// (the page looked it up with secondaryOf, recorded as `secondaryRef`), and
// rows are the core's as given (no ranking or merging here).
// It also writes Sources/LauncherKit/State/LauncherKeysTable.swift: every
// key the reference's Launcher Keys page lists (keys.ts's launcherKeys), for
// the native page to be written from.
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
    `export { moveFor, lineStep, movedIndex, isKey, PAGE_ROWS, CHORDS, KEY_GROUPS, KEY_GROUP_TITLES, launcherKeys, keysView, moveSetTitle, KEYS_VIEW_ID } from ${from('renderer/launcher/keys')};`,
    `export { undoKeyIsLaunchers } from ${from('shared/launcher/undoKey')};`,
    `export { DEFAULT_MOVE_KEYS, MOVE_KEY_SETS } from ${from('shared/launcher/moveKeys')};`,
    `export { walkPlace, cardKeyStep, pageKeyStep, hotkeyAnswer } from ${from('shared/launcher/walkthrough')};`,
    `export { menuKey } from ${from('shared/launcher/menuKeys')};`,
    `export { spansOf } from ${from('shared/launcher/calcSpans')};`,
    `export { swatchOf } from ${from('shared/launcher/swatch')};`,
    `export { gridMoveOf, moveInGrid, GRID_PAGE_ROWS } from ${from('shared/launcher/grid')};`,
    `export { gridColumns, gridKeyAction, cellItem, selectedCell, MAX_GRID_COLUMNS } from ${from('shared/launcher/gridView')};`,
    `export { asksMain, fieldText } from ${from('shared/launcher/listField')};`,
    `export { valuesToKeep, isTickList, ruledAfter, ruleCount } from ${from('shared/launcher/formRules')};`,
    `export { forThisShow, sortAnswer } from ${from('shared/launcher/pictures')};`,
    `export { overlayOf, overlayKind, overlaySize, overlayAnchor, overlayBounds, overlayPress, overlayInput, gridKeyOf, gridCoverLabel } from ${from('shared/launcher/overlay')};`,
    `export { cellAt } from 'offlane-core/shared/windows/grid';`,
    `export { gaugeLinesOf, gaugeMenuOf, gaugeTitle } from ${from('shared/launcher/gauges')};`,
    `export { gaugeMenuItems } from ${from('main/launcher/screen/gauges')};`,
    `export { menuName, trayTitle, trayToolTip, MICS_MUTED_SIGN } from ${from('main/launcher/screen/trayMenu')};`,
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
  moveFor,
  lineStep,
  movedIndex,
  isKey,
  PAGE_ROWS,
  CHORDS,
  KEY_GROUPS,
  KEY_GROUP_TITLES,
  launcherKeys,
  keysView,
  moveSetTitle,
  KEYS_VIEW_ID,
  undoKeyIsLaunchers,
  DEFAULT_MOVE_KEYS,
  MOVE_KEY_SETS,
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
  mail: { id: 'app:/Applications/Mail.app', source: 'app', actions: ['open'] },
  maps: { id: 'app:/Applications/Maps.app', source: 'app', actions: ['open'] },
  music: { id: 'app:/Applications/Music.app', source: 'app', actions: ['open'] },
  news: { id: 'app:/Applications/News.app', source: 'app', actions: ['open'] },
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
    lastHide: null,
    moveKeys: { ...DEFAULT_MOVE_KEYS },
    escapeKey: 'clear-first',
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
      // What is typed in a list's own field is the view's to clear first
      // (ViewStack); here, a view with nothing typed.
      if (e.key === 'Escape' && escapeStep({ panel: false, view: true, inJobs: false, text: '', held: false, key: s.escapeKey }) === 'back')
        intents.push({ back: true });
      return intents;
    }
    // The field's onKeyDown.
    if (!s.pressed) {
      s.pressed = true;
      s.selectedId = s.selectedId ?? selectedItem();
    }
    const move = moveFor(e, s.moveKeys);
    const step = lineStep(move);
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
    } else if (move) {
      // The page keys: a page of rows, stopping at the ends.
      if (s.rows.length > 0) select(movedIndex(move, sel, s.rows.length));
    } else if (e.key === 'Tab') {
      if (e.repeat) return intents;
      const action = tabStep({ shift: e.shiftKey, item, held: false, jobs: false });
      if (action === 'fill' && item) run(intents, item, 'fill');
    } else if (
      isKey(e, 'undo') &&
      undoKeyIsLaunchers({
        typed: s.query !== '',
        sinceEditMs: now - s.lastEdit,
        sinceHideMs: s.lastHide === null ? null : now - s.lastHide,
      })
    ) {
      if (!e.repeat) {
        s.lastHide = null;
        intents.push({ undo: true });
      }
    } else if (isKey(e, 'keys')) {
      // ⌘/: the Launcher Keys page (pushed as a view by the panel).
      if (!e.repeat) intents.push({ keys: true });
    } else if (isKey(e, 'actions')) {
      if (item && item.actions.length > 0) intents.push({ openActions: item.id });
    } else if (commandOnly && rowOfKey(e.key) !== null) {
      if (!e.repeat) run(intents, s.rows[rowOfKey(e.key) ?? -1]);
    } else if (e.key === 'Enter') {
      if (!item || e.repeat) return intents;
      if (!e.metaKey) run(intents, item);
      else run(intents, item, undefined, true);
    } else if (e.key === 'Escape') {
      const esc = escapeStep({ panel: false, view: false, inJobs: false, text: s.query, held: false, key: s.escapeKey });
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
      // Hidden or disabled, with a note that ⌘Z undoes it.
      if (step.answer.hid) s.lastHide = now;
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
      s.moveKeys = step.shown.moveKeys ?? { ...DEFAULT_MOVE_KEYS };
      s.escapeKey = step.shown.escapeKey ?? 'clear-first';
    } else if ('hide' in step) {
      hold.stop();
      s.query = '';
      s.rows = [];
      s.selectedId = null;
      s.panel = false;
      setConfirming(null);
      s.pressed = false;
      s.lastEdit = 0;
      s.lastHide = null;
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
const show = (past = ['saf', 'report', 'notes'], confirmMs = 2000, more = {}) => ({ shown: { past, confirmMs, ...more } });
const ctrl = (k) => key(k, { ctrl: true });
const many = (...names) => ({ rows: names });
const TEN = ['safari', 'slack', 'report', 'notes', 'search', 'trash', 'sleep', 'bare', 'mail', 'maps', 'music', 'news'];

const scripted = {
  'down wraps': [show(), rows('safari', 'slack', 'report'), down, down, down, down],
  'up wraps from the first': [show([]), rows('safari', 'slack', 'report'), up, up],
  'ctrl-n and ctrl-p move': [rows('safari', 'slack', 'report'), key('n', { ctrl: true }), key('n', { ctrl: true }), key('p', { ctrl: true })],
  'ctrl-j and ctrl-k are the field\'s until turned on': [show([]), rows('safari', 'slack', 'report'), ctrl('j'), ctrl('j'), ctrl('k')],
  'ctrl-j and ctrl-k move once on': [show([], 2000, { moveKeys: { ctrlNP: true, ctrlJK: true } }), rows('safari', 'slack', 'report'), ctrl('j'), ctrl('j'), ctrl('k'), ctrl('n')],
  'ctrl-n and ctrl-p turned off': [show([], 2000, { moveKeys: { ctrlNP: false, ctrlJK: false } }), rows('safari', 'slack', 'report'), ctrl('n'), ctrl('p'), down],
  'a set of ctrl keys with shift is another key': [rows('safari', 'slack'), key('N', { ctrl: true, shift: true })],
  'page keys move a page and stop at the ends': [show([]), many(...TEN), key('PageDown'), key('PageDown'), key('PageDown'), key('PageUp'), key('PageUp'), key('PageUp')],
  'page keys with no rows': [key('PageDown'), key('PageUp')],
  'page up never recalls': [show(), many(...TEN), key('PageUp'), down, key('PageUp')],
  'escape set to close hides at once': [show([], 2000, { escapeKey: 'close' }), type('saf'), rows('safari'), esc],
  'escape set to close still closes the panel first': [show([], 2000, { escapeKey: 'close' }), type('saf'), rows('safari'), cmd('k'), { panel: true }, esc, esc],
  'escape set to close leaves a view at once': [show([], 2000, { escapeKey: 'close' }), rows('safari'), { view: 'push' }, esc],
  'undo just after hiding a row, whatever is typed': [type('sle'), rows('sleep'), cmd('k'), { panel: true }, { panel: false }, { answer: { confirm: false, hid: true } }, cmd('z'), cmd('z')],
  'typing after hiding hands undo back to the field': [type('sle'), rows('sleep'), { answer: { confirm: false, hid: true } }, wait(500), type('slee'), cmd('z')],
  'undo long after hiding is the field\'s': [type('sle'), rows('sleep'), { answer: { confirm: false, hid: true } }, wait(10_001), cmd('z')],
  'a hide is forgotten once the panel hides': [type('sle'), rows('sleep'), { answer: { confirm: false, hid: true } }, { hide: true }, type('x'), cmd('z')],
  'command-slash asks for the keys page': [rows('safari'), cmd('/'), cmd('/', { shift: true }), cmd('/', { repeat: true })],
  'command-slash in a view does nothing': [{ view: 'push' }, cmd('/')],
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
  () => key('PageDown'),
  () => key('PageUp'),
  () => ctrl('n'),
  () => ctrl('j'),
  () => cmd('/'),
  () => ({ answer: { confirm: false, hid: true } }),
  () => wait(150),
  () => wait(2100),
  () => ({ answer: { confirm: true } }),
  () => ({ answer: { confirm: false } }),
  () => ({ panel: true }),
  () => ({ panel: false }),
  () => ({ blur: true }),
];
const textPool = ['s', 'sa', 'saf', 'rep', 'goo', '', ' '];
const rowPool = [TEN, ['safari', 'slack'], ['report', 'notes'], ['search', 'safari', 'report'], ['trash'], [], ['slack', 'safari', 'search', 'notes']];
const random = {};
for (let n = 0; n < 40; n += 1) {
  const r = seeded(0x5eed + n * 7919);
  const pick = (list) => list[Math.floor(r() * list.length)];
  const steps = [
    show(pick([[], ['saf'], ['saf', 'rep', 'goo']]), pick([2000, 5000]), {
      moveKeys: { ctrlNP: r() < 0.7, ctrlJK: r() < 0.5 },
      escapeKey: pick(['clear-first', 'clear-first', 'close']),
    }),
  ];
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
      for (const key of ['clear-first', 'close'])
        escape.push({ panel, view, text, key, step: escapeStep({ panel, view, inJobs: false, text, held: false, key }) });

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

const SETS = [
  { ctrlNP: true, ctrlJK: false },
  { ctrlNP: false, ctrlJK: true },
  { ctrlNP: true, ctrlJK: true },
  { ctrlNP: false, ctrlJK: false },
];
const moves = [];
for (const sets of SETS)
  for (const k of ['ArrowDown', 'ArrowUp', 'PageDown', 'PageUp', 'n', 'p', 'j', 'k', 'N', 'K', 'a'])
    for (const ctrl of [false, true])
      for (const shift of [false, true])
        for (const meta of [false, true])
          for (const alt of [false, true]) {
            const e = { key: k, ctrlKey: ctrl, shiftKey: shift, metaKey: meta, altKey: alt };
            moves.push({ sets, key: k, ctrl, shift, meta, alt, move: moveFor(e, sets) });
          }

const moved = [];
for (const count of [0, 1, 5, 8, 9, 20])
  for (const selected of [0, 1, 4, 8, 12, 19])
    for (const move of ['down', 'up', 'page-down', 'page-up']) {
      if (count > 0 && selected >= count) continue;
      moved.push({ move, selected, count, index: movedIndex(move, selected, count) });
    }

const undo = [];
for (const typed of [false, true])
  for (const sinceEditMs of [0, 400, UNDO_KEY_MS, UNDO_KEY_MS + 1, 60_000])
    for (const sinceHideMs of [null, -5, 0, 300, 500, UNDO_KEY_MS, UNDO_KEY_MS + 1])
      undo.push({ typed, sinceEditMs, sinceHideMs, launchers: undoKeyIsLaunchers({ typed, sinceEditMs, sinceHideMs }) });

// The Launcher Keys page: every key listed, and the page for each setting
// of the ⌃ keys.
const chordIds = new Map(Object.entries(CHORDS).map(([id, spec]) => [spec, id]));
const named = Object.entries(CHORDS).map(([id, { group, chord, does }]) => ({ id, group, chord: chord.join(''), does }));
const seen = new Map();
const keyRows = launcherKeys().map((row) => {
  const chords = row.chords.map((chord) => chord.join(''));
  const match = named.find((n) => !row.set && n.group === row.group && n.does === row.does && chords.length === 1 && n.chord === chords[0]);
  const base = match ? match.id : row.set ? `${row.set}-${chords[0]}` : `${row.group}-${chords.join('-')}`;
  const n = (seen.get(base) ?? 0) + 1;
  seen.set(base, n);
  return { id: n === 1 ? base : `${base}-${n}`, group: row.group, chords, does: row.does, set: row.set ?? null };
});
const keysViews = SETS.map((sets) => ({ sets, view: keysView(sets) }));

// The ⌘K menu's keys, for lists with and without a row that holds a menu
// of its own, from every place the menu can be.
const menuAction = (id, title, more = {}) => ({ id, title, group: 'main', ...more });
const MENU_LISTS = {
  none: [],
  plain: [menuAction('open', 'Open'), menuAction('reveal', 'Reveal in Finder'), menuAction('trash', 'Move to Trash', { destructive: true })],
  folded: [
    menuAction('open', 'Open'),
    menuAction('open-in-tool', 'Open With', {
      submenu: [
        menuAction('open-in-tool', 'Compress Video', { toolId: 'compress-video' }),
        menuAction('open-in-tool', 'Trim Video', { toolId: 'trim-video' }),
        menuAction('open-in-tool', 'Extract Audio', { toolId: 'extract-audio' }),
      ],
    }),
    menuAction('copy-path', 'Copy Path'),
  ],
};
const MENU_PRESSES = [
  { name: 'down', press: { key: 'ArrowDown', metaKey: false } },
  { name: 'up', press: { key: 'ArrowUp', metaKey: false } },
  { name: 'right', press: { key: 'ArrowRight', metaKey: false } },
  { name: 'left', press: { key: 'ArrowLeft', metaKey: false } },
  { name: 'right', modified: true, press: { key: 'ArrowRight', metaKey: false, altKey: true } },
  { name: 'left', modified: true, press: { key: 'ArrowLeft', metaKey: false, shiftKey: true } },
  { name: 'enter', press: { key: 'Enter', metaKey: false } },
  { name: 'escape', press: { key: 'Escape', metaKey: false } },
  { name: 'tab', press: { key: 'Tab', metaKey: false } },
  { name: 'k', command: true, press: { key: 'k', metaKey: true } },
  { name: 'k', press: { key: 'k', metaKey: false } },
];
const MENU_STATES = [
  { selected: 0, open: false, sub: 0 },
  { selected: 1, open: false, sub: 0 },
  { selected: 1, open: true, sub: 0 },
  { selected: 1, open: true, sub: 2 },
  { selected: 2, open: false, sub: 0 },
  { selected: 2, open: true, sub: 1 },
  { selected: 9, open: true, sub: 9 },
];
const menu = [];
for (const [list, actions] of Object.entries(MENU_LISTS)) {
  for (const state of MENU_STATES) {
    for (const { name, press, command, modified } of MENU_PRESSES) {
      const effect = rules.menuKey(press, state, actions);
      const want =
        effect === null
          ? null
          : effect.kind === 'step'
            ? effect.step.close
              ? { kind: 'close' }
              : { kind: 'step', state: effect.step.state, run: effect.step.run ? { id: effect.step.run.id, toolId: effect.step.run.toolId ?? null } : null }
            : { kind: effect.kind };
      menu.push({ list, state, key: name, command: !!command, modified: !!modified, want });
    }
  }
}

// A calculation's lines as their parts, and its swatch.
const span = (text, kind) => ({ text, kind });
const SPAN_CASES = [
  { line: '5 km', parts: [span('5', 'number'), span(' ', 'text'), span('km', 'unit')] },
  { line: '2 + 2', parts: [span('2', 'number'), span(' ', 'text'), span('+', 'operator'), span(' ', 'text'), span('2', 'number')] },
  { line: 'plain words', parts: [span('plain words', 'text')] },
  { line: '5 km', parts: [span('5', 'number'), span('km', 'unit')] },
  { line: '5 km', parts: [span('5', 'number'), span(' ', 'text'), span('km', 'colour')] },
  { line: '5 km', parts: [] },
  { line: '5 km', parts: null },
  { line: '4', parts: [span('4', 'number')] },
];
const calcSpans = SPAN_CASES.map(({ line, parts }) => ({ line, parts, want: rules.spansOf(line, parts) }));
const SWATCH_CASES = [null, [], ['#ff8800'], ['#FF8800cc'], ['#ffffff', '#000000'], ['#fff'], ['red'], ['#ff8800', 'blue'], ['#111111', '#222222', '#333333'], ['#ff88zz']];
const swatches = SWATCH_CASES.map((swatch) => ({
  swatch,
  want: rules.swatchOf(swatch === null ? {} : { calc: { title: [], subtitle: [], swatch } }),
}));

// The walkthrough's own rules: where a step is drawn and what keys do there.
const walkPlaces = [];
for (const step of [null, 'hotkey', 'accessibility', 'try']) {
  for (const view of [false, true]) {
    for (const held of [false, true]) {
      walkPlaces.push({ step, view, held, place: rules.walkPlace({ walkthrough: step ? { step } : null, view, held }) });
    }
  }
}
const walkPageKeys = [];
for (const key of ['Enter', 'Escape', 'a', 'Tab']) {
  for (const plain of [true, false]) {
    for (const repeat of [false, true]) {
      for (const recording of [false, true]) {
        for (const onButton of [false, true]) {
          walkPageKeys.push({ key, plain, repeat, recording, onButton, step: rules.pageKeyStep({ key, plain, repeat, recording, onButton }) });
        }
      }
    }
  }
}
const walkCardKeys = [];
for (const key of ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Escape', 'a', ' ', 'Backspace', 'Enter', 'Tab']) {
  for (const mods of [{}, { metaKey: true }, { ctrlKey: true }, { altKey: true }]) {
    const press = { key, metaKey: false, ctrlKey: false, altKey: false, ...mods };
    walkCardKeys.push({ ...press, step: rules.cardKeyStep(press) });
  }
}
const walkRefused = rules.hotkeyAnswer({ rejected: 'Alt+Space', hotkey: 'Control+Space' });

// What the page's secondaryOf said for each row: the core says it now.
const secondaryRef = Object.fromEntries(Object.entries(ROWS).map(([name, item]) => [name, secondaryOf(item)]));

// A grid view: moves, the number across, the view's keys, a cell as a row
// (grid.ts, gridView.ts); a list view's field (listField.ts); what a form
// keeps and how its menus are ruled (formRules.ts).
const grid = (() => {
  const { gridMoveOf, moveInGrid, GRID_PAGE_ROWS, gridColumns, gridKeyAction, cellItem, selectedCell, MAX_GRID_COLUMNS } = rules;
  const moves = [];
  for (const sets of SETS)
    for (const k of ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'PageDown', 'PageUp', 'n', 'p', 'j', 'k', 'Home', 'a'])
      for (const ctrl of [false, true])
        for (const shift of [false, true])
          for (const meta of [false, true])
            for (const alt of [false, true]) {
              const e = { key: k, ctrlKey: ctrl, shiftKey: shift, metaKey: meta, altKey: alt };
              moves.push({ sets, key: k, ctrl, shift, meta, alt, move: gridMoveOf(e, sets) });
            }
  const cells = (prefix, n) => Array.from({ length: n }, (_, i) => ({ id: `${prefix}${i}`, title: `${prefix}${i}` }));
  const layouts = [
    [],
    [{ cells: [] }],
    [{ title: 'Recent', cells: cells('r', 3) }, { title: 'Smileys', cells: cells('s', 17) }],
    [{ cells: cells('a', 1) }],
    [{ cells: cells('a', 8) }, { cells: [] }, { cells: cells('b', 5) }, { cells: cells('c', 2) }],
    [{ cells: cells('w', 25) }],
  ];
  const moved = [];
  for (const sections of layouts)
    for (const columns of [1, 3, 8])
      for (const selectedId of [null, 'gone', ...sections.flatMap(({ cells: c }) => c.map(({ id }) => id)).filter((_, i) => i % 3 === 0 || i === 7)])
        for (const move of ['left', 'right', 'up', 'down', 'page-up', 'page-down', 'first', 'last'])
          moved.push({ layout: layouts.indexOf(sections), columns, selectedId, move, to: moveInGrid(sections, columns, selectedId, move) });
  const columns = [-1, 0, 0.5, 1, 4, 8, 12, 13, 100, 1e300, Number.NaN, Infinity].map((n) => ({ n: Number.isFinite(n) ? n : String(n), columns: gridColumns(n) }));
  columns.push({ n: 'eight', columns: gridColumns('eight') });
  const keys = [
    { keys: ['↵'], action: 'paste-character', label: 'Paste' },
    { keys: ['⌘', 'C'], action: 'copy-character', label: 'Copy' },
    { keys: ['⌘', '⇧', 'C'], action: 'copy-name', label: 'Copy Name' },
    { keys: ['⌃', '⌥', '⌫'], action: 'clear-recent-characters', label: 'Clear' },
    { keys: ['⌥', 'x'], action: 'never', label: 'Lower' },
    { keys: ['␣'], action: 'quick-look', label: 'Space' },
    { keys: ['F', '1'], action: 'never', label: 'Odd' },
    { keys: [], action: 'never', label: 'None' },
  ];
  const presses = [];
  for (const k of ['Enter', 'c', 'C', 'Backspace', ' ', 'x', 'X', 'Tab', '1', 'é'])
    for (const meta of [false, true])
      for (const shift of [false, true])
        for (const ctrl of [false, true])
          for (const alt of [false, true]) {
            const e = { key: k, metaKey: meta, shiftKey: shift, ctrlKey: ctrl, altKey: alt };
            presses.push({ key: k, meta, shift, ctrl, alt, action: gridKeyAction(e, keys) });
          }
  const items = [
    { cell: { id: 'character:1F600', title: 'Grinning Face', glyph: '😀' }, keys },
    { cell: { id: 'capture:abc', title: 'Screenshot' }, keys: [{ keys: ['⌘', 'C'], action: 'copy-file', label: 'Copy' }, { keys: ['↵'], action: 'open', label: 'Open' }] },
    { cell: { id: 'window:abc-12', title: 'Mail' }, keys: [] },
    { cell: { id: 'window:ABC', title: 'Odd' }, keys: [{ keys: ['↵'], action: 'run', label: 'Run' }, { keys: ['↵'], action: 'run', label: 'Again' }] },
    { cell: { id: 'other', title: 'Other' }, keys: [{ keys: ['⌘', '↵'], action: 'run', label: 'Run' }] },
  ].map(({ cell, keys: k }) => ({ cell, keys: k, item: cellItem(cell, k) }));
  const selected = [];
  for (const sections of layouts)
    for (const selectedId of [null, 'gone', 's4', 'b0', 'w24'])
      selected.push({ layout: layouts.indexOf(sections), selectedId, id: selectedCell(sections, selectedId)?.id ?? null });
  return { pageRows: GRID_PAGE_ROWS, maxColumns: MAX_GRID_COLUMNS, layouts, moves, moved, columns, keys, presses, items, selected };
})();

const listField = (() => {
  const { asksMain, fieldText } = rules;
  const asks = [];
  const views = [
    { search: 'main' },
    { search: 'main', query: 'Bonjour' },
    { search: 'main', filter: { label: 'To', value: 'en', options: [] } },
  ];
  for (const view of views)
    for (const query of ['', 'Bonjour', ' '])
      for (const filter of [undefined, 'en', 'fr'])
        for (const asked of [false, true])
          asks.push({ query: view.query ?? null, filter: view.filter?.value ?? null, typed: query, chosen: filter ?? null, asked, asks: asksMain(view, query, filter, asked) });
  const texts = ['one line', 'two\nlines', 'dos\r\nlines', 'old\rmac', 'a\u2028b\u2029c', '\n\n', '', 'tab\there'].map((text) => ({ text, shown: fieldText(text) }));
  return { asks, texts };
})();

const formRules = (() => {
  const { valuesToKeep, isTickList, ruledAfter, ruleCount } = rules;
  const text = (id, more = {}) => ({ id, kind: 'text', label: id, value: '', ...more });
  const tick = (id) => ({ id, kind: 'checkbox', label: id, value: false });
  const forms = [
    { fields: [], values: {} },
    { fields: [text('name'), text('password', { secret: true })], values: { name: 'Backup', password: 'hunter2' } },
    { fields: [text('a', { secret: false }), tick('b')], values: { a: 'x', b: true } },
    { fields: [tick('a'), tick('b')], values: { a: true, b: false } },
    { fields: [text('pin', { secret: true })], values: { other: 'kept' } },
  ].map(({ fields, values }) => ({ fields, values, kept: valuesToKeep(fields, values), tickList: isTickList(fields) }));
  const menus = [
    [],
    [{ note: 'Default' }, {}, {}],
    [{ note: '1 MB' }, { note: '2 MB' }, { note: '3 MB' }],
    [{}, { note: 'x' }, {}, { note: 'y' }],
    [{ note: 'Default' }, { note: 'Also' }, {}],
    [{}],
  ].map((options) => ({ options, ruled: options.map((_, i) => ruledAfter(options, i)), count: ruleCount(options) }));
  return { forms, menus };
})();

// Which pictures are good only for this show, and what is done with an
// answer (pictures.ts).
const pictures = (() => {
  const { forThisShow, sortAnswer } = rules;
  const keys = ['window-shot:1', 'window-shot:123456789', 'window-shot:1234567890', 'window-shot:', 'window-shot:x1', 'app:com.apple.Safari', '/Applications/Mail.app', 'window:abc'];
  const shows = keys.map((key) => ({ key, forThisShow: forThisShow(key) }));
  const url = 'data:image/png;base64,AA==';
  const answers = [
    { batch: ['window-shot:1', 'window-shot:2', 'app:x'], answer: { 'window-shot:1': url } },
    { batch: ['window-shot:1', 'window-shot:2', 'app:x'], answer: { 'app:x': url } },
    { batch: ['window-shot:1', 'window-shot:1', 'app:y'], answer: {} },
    { batch: ['window-shot:3', 'window-shot:4'], answer: { 'window-shot:3': '', 'window-shot:4': url } },
    { batch: [], answer: {} },
  ].map(({ batch, answer }) => ({ batch, answer, sorted: sortAnswer(batch, answer) }));
  return { shows, answers };
})();

// What an overlay may be, its window, size and place, and what is told
// from it (overlay.ts).
const overlays = (() => {
  const { overlayOf, overlayKind, overlayBounds, overlayAnchor, overlayPress, overlayInput, gridKeyOf, gridCoverLabel, cellAt } = rules;
  const hud = { kind: 'hud', title: 'Copied', detail: 'Colour #3366FF', tone: 'done', progress: 140 };
  const list = { kind: 'list', items: Array.from({ length: 10 }, (_, i) => ({ id: `i${i}`, title: `Item ${i}`, ...(i % 2 ? { detail: `${i}` } : {}) })), selectedId: 'i3' };
  const grid = { kind: 'grid', columns: 6, rows: 4, selected: { column: 1, row: 0, columns: 3, rows: 1 }, title: 'Safari' };
  const frame = { x: 100.4, y: 50.6, width: 801.5, height: 600 };
  const offered = [
    { type: 'overlay', id: 'a', place: { at: 'centre' }, content: hud, clickThrough: true, ms: 100 },
    { type: 'overlay', id: 'b', place: { at: 'top' }, content: { kind: 'hud', title: 'Muted' }, clickThrough: true, ms: 90000 },
    { type: 'overlay', id: 'c', place: { at: 'bottom' }, content: list, clickThrough: false },
    { type: 'overlay', id: 'd', place: { at: 'pointer' }, content: { kind: 'hud', title: 'Hi', progress: -3 }, clickThrough: true },
    { type: 'overlay', id: 'e', place: { frame }, content: { kind: 'frame' }, clickThrough: true },
    { type: 'overlay', id: 'f', place: { frame }, content: grid, clickThrough: false },
    { type: 'overlay', id: 'g', place: { frame }, content: { kind: 'list', items: list.items.slice(0, 3) }, clickThrough: false, ms: 1234.5 },
    // Refused.
    { type: 'overlay', id: '', place: { at: 'top' }, content: hud, clickThrough: true },
    { type: 'overlay', id: 'h', place: { at: 'top' }, content: { kind: 'frame' }, clickThrough: true },
    { type: 'overlay', id: 'i', place: { frame }, content: grid, clickThrough: true },
    { type: 'overlay', id: 'j', place: { frame }, content: grid, clickThrough: false, ms: 500 },
    { type: 'overlay', id: 'k', place: { at: 'centre' }, content: { kind: 'hud', title: '' }, clickThrough: true },
    { type: 'overlay', id: 'l', place: { at: 'centre' }, content: { kind: 'list', items: [] }, clickThrough: true },
    { type: 'overlay', id: 'm', place: { at: 'centre' }, content: { ...list, selectedId: 'zz' }, clickThrough: true },
    { type: 'overlay', id: 'n', place: { at: 'centre' }, content: { kind: 'list', items: [{ id: 'x', title: 'A' }, { id: 'x', title: 'B' }] }, clickThrough: true },
    { type: 'overlay', id: 'o', place: { frame }, content: { ...grid, columns: 13 }, clickThrough: false },
    { type: 'overlay', id: 'p', place: { frame }, content: { ...grid, selected: { column: 4, row: 0, columns: 3, rows: 1 } }, clickThrough: false },
    { type: 'overlay', id: 'q', place: { frame: { x: 0, y: 0, width: 0.4, height: 10 } }, content: { kind: 'frame' }, clickThrough: true },
    { type: 'overlay', id: 'r', place: { at: 'side' }, content: hud, clickThrough: true },
    { type: 'overlay', id: 's', place: { at: 'top' }, content: { kind: 'hud', title: 'x', tone: 'loud' }, clickThrough: true },
  ];
  const area = { x: 0, y: 25, width: 1440, height: 875 };
  const pointers = [{ x: 700, y: 400 }, { x: 1430, y: 890 }, { x: -5, y: 30 }];
  const views = offered.map((data) => {
    const view = overlayOf(data);
    return {
      data,
      view,
      ...(view && {
        kind: overlayKind(view),
        anchor: overlayAnchor(view.place, pointers[0]),
        bounds: pointers.map((pointer) => overlayBounds(view, pointer, area)),
        presses: [null, 'i3', 'i9', 'zz', 7].map((itemId) => ({ itemId, press: overlayPress(view, itemId) === undefined ? 'none' : overlayPress(view, itemId) })),
        inputs: [
          { key: 'left', shift: true },
          { key: 'enter' },
          { key: 'up' },
          { drag: 'start', x: 10.4, y: 20.5 },
          { drag: 'move', x: 1e9, y: 0 },
          { drag: 'fling', x: 1, y: 1 },
        ].map((input) => ({ input, told: overlayInput(view, input) })),
      }),
    };
  });
  const keys = ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Enter', 'Escape', 'a', 'Tab'].flatMap((key) =>
    [false, true].map((shift) => ({ key, shift, input: gridKeyOf(key, shift) })),
  );
  const labels = [
    grid,
    { ...grid, selected: { column: 0, row: 0, columns: 1, rows: 1 } },
    { ...grid, selected: { column: 2, row: 1, columns: 4, rows: 3 } },
  ].map((content) => ({ content, label: gridCoverLabel(content) }));
  const cells = [
    { x: 0, y: 0 }, { x: 799, y: 599 }, { x: 800, y: 600 }, { x: -10, y: 300 }, { x: 133.4, y: 150 }, { x: 133.5, y: 149.9 },
  ].map((point) => ({ point, cell: cellAt({ x: 0, y: 0, width: 800, height: 600 }, { columns: 6, rows: 4 }, point) }));
  return { views, keys, labels, cells };
})();

// The menu bar's gauges, their menus, and the names and sign the menu
// bar's menus show (gauges.ts, trayMenu.ts).
const menuBar = (() => {
  const { gaugeLinesOf, gaugeMenuOf, gaugeTitle, gaugeMenuItems, menuName, trayTitle, trayToolTip, MICS_MUTED_SIGN } = rules;
  const given = [
    { id: 'memory', title: '61%', level: 0.61, label: 'Memory 61%' },
    { id: 'cpu', title: '12%', level: 1.7, label: 'CPU 12%' },
    { id: 'disk', title: '1%', level: 0, label: 'Disk' },
    { id: 'cpu', title: '99%', level: 0.99, label: 'CPU again' },
    { id: 'network', title: '↓ 1.2 MB/s ↑ 4 KB/s'.repeat(3), level: null, label: 'Network '.repeat(20) },
    { id: 'battery', title: '2:15', level: -1, label: 'Battery 2:15 left' },
  ];
  const lines = gaugeLinesOf(given);
  const titles = lines.map((line) => ({ line, title: gaugeTitle(line) }));
  const menus = [
    ['cpu', { id: 'cpu', title: 'CPU', lines: ['System 4%', 'User 8%', 'Idle 88%'], apps: [{ name: 'Safari', value: '12%' }, { name: 'Xcode & Simulator', value: '9%' }, { name: 'a', value: '1' }, { name: 'b', value: '1' }, { name: 'c', value: '1' }, { name: 'd', value: '1' }] }],
    ['network', { id: 'network', title: 'Network', lines: Array.from({ length: 14 }, (_, i) => `Line ${i}`), apps: [], test: { running: false, last: 'Down 120 Mbps, Up 20 Mbps, 10:02' } }],
    ['network', { id: 'network', title: 'Network', lines: [], apps: [], test: { running: true, last: null } }],
    ['memory', { id: 'memory', title: 'Memory', lines: ['Used 9.8 GB of 16 GB'], apps: [], test: { running: false, last: null } }],
    ['battery', { id: 'cpu', title: 'CPU', lines: [], apps: [] }],
  ].map(([id, data]) => {
    const menu = gaugeMenuOf(data, id);
    const items = gaugeMenuItems(id, menu, { testConnection() {}, openSettings() {} }).map(({ type, label, enabled, click }) => ({
      type: type ?? 'normal',
      ...(label !== undefined && { label: label.replaceAll('&&', '&') }),
      enabled: enabled ?? true,
      click: click !== undefined,
    }));
    return { id, data, menu, items };
  });
  const unread = gaugeMenuItems('battery', null, { testConnection() {}, openSettings() {} }).map(({ type, label }) => ({ type: type ?? 'normal', label }));
  const names = ['Short', 'A Very Long Name Of A Timer That Goes On And On', '😀'.repeat(45), 'x'.repeat(40), 'y'.repeat(41)].map((name) => ({
    name,
    short: menuName(name).replaceAll('&&', '&'),
  }));
  return {
    lines,
    titles,
    menus,
    unread,
    names,
    sign: MICS_MUTED_SIGN,
    titlesBeside: [['', false], ['', true], ['4:59', true]].map(([text, muted]) => ({ text, muted, title: trayTitle(text, muted) })),
    toolTips: [false, true].map((muted) => ({ muted, tip: trayToolTip('Offlane Launcher', muted) })),
  };
})();

const golden = {
  generatedBy: 'scripts/gen-golden-keys.mjs',
  overlays,
  menuBar,
  pictures,
  grid,
  listField,
  formRules,
  constants: {
    commandHoldMs: COMMAND_HOLD_MS,
    confirmMs: CONFIRM_MS,
    confirmTimes: [...CONFIRM_TIMES],
    undoKeyMs: UNDO_KEY_MS,
    pageRows: PAGE_ROWS,
    defaultMoveKeys: DEFAULT_MOVE_KEYS,
    keysViewId: KEYS_VIEW_ID,
  },
  rows: ROWS,
  secondaryRef,
  escape,
  tab,
  recall,
  starts,
  moves,
  moved,
  undo,
  keyRows,
  keysViews,
  walkPlaces,
  walkPageKeys,
  walkCardKeys,
  walkRefused,
  menuLists: MENU_LISTS,
  menu,
  calcSpans,
  swatches,
  rowShortcut: [-1, 0, 1, 8, 9, 20].map((index) => ({ index, key: rowShortcut(index) })),
  rowOfKey: ['0', '1', '5', '9', 'a', '10', 'k'].map((k) => ({ key: k, row: rowOfKey(k) })),
  sequences,
};
mkdirSync(dirname(outFile), { recursive: true });
writeFileSync(outFile, JSON.stringify(golden, null, 1) + '\n');

// The table the native Launcher Keys page is written from.
{
  const { swiftHeader } = await import('./lib/swift.mjs');
  const str = (v) => JSON.stringify(v).replace(/\$/g, '\\$');
  const lines = [swiftHeader('scripts/gen-golden-keys.mjs', "reference/offlane-app (renderer/launcher/keys.ts) and its offlane-core (moveKeys.ts, commands.ts)")];
  lines.push('/// Every key the Launcher Keys page of the reference lists, by group, in');
  lines.push('/// its order: what is pressed (each way, as symbols) and what it does.');
  lines.push('public enum LauncherKeysTable {');
  lines.push('    public struct Row: Sendable, Equatable {');
  lines.push('        public let id: String');
  lines.push('        public let group: String');
  lines.push('        public let chords: [String]');
  lines.push('        public let does: String');
  lines.push('        /// The set of ⌃ keys it belongs to, which may be off.');
  lines.push('        public let set: String?');
  lines.push('    }');
  lines.push('');
  lines.push(`    public static let title = ${str(keysViews[0].view.title)}`);
  lines.push(`    public static let viewId = ${str(KEYS_VIEW_ID)}`);
  lines.push(`    public static let groups: [(id: String, title: String)] = [${KEY_GROUPS.map((g) => `(${str(g)}, ${str(KEY_GROUP_TITLES[g])})`).join(', ')}]`);
  lines.push(`    public static let sets: [(id: String, title: String)] = [${MOVE_KEY_SETS.map((g) => `(${str(g)}, ${str(moveSetTitle(g))})`).join(', ')}]`);
  lines.push('    public static let rows: [Row] = [');
  for (const row of keyRows) {
    lines.push(`        Row(id: ${str(row.id)}, group: ${str(row.group)}, chords: [${row.chords.map(str).join(', ')}], does: ${str(row.does)}, set: ${row.set ? str(row.set) : 'nil'}),`);
  }
  lines.push('    ]');
  lines.push('}');
  writeFileSync(join(root, 'Sources/LauncherKit/State/LauncherKeysTable.swift'), lines.join('\n') + '\n');
}
console.log(`keys.json: ${sequences.length} sequences, ${sequences.reduce((n, s) => n + s.steps.length, 0)} steps`);
