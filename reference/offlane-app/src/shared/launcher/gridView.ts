// SPDX-License-Identifier: GPL-3.0-or-later
// A grid view on the launcher's page: how many cells go across, which key
// does which of the view's actions to the selected cell, and the cell as an
// item that can be run and asked about as a row is. Where the selection
// moves is the core's (grid.ts), so every face moves alike. No Electron,
// Node or React imports, so the page, main and the unit tests load it.
import type { KeyPress } from 'offlane-core/shared/launcher/moveKeys';
import type {
  ActionId,
  LauncherItem,
  Source,
} from 'offlane-core/shared/launcher/types';
import type {
  GridCell,
  GridKey,
  GridSection,
} from 'offlane-core/shared/launcher/views';
import {
  captureOf,
  MORE_CAPTURES_ID,
} from 'offlane-core/shared/launcher/screenshotFinder';
import { windowIdOf } from 'offlane-core/shared/windows/windowList';

export const GRID_IPC = {
  /** page → main: the cells of an open grid for what is typed in it and
   *  its filter. */
  search: 'launcher:grid-search',
} as const;

/** The most cells a row holds: the panel has room for no more. */
export const MAX_GRID_COLUMNS = 12;

/**
 * How many cells go across. Main says, but a view from a file or another
 * program may say anything: what isn't a whole number from 1 is 1, and
 * more than the panel holds is as many as it holds. The grid is laid out,
 * and moved in, by this one number.
 */
export function gridColumns(columns: unknown): number {
  if (typeof columns !== 'number' || !Number.isSafeInteger(columns)) return 1;
  return Math.min(Math.max(columns, 1), MAX_GRID_COLUMNS);
}

/** What each symbol is called in a page's keyboard event. */
const KEY_NAMES: Record<string, string> = {
  '↵': 'Enter',
  '⇥': 'Tab',
  '⌫': 'Backspace',
  '⌦': 'Delete',
  '␣': ' ',
};

const MODIFIERS: Record<string, keyof KeyPress> = {
  '⌘': 'metaKey',
  '⌃': 'ctrlKey',
  '⌥': 'altKey',
  '⇧': 'shiftKey',
};

/**
 * Whether a key press is the keys given, as symbols: its key, with exactly
 * its modifiers, so ⌘⇧C is never taken for ⌘C. A letter is the same key
 * with Caps Lock on. Keys given in no form the page knows are never
 * pressed.
 */
function pressed(press: KeyPress, keys: readonly string[]): boolean {
  if (keys.length === 0) return false;
  const key = keys[keys.length - 1];
  const held = keys.slice(0, -1);
  if (held.some((one) => !Object.hasOwn(MODIFIERS, one))) return false;
  for (const [symbol, flag] of Object.entries(MODIFIERS)) {
    if (!!press[flag] !== held.includes(symbol)) return false;
  }
  if (Object.hasOwn(KEY_NAMES, key)) return press.key === KEY_NAMES[key];
  if ([...key].length !== 1 || Object.hasOwn(MODIFIERS, key)) return false;
  return press.key.length === 1 && press.key.toUpperCase() === key;
}

/** The action a key press does to the selected cell, of those the view
 *  gives its keys, or null when it does none of them. */
export function gridKeyAction(
  press: KeyPress,
  keys: readonly GridKey[],
): ActionId | null {
  return keys.find((one) => pressed(press, one.keys))?.action ?? null;
}

/** The kind of thing a cell is, by its id, as a row's source says: what
 *  the footer and the ⌘K panel call its actions by. */
function sourceOf(id: string): Source {
  if (id.startsWith('character')) return 'character';
  if (id.startsWith('capture:')) return 'capture';
  // A window's thumbnail, in Window List's grid: a window's row, as in its
  // list.
  if (windowIdOf(id) !== null) return 'window';
  return 'command';
}

/**
 * A cell as an item, to run and to ask its actions of, as a row is: by its
 * id alone, which main checks is one it handed out. What it can be done
 * with is what the view's keys do, ↵'s first, since that is what a click
 * and ↵ do; ⌘K asks main for the rest.
 */
export function cellItem(
  cell: GridCell,
  keys: readonly GridKey[],
): LauncherItem {
  const enter = keys.filter(
    (one) => one.keys.length === 1 && one.keys[0] === '↵',
  );
  const all = [...new Set([...enter, ...keys].map(({ action }) => action))];
  // The cell that shows more is no screenshot: ↵ and a click show more, and
  // no other key does anything to it, so ⌘Y or ⌘C on it loads nothing by
  // mistake.
  const actions = cell.id === MORE_CAPTURES_ID ? all.slice(0, 1) : all;
  return {
    id: cell.id,
    source: sourceOf(cell.id),
    title: cell.title,
    actions,
  };
}

/** Whether a cell can be dragged out as its file: a screenshot's or a
 *  recording's can, but not the cell that shows more, nor a character or
 *  a window. Main still finds the file by the id, and only for a cell it
 *  handed out. */
export const cellDragsOut = (cell: Pick<GridCell, 'id'>) =>
  typeof captureOf(cell.id) === 'number';

/** The cell selected: the one by that id, or else the first, as the first
 *  is what is shown selected until another is chosen. */
export function selectedCell(
  sections: readonly GridSection[],
  selectedId: string | null,
): GridCell | undefined {
  const cells = sections.flatMap(({ cells: its }) => its);
  return cells.find(({ id }) => id === selectedId) ?? cells[0];
}
