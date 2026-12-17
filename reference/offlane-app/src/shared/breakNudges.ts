// SPDX-License-Identifier: GPL-3.0-or-later
// Break nudges, as Settings › Launcher draws them: the switch, after how
// long a stretch of work a nudge comes, and how long Later waits. When a
// nudge is due, what counts as time away and when one is held back are
// the core's (offlane-core/shared/breaks/breaks.ts and its `breaks.*`
// methods), and so is the note itself; here are only the page's messages,
// the choices offered, and their words.
//
// No Electron, Node or React here: main, the preload, the page and the
// unit tests load it.
import {
  BREAK_LIMITS,
  type BreakSettings,
  checkBreakChange,
} from 'offlane-core/shared/breaks/breaks';

/** The main window's messages for Settings › Launcher › Break Nudges. */
export const BREAKS_IPC = {
  /** The settings, and how long the person has worked so far. */
  state: 'break-nudges:state',
  /** A change to the settings. */
  set: 'break-nudges:set',
} as const;

/** What the core answers: the settings, and how long the stretch of work
 *  under way has gone on, or null while there is none. */
export interface BreaksState {
  settings: BreakSettings;
  workingMs: number | null;
}

export type BreakChange = Partial<Omit<BreakSettings, 'v'>>;

/** What the main window's preload exposes as `window.breakNudges`. */
export interface BreakNudgesApi {
  state(): Promise<BreaksState>;
  set(change: BreakChange): Promise<BreaksState>;
}

/** A change the page sent, checked as the core checks it: only known
 *  fields, each of the right kind and within its limits. */
export function breakChangeParam(raw: unknown): BreakChange {
  const change = checkBreakChange(raw);
  if (change === null || Object.keys(change).length === 0) {
    throw new Error('Invalid request');
  }
  return change;
}

/** After how long a stretch of work a nudge may come, in minutes. */
export const WORK_CHOICES = [15, 20, 25, 30, 45, 50, 60, 75, 90, 120, 180];

/** How long Later waits, in minutes. */
export const LATER_CHOICES = [5, 10, 15, 20, 30, 45, 60];

/** The choices offered, with the one in use among them even where it
 *  isn't one of the usual, in order. */
export function choicesWith(
  choices: readonly number[],
  current: number,
  key: keyof typeof BREAK_LIMITS,
): number[] {
  const { least, most } = BREAK_LIMITS[key];
  const offered = choices.filter((each) => each >= least && each <= most);
  if (!offered.includes(current)) offered.push(current);
  return offered.sort((a, b) => a - b);
}

/** A length in minutes, as a choice says it: "50 Minutes", "1 Hour",
 *  "1 Hour 30 Minutes". */
export function minutesLabel(minutes: number): string {
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  const part = (count: number, word: string) =>
    `${count} ${word}${count === 1 ? '' : 's'}`;
  if (hours === 0) return part(rest, 'Minute');
  if (rest === 0) return part(hours, 'Hour');
  return `${part(hours, 'Hour')} ${part(rest, 'Minute')}`;
}
