import { ACTION_KEYS } from 'offlane-core/shared/launcher/commands';
import {
  MOVE_KEY_LABELS,
  MOVE_KEY_SETS,
  type KeyPress,
  type Move,
  type MoveKeys,
  type MoveKeySet,
  moveOf,
} from 'offlane-core/shared/launcher/moveKeys';
import type {
  ActionId,
  LauncherItem,
} from 'offlane-core/shared/launcher/types';
import type { DetailView } from 'offlane-core/shared/launcher/views';

// Every key the launcher's page answers, in one table. The handlers ask the
// table whether a key was pressed (`isKey`, `moveFor`), and the Launcher
// Keys view is written from the same table, so what is listed is what is
// listened for. No Electron, Node or React imports, so the unit tests load
// it.

/** The headings of the Launcher Keys view, in its order. */
export const KEY_GROUPS = [
  'move',
  'rows',
  'files',
  'runs',
  'launcher',
  'menu',
] as const;

export type KeyGroup = (typeof KEY_GROUPS)[number];

export const KEY_GROUP_TITLES: Record<KeyGroup, string> = {
  move: 'Moving',
  rows: 'Rows',
  files: 'Files',
  runs: 'Runs',
  launcher: 'Launcher',
  menu: 'Actions Menu and Lists',
};

/** A key with what it does. */
interface KeySpec {
  group: KeyGroup;
  /** The keys held together, as symbols, the last being the key itself. */
  chord: readonly string[];
  /** What it does, as a plain sentence with no full stop. */
  does: string;
}

/**
 * The keys a handler asks for by name. Each is pressed with exactly the
 * modifiers written, so ⌘⇧O is never taken for ⌘O.
 */
export const CHORDS = {
  down: { group: 'move', chord: ['↓'], does: 'Moves down a row' },
  up: { group: 'move', chord: ['↑'], does: 'Moves up a row' },
  actions: {
    group: 'rows',
    chord: ['⌘', 'K'],
    does: 'Lists everything that can be done with the selected row',
  },
  'quick-look': {
    group: 'files',
    chord: ['⌘', 'Y'],
    does: 'Shows a file, or what is held, in Quick Look',
  },
  'choose-files': {
    group: 'files',
    chord: ['⌘', 'O'],
    does: 'Chooses files to hold, or to add to those held',
  },
  'add-files': {
    group: 'files',
    chord: ['⌘', '⇧', 'O'],
    does: 'Searches for files to add to those held',
  },
  repeat: {
    group: 'runs',
    chord: ['⌘', 'R'],
    does: 'Does again what was last done to files like those held',
  },
  cancel: { group: 'runs', chord: ['⌘', '.'], does: 'Cancels a run under way' },
  undo: {
    group: 'runs',
    chord: ['⌘', 'Z'],
    does: 'With nothing typed, undoes the run that just ended, or brings back a row just hidden',
  },
  'keep-open': {
    group: 'launcher',
    chord: ['⌘', '⇧', 'L'],
    does: 'Keeps the launcher open, or stops keeping it open',
  },
  settings: {
    group: 'launcher',
    chord: ['⌘', ','],
    does: 'Opens Settings › Launcher',
  },
  keys: { group: 'launcher', chord: ['⌘', '/'], does: 'Shows this list' },
  filter: {
    group: 'menu',
    chord: ['⌘', 'P'],
    does: 'In a list that has kinds, chooses which kind to list',
  },
} as const satisfies Record<string, KeySpec>;

export type ChordId = keyof typeof CHORDS;

/** What each symbol is called in a page's keyboard event. */
const KEY_NAMES: Record<string, string> = {
  '↓': 'ArrowDown',
  '↑': 'ArrowUp',
  '→': 'ArrowRight',
  '←': 'ArrowLeft',
  '↵': 'Enter',
  '⇥': 'Tab',
  '⎋': 'Escape',
  '⌫': 'Backspace',
};

const MODIFIERS = ['⌘', '⌃', '⌥', '⇧'] as const;

/**
 * Whether a key press is the chord: its key, with exactly its modifiers. A
 * letter is the same key with Caps Lock on. A sign (`/`, `,`) is taken with
 * or without ⇧, since some keyboards only have it with ⇧.
 */
function isChord(press: KeyPress, chord: readonly string[]): boolean {
  const key = chord[chord.length - 1];
  const held = (modifier: string) => chord.includes(modifier);
  const letter = /^[A-Z]$/.test(key);
  const named = Object.hasOwn(KEY_NAMES, key);
  if (!!press.metaKey !== held('⌘')) return false;
  if (!!press.ctrlKey !== held('⌃')) return false;
  if (!!press.altKey !== held('⌥')) return false;
  if ((letter || named || held('⇧')) && !!press.shiftKey !== held('⇧')) {
    return false;
  }
  if (named) return press.key === KEY_NAMES[key];
  return press.key.length === 1 && press.key.toUpperCase() === key;
}

/** Whether a key press is the key named. */
export const isKey = (press: KeyPress, id: ChordId): boolean =>
  isChord(press, CHORDS[id].chord);

/** ⌘⇧R, which would load the page afresh: the launcher takes it and does
 *  nothing, as it takes ⌘R for itself. */
export const reloads = (press: KeyPress): boolean =>
  isChord(press, ['⌘', '⇧', 'R']);

/**
 * Where a key press moves the selection, or null when it doesn't: ↓ and ↑,
 * the sets of ⌃ keys that are on, and the page keys. A set that is off
 * leaves its keys their own meaning, so ⌃K deletes to the end of the line
 * in a text field.
 */
export function moveFor(press: KeyPress, sets: MoveKeys): Move | null {
  if (isKey(press, 'down')) return 'down';
  if (isKey(press, 'up')) return 'up';
  return moveOf(press, sets);
}

/** How many rows a move by one row goes: 1 down, -1 up, 0 for the rest. */
export const lineStep = (move: Move | null): number =>
  move === 'down' ? 1 : move === 'up' ? -1 : 0;

/** How many rows a page key moves: fewer than the panel shows at once, so
 *  the row moved from is still in sight. */
export const PAGE_ROWS = 8;

/**
 * The row selected after a move, of `count` rows. A row at a time goes
 * round from the last to the first; a page at a time stops at the ends, as
 * a page key does in any list.
 */
export function movedIndex(move: Move, selected: number, count: number) {
  if (count <= 0) return 0;
  switch (move) {
    case 'down':
      return (selected + 1) % count;
    case 'up':
      return (selected - 1 + count) % count;
    case 'page-down':
      return Math.min(count - 1, selected + PAGE_ROWS);
    case 'page-up':
      return Math.max(0, selected - PAGE_ROWS);
  }
}

/** The action of `item` a key does from the list, if any (⌘⇧P pins). */
export function keyedAction(
  event: KeyPress,
  item: LauncherItem | undefined,
): ActionId | null {
  if (!item || event.key.length !== 1) return null;
  const pressed = `${event.metaKey ? '⌘' : ''}${event.ctrlKey ? '⌃' : ''}${
    event.altKey ? '⌥' : ''
  }${event.shiftKey ? '⇧' : ''}${event.key.toUpperCase()}`;
  return item.actions.find((id) => ACTION_KEYS[id] === pressed) ?? null;
}

/** One line of the Launcher Keys view. */
export interface KeyRow {
  group: KeyGroup;
  /** The ways to press it, each a list of symbols: ↓, or ⌃N. */
  chords: readonly (readonly string[])[];
  does: string;
  /** The set of ⌃ keys it belongs to, which may be off. */
  set?: MoveKeySet;
}

/** What each key that does an action from the list does (see ACTION_KEYS). */
const ACTION_KEY_DOES: Record<string, string> = {
  '⌘⇧P': 'Pins the selected row to the empty launcher, or unpins it',
  '⌃X': 'Deletes the selected copy from Clipboard History',
  '⌘C': 'Copies the selected file, or the files held, to paste elsewhere',
};

/** A key written as one word ("⌘⇧P"), as its symbols. */
const symbolsOf = (keys: string): string[] => {
  const modifiers = [...keys].filter((one) =>
    (MODIFIERS as readonly string[]).includes(one),
  );
  return [...modifiers, keys.slice(modifiers.length)];
};

/** The keys that do an action from the list, once each, as the core has
 *  them: one it adds is listed here without being written here. */
const actionRows = (): KeyRow[] =>
  [...new Set(Object.values(ACTION_KEYS))].map((keys) => ({
    group: keys === '⌘C' ? 'files' : 'rows',
    chords: [symbolsOf(keys)],
    does: ACTION_KEY_DOES[keys] ?? 'Does one of the selected row’s actions',
  }));

/** The keys of each set of ⌃ keys, as the core has them. */
const setRows = (): KeyRow[] =>
  MOVE_KEY_SETS.flatMap((set): KeyRow[] => [
    {
      group: 'move',
      chords: [MOVE_KEY_LABELS[set].down],
      does: CHORDS.down.does,
      set,
    },
    {
      group: 'move',
      chords: [MOVE_KEY_LABELS[set].up],
      does: CHORDS.up.does,
      set,
    },
  ]);

/** The keys whose meaning depends on where the launcher is, which the
 *  handlers work out step by step: listed here as they are written there. */
const OTHER_KEYS: readonly KeyRow[] = [
  { group: 'move', chords: [['⇟']], does: 'Page Down: moves down a page' },
  { group: 'move', chords: [['⇞']], does: 'Page Up: moves up a page' },
  {
    group: 'move',
    chords: [['↑']],
    does: 'In the empty field, on the first row, goes back through what was searched lately; ↓ comes forward again',
  },
  {
    group: 'rows',
    chords: [['↵']],
    does: 'Does the main thing with the selected row',
  },
  {
    group: 'rows',
    chords: [['⌘', '↵']],
    does: 'Does the second thing with the selected row',
  },
  {
    group: 'rows',
    chords: [['⌘', '1…9']],
    does: 'Does what ↵ does on one of the first nine rows; hold ⌘ to see their numbers',
  },
  {
    group: 'rows',
    chords: [['⇥']],
    does: 'Holds the selected file, fills in what a link takes, or picks a tool first',
  },
  {
    group: 'rows',
    chords: [['⇧', '⇥']],
    does: 'Lets go of what is held, or of the tool picked',
  },
  {
    group: 'rows',
    chords: [['←'], ['→']],
    does: 'At the end of the text, moves the selected row’s scale to the stop before or after',
  },
  {
    group: 'files',
    chords: [['→']],
    does: 'At the end of the text, holds the selected file, as ⇥ does',
  },
  {
    group: 'files',
    chords: [
      ['⇧', '↓'],
      ['⇧', '↑'],
    ],
    does: 'Chooses several files, to hold together',
  },
  {
    group: 'files',
    chords: [['⌫']],
    does: 'In the empty field, lets go of the file added last, or of the tool picked',
  },
  {
    group: 'runs',
    chords: [['⇥']],
    does: 'With runs showing and nothing to hold, goes to their buttons; the arrows move between them',
  },
  {
    group: 'launcher',
    chords: [['⎋']],
    does: 'Steps back: clears the text, lets go of what is held, then closes the launcher',
  },
  {
    group: 'menu',
    chords: [['→'], ['←']],
    does: 'In the actions menu, opens a sub-menu and closes it',
  },
  {
    group: 'menu',
    chords: [['⎋']],
    does: 'Closes a menu, or goes back from a list or a page',
  },
  {
    group: 'menu',
    chords: [['⌘', '↵']],
    does: 'In a form, saves it from any field',
  },
];

/** Every key in the launcher, by group, in the order they are listed. */
export function launcherKeys(): KeyRow[] {
  const named: KeyRow[] = Object.values(CHORDS).map(
    ({ group, chord, does }) => ({ group, chords: [chord], does }),
  );
  const all = [...named, ...setRows(), ...OTHER_KEYS, ...actionRows()];
  return KEY_GROUPS.flatMap((group) =>
    all.filter((row) => row.group === group),
  );
}

/** The name the page gives its own Launcher Keys view. */
export const KEYS_VIEW_ID = 'page:launcher-keys';

/** A set of ⌃ keys by its keys: "⌃N and ⌃P". */
export const moveSetTitle = (set: MoveKeySet): string =>
  `${MOVE_KEY_LABELS[set].down.join('')} and ${MOVE_KEY_LABELS[set].up.join('')}`;

/**
 * The Launcher Keys view: every key, by group, with the sets of ⌃ keys
 * that are off said to be off, and each set's state at the side.
 */
export function keysView(sets: MoveKeys): DetailView {
  const rows = launcherKeys();
  const line = ({ chords, does, set }: KeyRow) => {
    const keys = chords.map((chord) => `**${chord.join('')}**`).join(' or ');
    const off = set && !sets[set] ? ' (off: Settings › Launcher)' : '';
    return `- ${keys} ${does}${off}`;
  };
  const markdown = KEY_GROUPS.map((group) => {
    const lines = rows.filter((row) => row.group === group).map(line);
    return `## ${KEY_GROUP_TITLES[group]}\n\n${lines.join('\n')}`;
  }).join('\n\n');
  return {
    type: 'detail',
    title: 'Launcher Keys',
    markdown,
    metadata: MOVE_KEY_SETS.map((set) => ({
      label: moveSetTitle(set),
      value: sets[set] ? 'On' : 'Off',
    })),
  };
}
