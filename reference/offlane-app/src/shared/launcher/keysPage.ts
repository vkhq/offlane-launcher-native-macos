// SPDX-License-Identifier: GPL-3.0-or-later
// Settings › Keys and Names, as the main window's page draws it. Which rows
// there are, their order, what is wrong with each and which hotkeys are
// offered are the core's (see offlane-core/shared/launcher/keysPage.ts);
// here are only the page's messages for it, what main makes of what the page
// sends, and how the page reads the core's answers. No Electron, Node or
// React imports, so main, the preload, the page and the unit tests load it.
import {
  acceleratorFromKey,
  formatAccelerator,
  type KeyPress,
} from 'offlane-core/shared/launcher/hotkey';
import {
  KEYS_KIND_TITLES,
  KEYS_KINDS,
  type KeysKind,
  type KeysChanged,
  type KeysPage,
  type KeysRow,
  type KeysSuggestion,
} from 'offlane-core/shared/launcher/keysPage';

/** The main window's messages for the page, each answered. */
export const KEYS_IPC = {
  /** One part of the page, from the row given. */
  get: 'launcher-keys:get',
  /** Changes a row's short name, its hotkey or both. */
  set: 'launcher-keys:set',
} as const;

/** A change to one row: only the parts named, and null removes one. */
export type KeysChange = { alias?: string | null; hotkey?: string | null };

/** What the main window's preload exposes as `window.launcherKeys`. */
export interface KeysApi {
  /** One part of the page; `from` is the `next` of the part before. */
  get(from?: number): Promise<KeysPage>;
  /** Changes a row; answers the page as it then stands, from its start,
   *  with what was wrong with what was asked. */
  set(itemId: string, change: KeysChange): Promise<KeysChanged>;
}

/**
 * The change the core is asked for, from what the page sent: the item, and
 * only the parts the page named. Everything here is untrusted; the core
 * checks each part's type and length itself, so this only refuses what
 * names no part at all, and drops anything else the page added.
 */
export function keysRequest(
  itemId: unknown,
  change: unknown,
): { itemId: unknown; alias?: unknown; hotkey?: unknown } {
  if (typeof change !== 'object' || change === null || Array.isArray(change)) {
    throw new Error('Invalid request');
  }
  const named = (part: 'alias' | 'hotkey') => Object.hasOwn(change, part);
  if (!named('alias') && !named('hotkey')) throw new Error('Invalid request');
  const { alias, hotkey } = change as Record<string, unknown>;
  return {
    itemId,
    ...(named('alias') && { alias }),
    ...(named('hotkey') && { hotkey }),
  };
}

/** The most parts asked for in one go: far more rows than can be kept. */
export const MAX_KEYS_PARTS = 20;

/**
 * The whole page, from its first part: the parts after it are asked for one
 * by one and their rows added. A row listed twice, as when something
 * changed between two parts, is kept once. Asking stops at a part that
 * doesn't move on, so an answer that is wrong can't keep it going.
 */
export async function wholeKeysPage(
  first: KeysPage,
  get: (from: number) => Promise<KeysPage>,
  maxParts = MAX_KEYS_PARTS,
): Promise<KeysPage> {
  const rows = new Map(first.rows.map((row) => [row.itemId, row]));
  let { next } = first;
  for (let parts = 1; next !== undefined && parts < maxParts; parts += 1) {
    const from: number = next;
    const part = await get(from);
    for (const row of part.rows) {
      if (!rows.has(row.itemId)) rows.set(row.itemId, row);
    }
    next = part.next !== undefined && part.next > from ? part.next : undefined;
  }
  const { next: _left, ...page } = first;
  return { ...page, rows: [...rows.values()] };
}

/** One kind's rows, under its heading. */
export interface KeysSection {
  kind: KeysKind;
  title: string;
  rows: KeysRow[];
}

/** The rows by kind, in the core's order of kinds; a kind with no row has
 *  no section. The rows keep the order they came in. */
export function keysSections(rows: readonly KeysRow[]): KeysSection[] {
  return KEYS_KINDS.map((kind) => ({
    kind,
    title: KEYS_KIND_TITLES[kind],
    rows: rows.filter((row) => row.kind === kind),
  })).filter((section) => section.rows.length > 0);
}

/** What is wrong with a row, as lines to read under it: its hotkey's
 *  problems first, each naming the keys or the name it is about. */
export function problemLines(row: KeysRow): string[] {
  const about = (on: 'alias' | 'hotkey') =>
    on === 'hotkey'
      ? formatAccelerator(row.hotkey ?? '')
      : `“${row.alias ?? ''}”`;
  return (['hotkey', 'alias'] as const).flatMap((on) =>
    row.problems
      .filter((problem) => problem.on === on)
      .map((problem) => `${about(on)}: ${problem.text}.`),
  );
}

/** Why a row's short name and hotkey don't work as it stands, or null. */
export function offNote(row: KeysRow): string | null {
  // A System Settings pane or option that a macOS update took away is kept,
  // in case a later one brings it back, so it says where it went rather
  // than that it is gone.
  if (row.missing) return 'Not in System Settings on this Mac.';
  if (!row.off) return null;
  if (row.kind === 'launcher') return 'The launcher is turned off.';
  return row.can.alias || row.can.hotkey
    ? 'Hidden or disabled in the launcher. Neither works until it is back.'
    : 'No longer on this Mac. Neither works until it is back.';
}

/** The change that removes all a row has, or null where nothing of it may
 *  be removed, or it has nothing. */
export function removal(row: KeysRow): KeysChange | null {
  if (!row.can.remove) return null;
  const change: KeysChange = {
    ...(row.alias !== undefined && { alias: null }),
    ...(row.hotkey !== undefined && { hotkey: null }),
  };
  return Object.keys(change).length > 0 ? change : null;
}

/** The change for a short name as typed, or null where it is the one the
 *  row has. An empty one removes it. */
export function aliasChange(row: KeysRow, typed: string): KeysChange | null {
  const alias = typed.trim();
  if (alias === (row.alias ?? '')) return null;
  return { alias: alias || null };
}

/** What a key pressed while a hotkey is recorded means. */
export type Recorded =
  /** A modifier alone, or a key no hotkey can have: keep listening. */
  | { kind: 'wait' }
  /** Esc: leave the hotkey as it is. */
  | { kind: 'cancel' }
  /** ⌫: the row is to have no hotkey. */
  | { kind: 'clear' }
  | { kind: 'hotkey'; accelerator: string };

/**
 * Reads a key pressed while a row's hotkey is recorded. Esc and ⌫ mean
 * what they say only with no modifier held, so ⌃⌫ can still be a hotkey;
 * ⌫ clears only where the row may lose its hotkey (`mayClear`).
 */
export function recordedKey(
  press: KeyPress & { key: string },
  mayClear: boolean,
): Recorded {
  const plain =
    !press.metaKey && !press.ctrlKey && !press.altKey && !press.shiftKey;
  if (plain && press.key === 'Escape') return { kind: 'cancel' };
  if (
    plain &&
    mayClear &&
    (press.key === 'Backspace' || press.key === 'Delete')
  ) {
    return { kind: 'clear' };
  }
  const accelerator = acceleratorFromKey(press);
  return accelerator ? { kind: 'hotkey', accelerator } : { kind: 'wait' };
}

/** What is said under a row while its hotkey is recorded. */
export const recordingNote = (mayClear: boolean) =>
  mayClear
    ? 'Press the new hotkey, with ⌘, ⌃ or ⌥. ⌫ removes it. Esc cancels.'
    : 'Press the new hotkey, with ⌘, ⌃ or ⌥. Esc cancels.';

/** The button that takes a hotkey offered for something used a lot. */
export const suggestionButton = ({ hotkey }: KeysSuggestion) =>
  `Use ${formatAccelerator(hotkey)}`;

/** What went wrong with a change, as lines to read under its row. */
export function errorLines(errors: KeysChanged['errors']): string[] {
  return [errors?.hotkey, errors?.alias]
    .filter((text): text is string => Boolean(text))
    .map((text) => `${text}.`);
}
