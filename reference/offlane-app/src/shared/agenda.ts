// SPDX-License-Identifier: GPL-3.0-or-later
// The Agenda, as Settings › Launcher draws it: the notification before an
// event and how many minutes before, the next event's countdown in the menu
// bar, which calendars are read, and Calendar's permission. When an event
// is told of, what the menu bar says and what Join and Record This Meeting
// do are the core's (offlane-core/shared/agenda/screens.ts and its
// `agenda.*` methods); here are only the page's messages, the checks of
// what the page sends, and the words for what Calendar allows.
//
// No Electron, Node or React here: main, the preload, the page and the
// unit tests load it.
import {
  ALERT_MINUTES,
  type AlertMinutes,
  type AlertSettings,
  checkAlertChange,
} from 'offlane-core/shared/agenda/screens';
import { checkCalendarChoice } from 'offlane-core/shared/agenda/checks';
import type {
  AgendaAccess,
  CalendarInfo,
} from 'offlane-core/shared/agenda/types';

/** The main window's messages for Settings › Launcher › Agenda. */
export const AGENDA_IPC = {
  /** The notification's and the menu bar's settings, and the line now. */
  alerts: 'agenda:alerts',
  /** A change to them. */
  setAlerts: 'agenda:set-alerts',
  /** The person's calendars, and which are read. Never asks macOS. */
  calendars: 'agenda:calendars',
  /** Which calendars are read: by id, or null for every one. */
  choose: 'agenda:choose',
  /** Asks macOS for Calendar: only from the Allow Calendar button. */
  allow: 'agenda:allow',
  /** Opens System Settings at Calendars or Reminders, where either was
   *  refused. */
  openSettings: 'agenda:open-settings',
} as const;

/** What the core answers for the notification and the menu bar line. */
export interface AlertsState {
  settings: AlertSettings;
  /** The menu bar line now, where it is on and an event is soon. */
  menuBar: string | null;
  /** What Calendar allows, as the core last read it; null before. */
  access: AgendaAccess | null;
}

export type AlertChange = Partial<Omit<AlertSettings, 'v'>>;

/** The calendars, and which are read: by id, or null for every one. */
export interface AgendaCalendars {
  access: AgendaAccess;
  calendars: CalendarInfo[];
  chosen: string[] | null;
}

/** What the main window's preload exposes as `window.agenda`. */
export interface AgendaApi {
  alerts(): Promise<AlertsState>;
  setAlerts(change: AlertChange): Promise<AlertsState>;
  calendars(): Promise<AgendaCalendars>;
  choose(calendars: string[] | null): Promise<{ chosen: string[] | null }>;
  allow(): Promise<{ access: AgendaAccess }>;
  openSettings(pane: PrivacyPane): Promise<void>;
}

/** A change the page sent, checked as the core checks it. */
export function alertChangeParam(raw: unknown): AlertChange {
  const change = checkAlertChange(raw);
  if (change === null) throw new Error('Invalid request');
  return change;
}

/** The calendars the page chose, checked as the core checks them. */
export function calendarChoiceParam(raw: unknown): {
  calendars: string[] | null;
} {
  const calendars = checkCalendarChoice(raw);
  if (calendars === false) throw new Error('Invalid request');
  return { calendars };
}

/** The minutes offered for the notification, as a choice says them. */
export const MINUTE_CHOICES: readonly { value: string; label: string }[] = [
  ...ALERT_MINUTES,
]
  .sort((a, b) => a - b)
  .map((minutes: AlertMinutes) => ({
    value: String(minutes),
    label: minutes === 1 ? '1 Minute Before' : `${minutes} Minutes Before`,
  }));

/** The panes of Privacy & Security a page may open, by name: the page
 *  never sends a link. */
export const PRIVACY_PANES = {
  calendars:
    'x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars',
  reminders:
    'x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders',
} as const;
export type PrivacyPane = keyof typeof PRIVACY_PANES;

/** The pane a page named, from the fixed list; refused otherwise. */
export function privacyPaneParam(raw: unknown): string {
  if (raw !== 'calendars' && raw !== 'reminders') {
    throw new Error('Invalid request');
  }
  return PRIVACY_PANES[raw];
}

/** What Settings says of Calendar's permission, and the one button it
 *  offers: Allow Calendar where macOS can still ask, Open System Settings
 *  where it was refused, none where it can't be changed here. */
export function calendarAccessRow(access: AgendaAccess | null): {
  label: string;
  note: string;
  button: 'allow' | 'settings' | null;
} {
  switch (access) {
    case 'allowed':
      return {
        label: 'Calendar Allowed',
        note: 'Offlane reads the calendars turned on below. It never changes an event.',
        button: null,
      };
    case 'add-only':
      return {
        label: 'Calendar: Adding Only',
        note: 'Offlane can add events but not read them, so it can’t show what’s next.',
        button: 'allow',
      };
    case 'denied':
      return {
        label: 'Calendar Not Allowed',
        note: 'Allow Offlane in System Settings › Privacy & Security › Calendars.',
        button: 'settings',
      };
    case 'restricted':
      return {
        label: 'Calendar Not Available',
        note: 'This Mac’s settings keep Offlane from your calendars.',
        button: null,
      };
    case 'unavailable':
      return {
        label: 'Calendar Not Available',
        note: 'Calendars can’t be used on this Mac.',
        button: null,
      };
    default:
      return {
        label: 'Calendar',
        note: 'Offlane shows your events only once you allow it. macOS asks only when you press Allow Calendar.',
        button: 'allow',
      };
  }
}

/** Whether a calendar is read: every one is while none were chosen. */
export const isChosen = (chosen: string[] | null, id: string): boolean =>
  chosen === null || chosen.includes(id);

/** The choice after one calendar is turned on or off: every one listed
 *  turned on again is "every one", so calendars added later are read too. */
export function toggleCalendar(
  calendars: readonly { id: string }[],
  chosen: string[] | null,
  id: string,
  on: boolean,
): string[] | null {
  const now = calendars
    .map((calendar) => calendar.id)
    .filter((one) => (one === id ? on : isChosen(chosen, one)));
  return now.length === calendars.length ? null : now;
}

/** The longest menu bar line kept: the core's is shorter. */
const MENU_LINE_MOST = 60;

/**
 * The menu bar line in the core's answer, where there is one: without
 * control characters, which the menu bar's title would read as colours,
 * and short. Null for anything else.
 */
export function menuLineOf(answer: unknown): string | null {
  if (typeof answer !== 'object' || answer === null) return null;
  const line = (answer as { menuBar?: unknown }).menuBar;
  if (typeof line !== 'string') return null;
  // Control characters are what is taken out.
  // oxlint-disable-next-line no-control-regex
  const clean = line.replace(/[\u0000-\u001f\u007f-\u009f]/g, '').trim();
  return clean === '' ? null : [...clean].slice(0, MENU_LINE_MOST).join('');
}
