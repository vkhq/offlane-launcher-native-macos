// SPDX-License-Identifier: GPL-3.0-or-later
// The Recordings Library, as the main window's page and the app's main
// speak of it. The core keeps the library (which files are recordings,
// their order, the edits and where they are saved); the page lists what
// the core answers, and names a recording by its id, never by where it is.
// What is here is what only a face decides: what the page may ask, how the
// list on screen follows an answer, where the marks of a selection go, and
// the words.
//
// No Electron, Node or React here: both sides load it.
import {
  cutOutPlan,
  type EditPlan,
  type LibraryPage,
  type LibraryRecording,
  LIBRARY_PAGE,
  MAX_LIBRARY_PAGE,
  MAX_MICROPHONE_TEXT,
  type Microphone,
  nameForTitle,
  newestFirst,
  RECORDING_EXTENSION,
  splitPlan,
  type Stretch,
  trimPlan,
} from 'offlane-core/shared/recordings/library';
import type { SavedFile } from 'offlane-core/shared/types';

export const RECORDINGS_IPC = {
  state: 'recordings:state',
  chooseFolder: 'recordings:choose-folder',
  setMicrophone: 'recordings:set-microphone',
  list: 'recordings:list',
  rename: 'recordings:rename',
  trim: 'recordings:trim',
  cutOut: 'recordings:cut-out',
  split: 'recordings:split',
  keep: 'recordings:keep',
  waveform: 'recordings:waveform',
  file: 'recordings:file',
  transcribe: 'recordings:transcribe',
} as const;

/** What the page is told of the library's settings: the folder as words to
 *  show ("~/Music/Recordings"), and the microphone recorded from last. */
export type LibraryView = {
  folder: string | null;
  microphone: Microphone | null;
};

/** What keeping a take answers: the recording it became, or, where it
 *  couldn't be made, the take itself, so that it isn't lost, and why. */
export type KeptTake =
  | { kept: true; recording: LibraryRecording }
  | { kept: false; take: SavedFile; problem: string };

/** A recording handed to the tool that writes it down as text. */
export type TranscribeRequest = { tool: string; file: SavedFile };

/** `window.recordings`: the Recordings Library. */
export interface RecordingsApi {
  state(): Promise<LibraryView>;
  /** Shows the folder dialog; null when the person chose nothing. */
  chooseFolder(): Promise<LibraryView | null>;
  setMicrophone(microphone: Microphone | null): Promise<LibraryView>;
  /** One page of the library, newest first: the first, or the one after
   *  the `cursor` an earlier page gave. */
  list(cursor: string | null): Promise<LibraryPage>;
  rename(id: string, title: string): Promise<LibraryRecording>;
  /** Each edit makes new recordings and leaves the one it was made from. */
  trim(id: string, start: number, end: number): Promise<LibraryRecording[]>;
  cutOut(id: string, start: number, end: number): Promise<LibraryRecording[]>;
  split(id: string, at: number): Promise<LibraryRecording[]>;
  /** Keeps a finished take, by the id it was recorded under. */
  keep(take: string): Promise<KeptTake>;
  /** How loud it is along its length, as WAVE_PEAKS peaks from 0 to 1. */
  waveform(id: string): Promise<number[] | null>;
  /** The recording as a file the page can play, named by a token. */
  file(id: string): Promise<SavedFile>;
  transcribe(id: string): Promise<TranscribeRequest>;
}

/** How many peaks a recording's waveform is asked for in: enough for the
 *  editor's width, and one read serves the list's small one too. */
export const WAVE_PEAKS = 240;

/** How many bars a row of the list draws its waveform in. */
export const ROW_BARS = 48;

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

/** The longest id, cursor and title a page may send; the core's own are
 *  far shorter, and it checks each again. */
const MAX_ID = 128;
const MAX_CURSOR = 1024;
const MAX_TYPED = 1000;

/** The longest recording an edit may name a time in: a week. */
const MAX_SECONDS = 7 * 24 * 60 * 60;

/** Thrown for a request no page of ours sends. */
const invalid = () => new Error('Invalid request');

function idOf(raw: unknown): string {
  if (typeof raw !== 'string' || raw === '' || raw.length > MAX_ID) {
    throw invalid();
  }
  return raw;
}

function secondsOf(raw: unknown): number {
  if (
    typeof raw !== 'number' ||
    !Number.isFinite(raw) ||
    raw < 0 ||
    raw > MAX_SECONDS
  ) {
    throw invalid();
  }
  return raw;
}

/** The params of a method that takes a recording's (or a take's) id. */
export const idParams = (id: unknown) => ({ id: idOf(id) });

/** A page of the list: the core's usual size, never one the page names. */
export function listParams(cursor: unknown) {
  if (cursor !== null && (typeof cursor !== 'string' || cursor === '')) {
    throw invalid();
  }
  if (typeof cursor === 'string' && cursor.length > MAX_CURSOR) throw invalid();
  return { cursor, limit: Math.min(LIBRARY_PAGE, MAX_LIBRARY_PAGE) };
}

export function renameParams(id: unknown, title: unknown) {
  if (typeof title !== 'string' || title.length > MAX_TYPED) throw invalid();
  return { id: idOf(id), title };
}

/** Trim's and Cut Out's params: a recording, and a stretch of it. */
export const rangeParams = (id: unknown, start: unknown, end: unknown) => ({
  id: idOf(id),
  start: secondsOf(start),
  end: secondsOf(end),
});

export const splitParams = (id: unknown, at: unknown) => ({
  id: idOf(id),
  at: secondsOf(at),
});

export const waveformParams = (id: unknown) => ({
  id: idOf(id),
  count: WAVE_PEAKS,
});

/** A microphone a page or the core named, or null for the Mac's own
 *  choice; anything else is refused. */
function microphoneOf(raw: unknown): Microphone | null {
  if (raw === null) return null;
  if (!isRecord(raw)) throw invalid();
  const { id, label } = raw;
  if (
    typeof id !== 'string' ||
    typeof label !== 'string' ||
    id === '' ||
    id.length > MAX_MICROPHONE_TEXT ||
    label.length > MAX_MICROPHONE_TEXT
  ) {
    throw invalid();
  }
  return { id, label };
}

export const microphoneParams = (raw: unknown) => ({
  microphone: microphoneOf(raw),
});

/** A folder as the page shows it: under the person's home, from "~". */
export function folderWords(folder: string, home: string): string {
  const base = home.endsWith('/') ? home.slice(0, -1) : home;
  if (base === '') return folder;
  if (folder === base) return '~';
  return folder.startsWith(`${base}/`)
    ? `~${folder.slice(base.length)}`
    : folder;
}

/**
 * What the page is told of the core's answer about the library's settings.
 * A damaged answer gives no folder and no microphone, never an error: the
 * page then asks for a folder, as it does before one is chosen.
 */
export function libraryView(answer: unknown, home: string): LibraryView {
  const state = isRecord(answer) ? answer : {};
  const { folder } = state;
  let microphone: Microphone | null = null;
  try {
    microphone = microphoneOf(state.microphone ?? null);
  } catch {
    // Left as the Mac's own choice.
  }
  return {
    folder:
      typeof folder === 'string' && folder !== ''
        ? folderWords(folder, home)
        : null,
    microphone,
  };
}

/** The folder in the core's answer, for the dialog to open at. */
export const folderOf = (answer: unknown): string | null =>
  isRecord(answer) && typeof answer.folder === 'string' && answer.folder !== ''
    ? answer.folder
    : null;

/** The list as the page holds it: the pages read so far, in order. */
export type Listed = {
  recordings: LibraryRecording[];
  total: number;
  /** The cursor of the next page; null once the last is read. */
  next: string | null;
};

export const NOTHING_LISTED: Listed = { recordings: [], total: 0, next: null };

const orderOf = ({ title, modified }: LibraryRecording) => ({
  name: `${title}${RECORDING_EXTENSION}`,
  modified,
});

/** In the library's order, newest first, each recording once: of two
 *  with one id, the later in `recordings` is the one kept. */
function ordered(recordings: readonly LibraryRecording[]) {
  const byId = new Map(recordings.map((each) => [each.id, each]));
  return [...byId.values()].sort((a, b) => newestFirst(orderOf(a), orderOf(b)));
}

/** The list after a page arrived: the first page starts it again, a later
 *  one goes after what is held. */
export function withPage(
  held: Listed,
  page: Pick<LibraryPage, 'recordings' | 'total' | 'next'>,
  first: boolean,
): Listed {
  return {
    recordings: ordered(
      first ? page.recordings : [...held.recordings, ...page.recordings],
    ),
    total: page.total,
    next: page.next,
  };
}

/**
 * The list after recordings were made (a take kept, an edit): each goes
 * where the library's order puts it. One older than everything held, while
 * pages are still to come, is left for its own page to bring, so the list
 * never shows a recording out of its place.
 */
export function withMade(
  held: Listed,
  made: readonly LibraryRecording[],
): Listed {
  const known = new Set(held.recordings.map(({ id }) => id));
  const added = made.filter(({ id }) => !known.has(id));
  const last = held.recordings.at(-1);
  const shown = made.filter(
    (each) =>
      held.next === null ||
      last === undefined ||
      newestFirst(orderOf(each), orderOf(last)) <= 0,
  );
  return {
    recordings: ordered([...held.recordings, ...shown]),
    total: held.total + added.length,
    next: held.next,
  };
}

/** The list after one was renamed: it keeps its id and its place by time. */
export const withRenamed = (
  held: Listed,
  recording: LibraryRecording,
): Listed => ({
  ...held,
  recordings: ordered(
    held.recordings.map((each) =>
      each.id === recording.id ? recording : each,
    ),
  ),
});

/** "3 Recordings", or "50 of 312 Recordings" while more are to come. */
export function countWords(shown: number, total: number): string {
  const noun = total === 1 ? 'Recording' : 'Recordings';
  return shown < total ? `${shown} of ${total} ${noun}` : `${total} ${noun}`;
}

/** What is wrong with a typed name, in the core's words, or null. */
export function titleProblem(typed: string): string | null {
  const named = nameForTitle(typed);
  return 'problem' in named ? named.problem : null;
}

/** The start and end a person marked on a recording, in seconds. */
export type Marks = { start: number | null; end: number | null };

export const NO_MARKS: Marks = { start: null, end: null };

/** Marks the start at `at`; an end at or before it no longer makes a
 *  stretch, and goes. */
export const markStart = (marks: Marks, at: number): Marks => ({
  start: at,
  end: marks.end !== null && marks.end > at ? marks.end : null,
});

/** Marks the end at `at`; a start at or after it goes. */
export const markEnd = (marks: Marks, at: number): Marks => ({
  start: marks.start !== null && marks.start < at ? marks.start : null,
  end: at,
});

/** The stretch between the marks, once both are set. */
export const selectionOf = (marks: Marks): Stretch | null =>
  marks.start !== null && marks.end !== null && marks.end > marks.start
    ? { from: marks.start, to: marks.end }
    : null;

/** Said for Trim and Cut Out until both marks are set. */
export const NO_SELECTION = 'Mark a start and an end first.';

/** Why each edit can't be made as things stand, in words; null where it
 *  can. The core makes the same checks again when asked. */
export type EditOffers = {
  trim: string | null;
  cutOut: string | null;
  split: string | null;
};

const problemOf = (plan: EditPlan) => ('problem' in plan ? plan.problem : null);

export function editOffers(
  duration: number | null,
  playhead: number,
  marks: Marks,
): EditOffers {
  const chosen = selectionOf(marks);
  return {
    trim: chosen
      ? problemOf(trimPlan(duration, chosen.from, chosen.to))
      : NO_SELECTION,
    cutOut: chosen
      ? problemOf(cutOutPlan(duration, chosen.from, chosen.to))
      : NO_SELECTION,
    split: problemOf(splitPlan(duration, playhead)),
  };
}

/** The playhead moved by `by` seconds, kept within the recording. */
export const stepped = (at: number, by: number, duration: number): number =>
  Math.min(Math.max(0, at + by), Math.max(0, duration));

/** How far through `at` is, from 0 to 1; 0 for a length not known. */
export const shareOf = (at: number, duration: number | null): number =>
  duration && duration > 0 ? Math.min(1, Math.max(0, at / duration)) : 0;

/** `peaks` as `count` bars, each the loudest of the peaks under it, so a
 *  short sound in a long recording still shows. */
export function fewerPeaks(peaks: readonly number[], count: number): number[] {
  if (count <= 0) return [];
  if (peaks.length <= count) return [...peaks];
  return Array.from({ length: count }, (_, bar) => {
    const from = Math.floor((bar * peaks.length) / count);
    const to = Math.max(
      from + 1,
      Math.floor(((bar + 1) * peaks.length) / count),
    );
    return Math.max(0, ...peaks.slice(from, to));
  });
}

/** A length as a clock: "0:07", "12:40", "1:02:05"; "–:––" where the file
 *  doesn't say. */
export function lengthWords(duration: number | null): string {
  if (duration === null || !Number.isFinite(duration) || duration < 0) {
    return '–:––';
  }
  const whole = Math.round(duration);
  const hours = Math.floor(whole / 3600);
  const minutes = Math.floor((whole % 3600) / 60);
  const seconds = String(whole % 60).padStart(2, '0');
  return hours > 0
    ? `${hours}:${String(minutes).padStart(2, '0')}:${seconds}`
    : `${minutes}:${seconds}`;
}

/** A moment in a recording to a tenth of a second, as marks are shown:
 *  "0:07.3". */
export function momentWords(seconds: number): string {
  const tenths = Math.max(0, Math.round(seconds * 10));
  const minutes = Math.floor(tenths / 600);
  const rest = tenths % 600;
  return `${minutes}:${String(Math.floor(rest / 10)).padStart(2, '0')}.${rest % 10}`;
}

/** What the marks say: "Selection: 0:05.0 to 0:12.5", or what to do. */
export function marksWords(marks: Marks): string {
  const chosen = selectionOf(marks);
  if (chosen) {
    return `Selection: ${momentWords(chosen.from)} to ${momentWords(chosen.to)}`;
  }
  if (marks.start !== null) {
    return `Start marked at ${momentWords(marks.start)}. Mark an end after it.`;
  }
  if (marks.end !== null) {
    return `End marked at ${momentWords(marks.end)}. Mark a start before it.`;
  }
  return 'No selection';
}

const sameDay = (a: Date, b: Date) =>
  a.getFullYear() === b.getFullYear() &&
  a.getMonth() === b.getMonth() &&
  a.getDate() === b.getDate();

/**
 * When a recording was last changed: "Today at 10:42", "Yesterday at
 * 18:05", "20 Nov at 09:00", with the year when it isn't this one.
 * `locale` is the person's own unless a test gives one.
 */
export function whenWords(
  modified: number,
  now = Date.now(),
  locale?: string,
): string {
  const then = new Date(modified);
  const today = new Date(now);
  const yesterday = new Date(now);
  yesterday.setDate(yesterday.getDate() - 1);
  const time = then.toLocaleTimeString(locale, {
    hour: 'numeric',
    minute: '2-digit',
  });
  const day = sameDay(then, today)
    ? 'Today'
    : sameDay(then, yesterday)
      ? 'Yesterday'
      : then.toLocaleDateString(locale, {
          day: 'numeric',
          month: 'short',
          ...(then.getFullYear() !== today.getFullYear() && {
            year: 'numeric',
          }),
        });
  return `${day} at ${time}`;
}

/** The menu's value for the Mac's own choice of microphone. */
export const SYSTEM_MICROPHONE = '';

/** A device as the page's browser lists it. */
export type ListedDevice = { kind: string; deviceId: string; label: string };

/**
 * The microphones to offer, from the devices the page is told of. The
 * system's own entries ("default", "communications") repeat a real one and
 * are left out, as the menu has the Mac's own choice already; so is one
 * with no name, which is all there is until the microphone is allowed.
 */
export function microphonesOf(devices: readonly ListedDevice[]): Microphone[] {
  const seen = new Set<string>();
  const found: Microphone[] = [];
  for (const { kind, deviceId, label } of devices) {
    if (kind !== 'audioinput' || label.trim() === '') continue;
    if (deviceId === '' || deviceId === 'default') continue;
    if (deviceId === 'communications' || seen.has(deviceId)) continue;
    if (deviceId.length > MAX_MICROPHONE_TEXT) continue;
    seen.add(deviceId);
    found.push({
      id: deviceId,
      label: label.trim().slice(0, MAX_MICROPHONE_TEXT),
    });
  }
  return found;
}
