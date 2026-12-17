// SPDX-License-Identifier: GPL-3.0-or-later
// Captures, the launcher's list of every capture Offlane keeps: one whose
// card went before it was used can be opened, shown in Finder, sent to a
// tool, given to a recipe or deleted here, rather than waiting out the seven days. The core
// keeps the captures and deletes them; main lists them for the panel and
// carries out what is picked (../../main/capture/keptList.ts). Here is what
// needs neither: the ids of the command and the rows, the rows themselves
// and their words, the actions each offers, what is asked before deleting,
// and how long that question stands.
//
// A row names its capture by id alone: never its file.
//
// Pure: no Electron, Node or React here.
import { type Capture, isCaptureId } from 'offlane-core/shared/capture/types';
import type {
  ActionDescriptor,
  ActionId,
  LauncherItem,
} from 'offlane-core/shared/launcher/types';
import { sizeText } from 'offlane-core/shared/launcher/held';
import type { ListView } from 'offlane-core/shared/launcher/views';

import { recipeChoice, type TrayRecipe } from '../launcher/edgeTray';
import { captureOfWire } from './cardScreen';

/** The launcher's command that opens the list. It is the app's own, not
 *  the core's, so only the panel lists it, and main answers it. */
export const CAPTURES_COMMAND = {
  id: 'command:captures',
  title: 'Captures',
  keywords: ['captures', 'screenshots', 'recordings', 'delete capture'],
} as const;

/** The list's view, by the id the page keeps it under. */
export const CAPTURES_VIEW_ID = 'app:captures';

const ROW_PREFIX = 'kept-capture:';

/** The row at the end of the list that deletes every capture. */
export const DELETE_ALL_ID = `${ROW_PREFIX}all`;

/** A capture's row, by the capture's id. */
export const keptRowId = (id: string) => `${ROW_PREFIX}${id}`;

/** What a row's id names: a capture, by its id, or every one ('all');
 *  null for an id that isn't one of the list's rows. */
export function keptRowOf(itemId: unknown): string | 'all' | null {
  if (typeof itemId !== 'string' || !itemId.startsWith(ROW_PREFIX)) {
    return null;
  }
  if (itemId === DELETE_ALL_ID) return 'all';
  const id = itemId.slice(ROW_PREFIX.length);
  return isCaptureId(id) ? id : null;
}

/** Whether main answers this item itself: the command, or a row of the
 *  list. */
export const isKeptItem = (itemId: unknown): itemId is string =>
  itemId === CAPTURES_COMMAND.id || keptRowOf(itemId) !== null;

const PICTURE_PREFIX = 'kept-capture-picture:';

/** The key a picture's small copy is asked for by. */
export const keptPictureKey = (id: string) => `${PICTURE_PREFIX}${id}`;

/** The capture a picture's key names; null for any other key. */
export function keptPictureOf(key: unknown): string | null {
  if (typeof key !== 'string' || !key.startsWith(PICTURE_PREFIX)) return null;
  const id = key.slice(PICTURE_PREFIX.length);
  return isCaptureId(id) ? id : null;
}

// ---- The core's answer

/** The longest a recording is believed to last, in seconds. */
const MAX_SECONDS = 4 * 60 * 60;

/** The most captures listed: as many as the core keeps. */
const MOST = 500;

/** `capture.list`'s answer, checked: each capture that fits, newest first,
 *  as the core sent them. A recording keeps how long it lasts, where that
 *  is known. */
export function keptCapturesOf(answer: unknown): Capture[] {
  const listed =
    typeof answer === 'object' && answer !== null
      ? (answer as { captures?: unknown }).captures
      : null;
  if (!Array.isArray(listed)) return [];
  const seen = new Set<string>();
  const captures: Capture[] = [];
  for (const raw of listed.slice(0, MOST)) {
    const capture = captureOfWire(raw);
    if (!capture || seen.has(capture.id)) continue;
    seen.add(capture.id);
    const seconds = (raw as { seconds?: unknown }).seconds;
    captures.push(
      capture.kind === 'recording' &&
        typeof seconds === 'number' &&
        Number.isFinite(seconds) &&
        seconds >= 0 &&
        seconds <= MAX_SECONDS
        ? { ...capture, seconds }
        : capture,
    );
  }
  return captures;
}

// ---- Words

const DAY_MS = 86_400_000;

/** The first moment of the day a time is in, by this Mac's clock. */
const dayStart = (time: number) => {
  const at = new Date(time);
  return new Date(at.getFullYear(), at.getMonth(), at.getDate()).getTime();
};

const clock = (time: number) =>
  new Date(time).toLocaleTimeString('en-GB', {
    hour: '2-digit',
    minute: '2-digit',
  });

/** When a capture was taken, by this Mac's clock: "Today at 14:05",
 *  "Yesterday at 09:12", or "Mon 7 Dec at 10:00". One taken in the future
 *  (a clock put back) counts as today's. */
export function takenWhen(at: number, now: number): string {
  const today = dayStart(now);
  if (at >= today) return `Today at ${clock(at)}`;
  // A day back by the calendar, so a clock change doesn't move it.
  const yesterday = dayStart(today - DAY_MS / 2);
  if (at >= yesterday) return `Yesterday at ${clock(at)}`;
  const day = new Date(at).toLocaleDateString('en-GB', {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
  });
  return `${day.replace(',', '')} at ${clock(at)}`;
}

/** How long a recording lasts: "0:42", "12:05", "1:02:09". */
export function lastsFor(seconds: number): string {
  const whole = Math.max(0, Math.round(seconds));
  const two = (n: number) => String(n).padStart(2, '0');
  const hours = Math.floor(whole / 3600);
  const minutes = Math.floor((whole % 3600) / 60);
  const rest = whole % 60;
  return hours > 0
    ? `${hours}:${two(minutes)}:${two(rest)}`
    : `${minutes}:${two(rest)}`;
}

/** What a capture is of: "Picture of Safari", or "Recording" where the app
 *  isn't known. */
export const keptTitle = (capture: Capture) =>
  `${capture.kind === 'recording' ? 'Recording' : 'Picture'}${
    capture.app ? ` of ${capture.app}` : ''
  }`;

/** Its size, as the row shows it at its right: "2880 × 1800, 2.4 MB",
 *  with how long a recording lasts first where that is known, and the
 *  file's size last where main could read it: what a person weighs when
 *  choosing what to delete. */
export function keptSize(capture: Capture, bytes?: number): string {
  const pixels = `${capture.width} × ${capture.height}`;
  return [
    capture.seconds === undefined ? null : lastsFor(capture.seconds),
    pixels,
    bytes === undefined ? null : sizeText(bytes),
  ]
    .filter(Boolean)
    .join(', ');
}

/** The file sizes main read, in bytes, by capture id. */
export type KeptBytes = ReadonlyMap<string, number>;

/** What the list says with no captures in it. */
export const NO_CAPTURES_KEPT =
  'No captures kept. Captures are kept for 7 days.';

/** Said when a capture is deleted that had gone already. */
export const ALREADY_GONE = 'That capture was already gone.';

/** What is asked before one capture is deleted. */
export const DELETE_ONE_QUESTION = 'Delete this capture? It can’t be undone.';

/** What is asked before every capture is deleted, with how many there are. */
export const deleteAllQuestion = (count: number) =>
  count === 1
    ? 'Delete 1 capture? It can’t be undone.'
    : `Delete all ${count.toLocaleString('en-GB')} captures? They can’t be undone.`;

/** What is said once captures were deleted, and how many couldn't be. */
export function deletedText(deleted: number, failed: number): string {
  const count = (n: number) => n.toLocaleString('en-GB');
  const went =
    deleted === 1 ? 'Capture deleted' : `${count(deleted)} captures deleted`;
  if (failed === 0) return went;
  const stayed =
    failed === 1
      ? '1 capture couldn’t be deleted'
      : `${count(failed)} captures couldn’t be deleted`;
  return deleted === 0 ? stayed : `${went}. ${stayed}`;
}

// ---- Rows and actions

/** What can be done to a capture's row, the first being what ↵ does.
 *  Sending it to a tool holds it in the launcher, which then offers the
 *  tools and the person's recipes that take it, as a card's does. */
export const KEPT_ACTIONS: readonly ActionId[] = [
  'open',
  'reveal',
  'hold',
  'delete',
];

/** Each action of a row, as the ⌘K panel lists it and VoiceOver reads it. */
const ACTION_ENTRIES: Readonly<Partial<Record<ActionId, ActionDescriptor>>> = {
  open: { id: 'open', title: 'Open', group: 'main' },
  reveal: { id: 'reveal', title: 'Show in Finder', group: 'file' },
  hold: {
    id: 'hold',
    title: 'Send to a Tool',
    group: 'tools',
    keywords: ['tool'],
  },
  delete: {
    id: 'delete',
    title: 'Delete Capture',
    group: 'danger',
    destructive: true,
  },
};

/** Run Recipe, as a capture's card offers it: a sub-menu of the person's
 *  recipes that take the capture, each run by its own choice. None where
 *  no recipe takes it. */
export function keptRecipes(
  recipes: readonly TrayRecipe[],
): ActionDescriptor[] {
  if (recipes.length === 0) return [];
  return [
    {
      id: 'run',
      title: 'Run Recipe',
      group: 'tools',
      keywords: ['recipe'],
      submenu: recipes.map((recipe) => ({
        id: 'run',
        title: recipe.name,
        group: 'tools',
        choice: recipeChoice(recipe.id),
      })),
    },
  ];
}

/** The ⌘K panel's actions for a row: a capture's, with the recipes that
 *  take it after Send to a Tool, or the one at the end that deletes them
 *  all. */
export function keptActions(
  row: string | 'all',
  recipes: readonly TrayRecipe[] = [],
): ActionDescriptor[] {
  if (row === 'all') {
    return [
      {
        id: 'delete',
        title: 'Delete All Captures',
        group: 'danger',
        destructive: true,
      },
    ];
  }
  return KEPT_ACTIONS.flatMap((id) => {
    const entry = ACTION_ENTRIES[id];
    if (!entry) return [];
    return id === 'hold'
      ? [{ ...entry }, ...keptRecipes(recipes)]
      : [{ ...entry }];
  });
}

/** A capture's row: its picture (a recording has its icon in place of
 *  one), what it is of, when it was taken, and its size. */
export function keptRow(
  capture: Capture,
  now: number,
  bytes?: number,
): LauncherItem {
  return {
    id: keptRowId(capture.id),
    source: 'capture',
    title: keptTitle(capture),
    subtitle: takenWhen(capture.at, now),
    label: keptSize(capture, bytes),
    keywords: [capture.kind === 'recording' ? 'recording' : 'screenshot'],
    ...(capture.kind === 'picture' && {
      icon: { type: 'cached', key: keptPictureKey(capture.id) } as const,
    }),
    actions: [...KEPT_ACTIONS],
  };
}

/** The row at the end of the list that deletes every capture. */
export const deleteAllRow = (): LauncherItem => ({
  id: DELETE_ALL_ID,
  source: 'capture',
  title: 'Delete All Captures…',
  label: '',
  // Its ↵ asks before deleting every capture: said as such in the bar, not
  // as a delete's own words elsewhere.
  enter: 'Delete All Captures…',
  actions: ['delete'],
});

/** The list: every capture, newest first, then Delete All Captures… on its
 *  own. With none, it has no rows, and says why. */
export function keptView(
  captures: readonly Capture[],
  now: number,
  sizes: KeptBytes = new Map(),
): ListView {
  return {
    type: 'list',
    title: CAPTURES_COMMAND.title,
    searchPlaceholder: 'Search Captures…',
    empty: NO_CAPTURES_KEPT,
    sections:
      captures.length === 0
        ? []
        : [
            {
              title: CAPTURES_COMMAND.title,
              items: captures.map((capture) =>
                keptRow(capture, now, sizes.get(capture.id)),
              ),
            },
            { title: 'All Captures', items: [deleteAllRow()] },
          ],
  };
}

/** What VoiceOver reads for a row of the list, given the row's own words;
 *  undefined for any other row, which is read as it is drawn. */
export function keptRowSpoken(
  item: Pick<LauncherItem, 'id' | 'title' | 'subtitle' | 'label'>,
): string | undefined {
  const row = keptRowOf(item.id);
  if (row === null) return undefined;
  if (row === 'all') return item.title.replace(/…$/, '');
  return [item.title, item.subtitle, item.label?.replaceAll('×', 'by')]
    .filter(Boolean)
    .join(', ');
}

// ---- Asking first

/** How long a question asked stands: the person reads it in a dialog, so
 *  longer than the launcher's own ↵ again. */
export const ASK_MS = 60_000;

/** A question asked before deleting: of which row, and, for every capture,
 *  which ones were counted in it. */
export interface Asked {
  row: string | 'all';
  ids: readonly string[];
  at: number;
}

/** Whether a delete of `row` at `now` is the answer to the question asked,
 *  rather than one to ask. */
export const answers = (
  asked: Asked | null,
  row: string | 'all',
  now: number,
): asked is Asked =>
  asked !== null &&
  asked.row === row &&
  now >= asked.at &&
  now - asked.at <= ASK_MS;
