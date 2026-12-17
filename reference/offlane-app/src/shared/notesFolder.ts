// SPDX-License-Identifier: GPL-3.0-or-later
// The Notes Folder, as Settings › Launcher draws it: a folder of Markdown
// files the person chooses, which Quick Add, transcripts and other text can
// be added to, a timed line at the end of the day's note. Where it is, the
// pattern that names the day's note and every write to it are the core's
// (offlane-core/shared/notes/notes.ts and its `notes.*` methods); here are
// only the page's messages, what main tells the page of the core's answer,
// and the example of today's name shown as the pattern is typed.
//
// The folder is chosen only in macOS's own dialog, which main shows: the
// page never names a folder, and is told the one chosen only as words.
//
// No Electron, Node or React here: main, the preload, the page and the
// unit tests load it.
import {
  DEFAULT_NOTE_PATTERN,
  NOTES_LIMITS,
  noteName,
  patternProblem,
} from 'offlane-core/shared/notes/notes';
import { folderWords } from './recordings';

/** The main window's messages for Settings › Launcher › Notes Folder. */
export const NOTES_FOLDER_IPC = {
  /** The folder chosen, as words, its pattern, today's note and why a
   *  line can't be added now. */
  state: 'notes-folder:state',
  /** Shows macOS's folder dialog, and keeps the folder chosen in it with
   *  the pattern in use. */
  choose: 'notes-folder:choose',
  /** Keeps a new pattern for the folder in use. */
  setPattern: 'notes-folder:set-pattern',
  /** Forgets the folder. Every note in it stays where it is. */
  turnOff: 'notes-folder:turn-off',
} as const;

/** What the page is told of the Notes Folder. */
export interface NotesFolderView {
  /** The folder as words to show ("~/Notes"); null while none is chosen. */
  folder: string | null;
  pattern: string;
  /** Today's note's name ("2026-12-13.md"); null while off. */
  today: string | null;
  /** Why a line can't be added now, in the core's words: the folder has
   *  moved, or is gone. Null when it can be. */
  problem: string | null;
}

/** What the main window's preload exposes as `window.notesFolder`. */
export interface NotesFolderApi {
  state(): Promise<NotesFolderView>;
  /** Null when the dialog was closed without a choice. */
  choose(): Promise<NotesFolderView | null>;
  setPattern(pattern: string): Promise<NotesFolderView>;
  turnOff(): Promise<NotesFolderView>;
}

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const textOr = <T>(value: unknown, fallback: T) =>
  typeof value === 'string' ? value : fallback;

/** The folder in the core's answer, as it is, for main alone: the dialog
 *  opens there, and a new pattern is kept with it. */
export const notesFolderOf = (answer: unknown): string | null =>
  isRecord(answer) && typeof answer.folder === 'string' && answer.folder !== ''
    ? answer.folder
    : null;

/**
 * What the page is told of the core's answer: the folder as words from the
 * home folder, never where it is. An answer that isn't what it should be
 * reads as no folder, so the page offers to choose one.
 */
export function notesView(answer: unknown, home: string): NotesFolderView {
  const folder = notesFolderOf(answer);
  if (!isRecord(answer) || folder === null) {
    return {
      folder: null,
      pattern: DEFAULT_NOTE_PATTERN,
      today: null,
      problem: null,
    };
  }
  return {
    folder: folderWords(folder, home),
    pattern: textOr(answer.pattern, DEFAULT_NOTE_PATTERN),
    today: textOr(answer.today, null),
    problem: textOr(answer.problem, null),
  };
}

/** A pattern the page sent, checked: text no longer than the core takes.
 *  What it may hold the core checks again as it keeps it. */
export function patternParam(raw: unknown): string {
  if (typeof raw !== 'string' || raw.length > NOTES_LIMITS.pattern) {
    throw new Error('Invalid request');
  }
  return raw;
}

/** Why the pattern in use can't change now: off, or the folder has to be
 *  chosen again, which keeps the pattern then. */
export function patternRefused(answer: unknown): string | null {
  if (notesFolderOf(answer) === null) return 'Choose a notes folder first.';
  if (isRecord(answer) && typeof answer.problem === 'string') {
    return answer.problem;
  }
  return null;
}

/**
 * What a pattern being typed names today's note, or why it can't: the
 * same rules and names the core uses, so the example is the note's name.
 */
export function patternExample(
  pattern: string,
  now: Date,
): { name: string; problem: null } | { name: null; problem: string } {
  const problem = patternProblem(pattern);
  if (problem !== null) return { name: null, problem };
  const day = {
    year: now.getFullYear(),
    month: now.getMonth() + 1,
    day: now.getDate(),
  };
  return { name: noteName(pattern, day), problem: null };
}
