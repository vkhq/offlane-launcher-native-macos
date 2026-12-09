// SPDX-License-Identifier: GPL-3.0-or-later
// Work Sessions, as the app draws them: the countdown and the lines of the
// menu bar's menu while a session runs, and Settings › Launcher's part
// with the lists saved and the sessions kept. What a session is, what it
// keeps away and how its time is counted are the core's (see
// offlane-core/shared/launcher/workSessions.ts); here are only the page's
// messages, what main checks of what the page and the core send, and the
// words drawn. No Electron, Node or React imports, so main, the preload,
// the page and the unit tests load it.
import { deepLinkFor } from 'offlane-core/shared/launcher/deepLink';
import { writeLeft } from 'offlane-core/shared/launcher/timers';
import {
  END_WORK_SESSION_COMMAND,
  LIST_MODE_TITLES,
  MAX_GOAL,
  MAX_LIST_NAME,
  type PastSession,
  type WorkList,
  type WorkSessionLine,
  type WorkSessionsState,
  WORK_BREAK_COMMAND,
  WORK_RESUME_COMMAND,
  WORK_SESSION_COMMAND,
  type WorkTotal,
  writeKept,
} from 'offlane-core/shared/launcher/workSessions';

/** The main window's messages for Settings › Launcher › Work Sessions,
 *  each answered by the core. */
export const WORK_SESSIONS_IPC = {
  /** The session under way, the lists saved and the time kept. */
  state: 'launcher-work-sessions:state',
  /** A page of the sessions that ended, the newest first. */
  history: 'launcher-work-sessions:history',
  /** Deletes a saved list by its name. */
  deleteList: 'launcher-work-sessions:delete-list',
  /** Forgets every session that ended, once the page has asked. */
  clearHistory: 'launcher-work-sessions:clear-history',
} as const;

/** What the main window's preload exposes as `window.workSessions`. */
export interface WorkSessionsApi {
  state(): Promise<WorkSessionsState>;
  /** Those that ended before `before` (ms since 1970), if given. */
  history(before?: number): Promise<{ sessions: PastSession[]; more: boolean }>;
  deleteList(name: string): Promise<WorkSessionsState>;
  clearHistory(): Promise<WorkSessionsState>;
}

/** The params of a page of the history, from what the page sent: nothing,
 *  or a time that is a whole number of milliseconds. */
export function historyRequest(before: unknown): { before?: number } {
  if (before === undefined || before === null) return {};
  if (!Number.isSafeInteger(before) || (before as number) < 0) {
    throw new Error('Invalid request');
  }
  return { before: before as number };
}

/** The params of a list to delete, from what the page sent: a name no
 *  longer than any list's can be. */
export function deleteListRequest(name: unknown): { name: string } {
  if (
    typeof name !== 'string' ||
    name.trim() === '' ||
    name.length > MAX_LIST_NAME
  ) {
    throw new Error('Invalid request');
  }
  return { name };
}

// ---- The menu bar

/** The links that run the session's commands from the menu bar, as any
 *  link to an item is run. */
export const WORK_SESSION_LINKS = {
  view: deepLinkFor(WORK_SESSION_COMMAND.id),
  break: deepLinkFor(WORK_BREAK_COMMAND.id),
  resume: deepLinkFor(WORK_RESUME_COMMAND.id),
  end: deepLinkFor(END_WORK_SESSION_COMMAND.id),
} as const;

/** What the menu bar's menu runs of a session, other than ending it. */
export type WorkSessionCommand = Exclude<
  keyof typeof WORK_SESSION_LINKS,
  'end'
>;

/** A time or a length the core said: a number of milliseconds. */
const isTime = (value: unknown): value is number =>
  typeof value === 'number' && Number.isFinite(value) && value >= 0;

/**
 * The session under way as the core said it in the menu, if it is one the
 * menu bar can draw: its words cut to the core's own longest, and its
 * times numbers. Undefined for anything else, so nothing is drawn of it.
 */
export function workSessionLineOf(raw: unknown): WorkSessionLine | undefined {
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
    return undefined;
  }
  const { goal, list, onBreak, until, endsAt, left } = raw as Record<
    string,
    unknown
  >;
  if (typeof goal !== 'string' || goal === '') return undefined;
  if (typeof list !== 'string' || typeof onBreak !== 'boolean') {
    return undefined;
  }
  if (!isTime(until) || !isTime(endsAt) || !isTime(left)) return undefined;
  return {
    goal: goal.slice(0, MAX_GOAL),
    list: list.slice(0, MAX_LIST_NAME),
    onBreak,
    until,
    endsAt,
    left,
  };
}

/** The countdown beside the menu bar icon: the time to the end of the
 *  session, or of the break while on one, which says so. */
export function sessionCountdown(line: WorkSessionLine, now: number): string {
  const left = writeLeft(line.until - now);
  return line.onBreak ? `Break ${left}` : left;
}

/** What the icon says of the session when the pointer rests on it, and to
 *  VoiceOver, which can't see the countdown is a session's. */
export function sessionToolTip(line: WorkSessionLine, now: number): string {
  const left = writeKept(Math.max(0, line.until - now));
  return line.onBreak
    ? `On a Break, ${left} left`
    : `Work Session, ${left} left`;
}

/** The line under the goal in the menu: on a break, or what is kept away
 *  and the work left. */
export function sessionMenuDetail(line: WorkSessionLine): string {
  if (line.onBreak) return 'On a break';
  const left = `${writeKept(line.left)} left`;
  return line.list ? `${left}, keeping away ${line.list}` : left;
}

/** Whether ending the session now ends it early, so the person is asked. */
export const endsEarly = (line: WorkSessionLine): boolean => line.left > 0;

/** What the person is asked before a session with work left is ended from
 *  the menu bar: the first button ends it, the second, the one ⎋ and ↵
 *  press, keeps it. */
export function endEarlyQuestion(line: WorkSessionLine): {
  message: string;
  detail: string;
  buttons: [string, string];
} {
  return {
    message: 'End the work session early?',
    detail: `${writeKept(line.left)} left of: ${line.goal}`,
    buttons: ['End Session', 'Keep Working'],
  };
}

// ---- Settings

/** "3 sessions, 2 h 10 min", or "None yet". */
export function totalText({ sessions, worked }: WorkTotal): string {
  if (sessions === 0) return 'None yet';
  const count = sessions === 1 ? '1 session' : `${sessions} sessions`;
  return `${count}, ${writeKept(worked)}`;
}

/** What a saved list keeps away, in a line. */
export function listNote({ mode, apps, sites }: WorkList): string {
  const count = (n: number, one: string) =>
    n === 1 ? `1 ${one}` : `${n} ${one}s`;
  return `${LIST_MODE_TITLES[mode]}: ${count(apps.length, 'app')}, ${count(sites.length, 'site')}`;
}

/** What a past session says under its goal: the time kept, of how long
 *  it was to take, and whether it ended early. */
export function pastNote(past: PastSession): string {
  const kept = `Kept ${writeKept(past.worked)} of ${writeKept(past.planned)}`;
  return [kept, past.list && `with ${past.list}`, past.early && 'ended early']
    .filter(Boolean)
    .join(', ');
}

/** When the next page of the history starts: before the oldest shown. */
export const nextBefore = (
  sessions: readonly PastSession[],
): number | undefined => sessions.at(-1)?.endedAt;
