// What the Classic launcher draws now that the main results never list
// files: the end of the main results (System Settings' options, then the
// rows that use what was typed some other way, shown with the first answer
// and never waiting on a file search), the files view's heading and its
// empty line, and what follows a choice in the view that asks for access to
// files. They follow the core's own order (offlane-core's
// src/launcher/ordered.ts), so both launchers list the same rows. Pure: no
// Electron, Node or React imports.
import type {
  FileAccessAnswer,
  FileAccessChoice,
  FileAccessView,
} from 'offlane-core/shared/launcher/fileAccess';
import { checkFileAccessChoice } from 'offlane-core/shared/launcher/fileAccess';
import { parseFileFilters } from 'offlane-core/shared/launcher/fileFilters';
import { parseScope } from 'offlane-core/shared/launcher/query';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';
import type { LauncherTopic } from 'offlane-core/shared/core/launcherApi';

/**
 * The view that asks for access to files: a choice from the page, and what
 * the core says once its wait for Full Disk Access ends by itself. The
 * second is the core's own topic, sent on to the page as it comes.
 */
export const FILE_ACCESS_IPC = {
  choose: 'launcher:file-access-choose',
  answer: 'launcher:file-access' satisfies LauncherTopic,
} as const;

/** A choice as the page sent it, which is untrusted: null for anything
 *  that isn't one of the view's buttons. */
export const fileAccessRequest = (
  choice: unknown,
): { choice: FileAccessChoice } | null => {
  const checked = checkFileAccessChoice(choice);
  return checked ? { choice: checked } : null;
};

/** The most of System Settings' options listed among the results, as the
 *  core lists them: there are thousands, so only the best few. */
export const SETTING_ROWS = 5;

/** A heading and its rows, as the list draws them. */
export interface Section {
  heading: string;
  items: LauncherItem[];
}

/**
 * The main results for something typed, in the core's order: anything that
 * asks for permission, the timer, the calculator's answer, what matched,
 * then a few of System Settings' options not already listed, then the rows
 * that use what was typed some other way (Search in Files first). Files are
 * never among them, and the last rows never wait for anything: they come
 * with the first answer, whatever else matched.
 */
export function searchSections({
  allow,
  timer,
  calc,
  hits,
  settings,
  fallbacks,
  text,
}: {
  allow: LauncherItem[];
  timer: LauncherItem | null;
  calc: LauncherItem | null;
  hits: LauncherItem[];
  settings: readonly LauncherItem[];
  /** Already arranged as Settings › Launcher orders and hides them. */
  fallbacks: LauncherItem[];
  /** What was typed, without a scope. */
  text: string;
}): Section[] {
  const listed = new Set(hits.map(({ id }) => id));
  return [
    { heading: 'Permission Needed', items: allow },
    { heading: 'Timer', items: timer ? [timer] : [] },
    { heading: 'Calculator', items: calc ? [calc] : [] },
    { heading: 'Results', items: hits },
    {
      heading: 'System Settings',
      items: settings
        .filter(({ id }) => !listed.has(id))
        .slice(0, SETTING_ROWS),
    },
    { heading: `Use “${text.trim()}” with…`, items: fallbacks },
  ];
}

/** What is typed in the files view, its filters (kind:, date:, in:) taken
 *  out: the words a file's name is looked for by. */
const fileWords = (query: string, clipboard: boolean): string =>
  parseFileFilters(parseScope(query, { clipboard }).text, '/').text.trim();

/** The files view's heading: what was found, or with no words typed, the
 *  index's newest files. */
export const filesHeading = (query: string, clipboard: boolean): string =>
  fileWords(query, clipboard) ? 'Files' : 'Recent Files';

/** The line shown where a search found nothing, as the core says it. */
export function emptyLine(query: string, clipboard: boolean): string {
  const { scope } = parseScope(query, { clipboard });
  if (scope !== 'files') return 'No results';
  const words = fileWords(query, clipboard);
  if (words.length >= 2) return 'No results';
  return words ? 'Type part of a file’s name' : 'No recent files';
}

/** What the page does once a choice in the access view is answered, or
 *  the core's wait for access ends. */
export type AfterFileAccess =
  /** Search the files view again: the index has started, so its files
   *  show; or the view has changed (waiting for access, or no longer), and
   *  the core's answer for the files view carries it as it is now, so the
   *  page keeps no copy of its own that could fall behind. */
  | { kind: 'search' }
  /** Back to the main results, with the words that were typed. */
  | { kind: 'back'; query: string };

/** What follows `answer`, for what is typed now. */
export function afterFileAccess(
  answer: FileAccessAnswer,
  query: string,
  clipboard: boolean,
): AfterFileAccess {
  if (answer.next === 'back') {
    return { kind: 'back', query: parseScope(query, { clipboard }).text };
  }
  return { kind: 'search' };
}

/** Which of the access view's buttons a key presses, if any: each button
 *  says its own keys (↵ for the first, Esc for the last). */
export function accessKeyChoice(
  view: FileAccessView,
  key: string,
): FileAccessChoice | null {
  const symbol = key === 'Enter' ? '↵' : key === 'Escape' ? 'Esc' : null;
  if (!symbol) return null;
  return (
    view.buttons.find(({ keys }) => keys?.includes(symbol))?.choice ?? null
  );
}
