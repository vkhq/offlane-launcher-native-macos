// What is dropped on the launcher: files, a link or text, and, while it is
// still being dragged, what kinds of files they are. No Electron, Node or
// React imports, so the page and the unit tests load it.
import type { FileKind } from 'offlane-core/shared/fileKinds';
import { asWebLink } from 'offlane-core/shared/launcher/urls';

/** The longest text put in the search field: as long as a search may be. */
export const MAX_FIELD_TEXT = 1000;

/** What a drop carries, as the page sees it. */
export interface DropFacts {
  /** How many files, and how many of them are anywhere on this Mac. */
  files: number;
  found: number;
  uriList: string;
  text: string;
}

export type Dropped =
  | { kind: 'files' }
  | { kind: 'link'; url: string }
  | { kind: 'text'; text: string }
  /** A file some app is still to write: there is no file yet. */
  | { kind: 'promise' }
  | { kind: 'nothing' };

/** The first web link in a list of addresses, as a drag carries one: a line
 *  each, with remarks after #. */
export function linkInList(list: string): string | null {
  for (const line of list.slice(0, 64 * 1024).split(/\r?\n/)) {
    if (!line || line.startsWith('#')) continue;
    const link = asWebLink(line);
    if (link) return link;
  }
  return null;
}

/** Text as it goes in the search field: one line, and not too much of it. */
export const fieldText = (text: string): string =>
  text
    .slice(0, MAX_FIELD_TEXT * 2)
    .replace(/\s*[\r\n\p{Zl}\p{Zp}]+\s*/gu, ' ')
    .trim()
    .slice(0, MAX_FIELD_TEXT);

/** What a drop is. Files first; a picture dragged from a web page comes with
 *  its address, and is a link. */
export function classifyDrop(facts: DropFacts): Dropped {
  if (facts.found > 0) return { kind: 'files' };
  const url = linkInList(facts.uriList) ?? asWebLink(facts.text);
  if (url) return { kind: 'link', url };
  if (facts.files > 0) return { kind: 'promise' };
  const text = fieldText(facts.text);
  return text ? { kind: 'text', text } : { kind: 'nothing' };
}

/** Said of a drop with no file to it yet. */
export const PROMISE_NOTE = 'Save it to a folder first, then drop it here.';

/** A file's kind by its type, as a drag tells it before it is dropped; null
 *  where that can't tell: a folder has no type, nor do many files. */
export function kindOfType(type: string): FileKind | null {
  if (type.startsWith('video/')) return 'video';
  if (type.startsWith('audio/')) return 'audio';
  if (type.startsWith('image/')) return 'image';
  if (type === 'application/pdf') return 'pdf';
  return type ? 'file' : null;
}

/** The kinds of what is being dragged; null when they can't be told, or it
 *  isn't files. */
export function kindsOfDrag(
  items: readonly { kind: string; type: string }[],
): FileKind[] | null {
  const files = items.filter(({ kind }) => kind === 'file');
  if (files.length === 0) return null;
  const kinds = files.map(({ type }) => kindOfType(type));
  return kinds.every((kind) => kind !== null) ? kinds : null;
}

/** How far the list scrolls as something is dragged near its top or bottom,
 *  a look at a time; 0 elsewhere in it. */
export function edgeScroll(y: number, top: number, bottom: number): number {
  const EDGE = 36;
  const STEP = 12;
  if (y < top || y > bottom) return 0;
  if (y < top + EDGE) return -STEP;
  if (y > bottom - EDGE) return STEP;
  return 0;
}
