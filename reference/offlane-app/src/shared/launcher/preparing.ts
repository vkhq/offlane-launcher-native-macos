// SPDX-License-Identifier: GPL-3.0-or-later
// "Preparing Offlane…": the line the Classic launcher shows first in its main
// results while Offlane's file index looks through the person's files, with
// how many are listed so far. The core decides when there is one and says it
// in its search answer (offlane-core/shared/launcher/fileIndex.ts); here is
// only where the page draws it, and when it asks again for the count. It is
// a status, not a result: it is never one of the rows that can be chosen,
// so the arrow keys, ↵ and ⌘K never reach it. Pure: no Electron, Node or
// React imports.
import {
  listingNote,
  PREPARING_TITLE,
  type PreparingItem,
  preparingLine,
} from 'offlane-core/shared/launcher/fileIndex';
import type { Scope } from 'offlane-core/shared/launcher/query';

/** Main's word to the panel's page. */
export const PREPARING_IPC = {
  /** The launcher's settings changed, the file index's progress among them.
   *  Nothing comes with it, as the settings name the person's folders: the
   *  page only searches again, for the line's new count, or for it to go. */
  changed: 'launcher:preparing-changed',
} as const;

/** The most files a count is believed up to; more is a broken answer. */
const MOST_FILES = 1e9;

/** The line as the page draws it. */
export interface PreparingRow {
  title: string;
  line: string;
}

/**
 * The status in a search answer, if it is one: a whole count of files
 * listed so far. Anything else, or none, is no status, so a broken answer
 * shows nothing rather than a wrong count.
 */
export function preparingOf(answer: unknown): PreparingItem | null {
  if (typeof answer !== 'object' || answer === null) return null;
  const preparing = (answer as { preparing?: unknown }).preparing;
  if (typeof preparing !== 'object' || preparing === null) return null;
  const { files } = preparing as { files?: unknown };
  return typeof files === 'number' &&
    Number.isInteger(files) &&
    files >= 0 &&
    files <= MOST_FILES
    ? { files }
    : null;
}

/** What the list shows besides the main results, which leave no room for
 *  the line: a scope typed, files held or a tool picked first, a view
 *  open, or a drag over the panel. */
export interface ListShowing {
  scope: Scope | null;
  held: boolean;
  toolFirst: boolean;
  view: boolean;
  dropping: boolean;
}

/** Whether the list shows the main results, with or without a query. */
const mainResults = (showing: ListShowing): boolean =>
  showing.scope === null &&
  !showing.held &&
  !showing.toolFirst &&
  !showing.view &&
  !showing.dropping;

/**
 * The line to draw first, above the main results, while the index looks:
 * never in the files view, which has its own "Listing your files…" line,
 * nor over anything else the list shows. Null once the answer has none.
 */
export function preparingRow(
  preparing: PreparingItem | null,
  showing: ListShowing,
): PreparingRow | null {
  if (!preparing || !mainResults(showing)) return null;
  return { title: PREPARING_TITLE, line: preparingLine(preparing.files) };
}

// The files view's line while the first look runs, as the core words it,
// around its count: "Listing your files… 48,210 so far".
const [LISTING_BEFORE, LISTING_AFTER] = listingNote(0).split('0');

/**
 * Whether a line the core put above the files view says how far the first
 * look is. Its count goes up as the look goes on, and the line goes when
 * it ends, so the files under it are asked for again as the core says so.
 */
export function isListingNote(note: string | undefined): boolean {
  if (!note) return false;
  const count = note.slice(
    LISTING_BEFORE.length,
    note.length - LISTING_AFTER.length,
  );
  return (
    note.startsWith(LISTING_BEFORE) &&
    note.endsWith(LISTING_AFTER) &&
    /^\d[\d,]*$/.test(count)
  );
}

/**
 * Whether the page asks again when the core says the settings changed:
 * while the panel shows the main results, where the line may come, change
 * or go; and while the files view says how far the first look is, so its
 * count and its files move with the look, and the line goes when it ends.
 * A hidden panel searches afresh as it shows; nothing else the list shows
 * changes with the look, so it isn't searched again for it.
 */
export const searchesOnChange = (
  shown: boolean,
  showing: ListShowing,
  /** The line drawn above the files view, if there is one. */
  filesNote?: string,
): boolean =>
  shown &&
  (mainResults(showing) ||
    (isListingNote(filesNote) && !showing.view && !showing.dropping));
