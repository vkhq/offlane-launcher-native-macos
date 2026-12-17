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
import { settleSettingRows } from 'offlane-core/shared/launcher/settingsSearch';
import type { PhraseSection } from 'offlane-core/shared/launcher/systemPhrases';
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
 * asks for permission, the rows for a phrase that names one of the Mac's
 * commands under the phrase's own title and in the core's order, the timer, the calculator's answer, what matched,
 * then a few of System Settings' options not already listed, then the rows
 * that use what was typed some other way (Search in Files first). Files are
 * never among them, and the last rows never wait for anything: they come
 * with the first answer, whatever else matched. As in the core, a pane
 * listed by hand that is found only by its words ("night shift" finds
 * Displays) leaves the results for the System Settings section, after the
 * options whose title holds what is typed, so both launchers order these
 * rows the same; nothing moves where no option's title holds it.
 */
export function searchSections({
  allow,
  phrase,
  timer,
  calc,
  hits,
  settings,
  fallbacks,
  text,
  keep,
}: {
  allow: LauncherItem[];
  /** Left out where a quicklink's alias was typed, as the core leaves it
   *  out. */
  phrase?: PhraseSection | null;
  timer: LauncherItem | null;
  calc: LauncherItem | null;
  hits: LauncherItem[];
  settings: readonly LauncherItem[];
  /** Already arranged as Settings › Launcher orders and hides them. */
  fallbacks: LauncherItem[];
  /** What was typed, without a scope. */
  text: string;
  /** The row whose alias was typed whole, which stays first among the
   *  results whatever it is. */
  keep?: string;
}): Section[] {
  const listed = new Set(hits.map(({ id }) => id));
  const { results, options } = settleSettingRows(
    text,
    hits,
    settings.filter(({ id }) => !listed.has(id)).slice(0, SETTING_ROWS),
    keep,
  );
  return [
    { heading: 'Permission Needed', items: allow },
    ...(phrase ? [{ heading: phrase.title, items: [...phrase.items] }] : []),
    { heading: 'Timer', items: timer ? [timer] : [] },
    { heading: 'Calculator', items: calc ? [calc] : [] },
    { heading: 'Results', items: results },
    { heading: 'System Settings', items: options },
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

/**
 * Whether the search field takes the keys back: after any answer about
 * access (a button pressed, or the core's wait ending by itself), as the
 * button pressed may be gone, or the person's next keys are for the
 * files; and when the view closes, whatever closed it. Not while the view
 * stays with nothing answered, so ⇥ to its buttons is left alone.
 */
export const fieldTakesKeys = (
  /** Whether the view was drawn before, and is now. */
  shown: { before: boolean; now: boolean },
  answered: boolean,
): boolean => answered || (shown.before && !shown.now);

/** Something that bears on whether Kept Open is the access wait's. */
export type KeptOpenEvent =
  /** An answer about access: to the person's choice (with whether Kept
   *  Open was on before it), or the core's wait ending by itself. */
  | {
      kind: 'answer';
      choice: FileAccessChoice | null;
      keptBefore: boolean;
      answer: FileAccessAnswer;
    }
  /** The view that asks for access is no longer drawn. */
  | { kind: 'closed' }
  /** Kept Open was turned on or off: by the person, or as the panel hid. */
  | { kind: 'keptOpen'; on: boolean };

/**
 * Whether Kept Open is on only for the wait for Full Disk Access, and
 * whether to turn it off now. Allow Full Disk Access keeps the panel open
 * while the person is in System Settings; once access is given, another
 * choice is made, the wait ends, or the view closes, it is turned off
 * again. If the person had it on before, or turns it off and on again
 * meanwhile, it is theirs, and left as it is.
 */
export function waitKeptOpen(
  byWait: boolean,
  event: KeptOpenEvent,
): { byWait: boolean; turnOff: boolean } {
  switch (event.kind) {
    case 'answer': {
      const { answer } = event;
      if (
        event.choice === 'fullDisk' &&
        answer.next === 'view' &&
        answer.view.waiting
      ) {
        return { byWait: byWait || !event.keptBefore, turnOff: false };
      }
      // Still waiting, though told so again: nothing changes.
      if (answer.next === 'view' && answer.view.waiting) {
        return { byWait, turnOff: false };
      }
      return { byWait: false, turnOff: byWait };
    }
    case 'closed':
      return { byWait: false, turnOff: byWait };
    case 'keptOpen':
      return { byWait: byWait && event.on, turnOff: false };
  }
}
