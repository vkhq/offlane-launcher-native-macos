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

/**
 * The types a drag may give the files that are documents by their names,
 * by extension: writing, slides, sheets, books and notebooks. The core
 * names only the extensions (fileKindOf) and has no list of types, so they
 * are kept here, one entry for each of its extensions; a test fails when
 * the two differ.
 */
export const DOCUMENT_TYPES: Readonly<Record<string, readonly string[]>> = {
  docx: [
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  ],
  dotx: [
    'application/vnd.openxmlformats-officedocument.wordprocessingml.template',
  ],
  doc: ['application/msword'],
  odt: ['application/vnd.oasis.opendocument.text'],
  rtf: ['application/rtf', 'text/rtf'],
  txt: ['text/plain'],
  md: ['text/markdown', 'text/x-markdown'],
  markdown: ['text/markdown', 'text/x-markdown'],
  html: ['text/html'],
  htm: ['text/html'],
  epub: ['application/epub+zip'],
  mobi: ['application/x-mobipocket-ebook'],
  fb2: ['application/x-fictionbook+xml'],
  xps: ['application/vnd.ms-xpsdocument'],
  oxps: ['application/oxps'],
  cbz: ['application/vnd.comicbook+zip', 'application/x-cbz'],
  cbt: ['application/x-cbt'],
  pptx: [
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  ],
  ppt: ['application/vnd.ms-powerpoint'],
  odp: ['application/vnd.oasis.opendocument.presentation'],
  xlsx: ['application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],
  xlsm: ['application/vnd.ms-excel.sheet.macroenabled.12'],
  xls: ['application/vnd.ms-excel'],
  ods: ['application/vnd.oasis.opendocument.spreadsheet'],
  csv: ['text/csv'],
  tsv: ['text/tab-separated-values'],
  ipynb: ['application/x-ipynb+json'],
  rst: ['text/x-rst'],
  org: ['text/x-org'],
  tex: ['application/x-tex', 'text/x-tex'],
};

/** Every type above, for looking one up. */
const documentTypes: ReadonlySet<string> = new Set(
  Object.values(DOCUMENT_TYPES).flat(),
);

/** A file's kind by its type, as a drag tells it before it is dropped; null
 *  where that can't tell: a folder has no type, nor do many files. */
export function kindOfType(type: string): FileKind | null {
  if (type.startsWith('video/')) return 'video';
  if (type.startsWith('audio/')) return 'audio';
  if (type.startsWith('image/')) return 'image';
  if (type === 'application/pdf') return 'pdf';
  // Types are named in any case: Excel's own has capitals in it.
  if (documentTypes.has(type.toLowerCase())) return 'document';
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

/**
 * The types a drag may give files that are no document, by extension, for
 * a tool that takes them by name all the same: JSON, which Convert
 * Spreadsheet reads.
 */
export const OTHER_NAMED_TYPES: Readonly<Record<string, readonly string[]>> = {
  json: ['application/json'],
};

/** Each extension above, by its type, the first where several share one
 *  (Markdown's). */
const extensionByType: ReadonlyMap<string, string> = new Map(
  Object.entries({ ...OTHER_NAMED_TYPES, ...DOCUMENT_TYPES })
    .flatMap(([ext, types]) => types.map((type) => [type, ext] as const))
    .reverse(),
);

/**
 * A name for each file being dragged, by its type ("dragged.xlsx"), in the
 * order kindsOfDrag gives their kinds; '' where the type says no extension.
 * Its real name isn't known until it is dropped, but its extension is all
 * a tool that takes some extensions, or reads only some documents, asks of
 * it.
 */
export function namesOfDrag(
  items: readonly { kind: string; type: string }[],
): string[] {
  return items
    .filter(({ kind }) => kind === 'file')
    .map(({ type }) => {
      const ext = extensionByType.get(type.toLowerCase());
      return ext ? `dragged.${ext}` : '';
    });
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
