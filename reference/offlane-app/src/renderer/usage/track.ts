// SPDX-License-Identifier: GPL-3.0-or-later
// What the main window reports for anonymous usage data: a screen shown, a
// tool opened, and a setting changed. Each is said as names from the core's
// fixed lists, and the lists are looked up here too, before anything leaves
// the page: a screen's address is one of the list's own, never the route
// with its session, and a setting's value is one of its listed choices or
// just "changed". Main checks every report again, and so does the core, which
// drops them all unless the person turned sharing on.
//
// No Electron, Node or React here: the unit tests load it as it is.
import {
  CHANGED,
  PAGE_ORIGIN,
  PAGES,
  TOOL_IDS,
  TRACKED_SETTINGS,
  type TrackedSetting,
  type UsageEventName,
  type UsageParams,
} from 'offlane-core/shared/usage/catalogue';

/** The events that are the window's to report. */
export type WindowEvent = Extract<
  UsageEventName,
  'page_view' | 'tool_opened' | 'setting_changed'
>;

/** Reports an event, with exactly the values the catalogue gives it. */
export type Send = <N extends WindowEvent>(
  name: N,
  params: UsageParams<N>,
) => void;

/**
 * Reports something the window saw. Nothing waits on it and nothing fails
 * because of it: where there is no bridge (a plain browser, a test) it does
 * nothing.
 */
export const track: Send = (name, params) => {
  if (typeof window === 'undefined') return;
  try {
    window.usage?.track(
      name,
      params as Record<string, string | number | boolean>,
    );
  } catch {
    // A report is never worth an error on the page.
  }
};

/** A route without its query: a tool's page may name the session it shows
 *  there, which is never part of what is reported. */
const routeOf = (path: string) => path.split(/[?#]/)[0];

const settingsRoute = '/settings';

/** Settings' groups that have a screen of their own in the catalogue, by
 *  the group's id here. The rest are counted as Settings itself. */
const SETTINGS_SCREENS: Readonly<Record<string, string>> = {
  launcher: '/settings/launcher',
  toolkits: '/settings/toolkits',
  storage: '/settings/storage',
  background: '/settings/background',
  'connected-apps': '/settings/connected',
  privacy: '/settings/privacy',
};

/** The id of the tool whose page a route is, or null. */
export function toolOf(path: string): string | null {
  const route = routeOf(path);
  if (!route.startsWith('/')) return null;
  const id = route.slice(1);
  return TOOL_IDS.includes(id) ? id : null;
}

/**
 * The screen a route shows, as it is reported: its address and name, both
 * from the catalogue's list of screens. The route only chooses which entry
 * of the list; what is returned is the entry, so a route that carries
 * anything else (a session, a file's name, a path) either loses it or
 * gives null.
 */
export function pageOf(path: string): UsageParams<'page_view'> | null {
  const route = routeOf(path);
  const tool = toolOf(route);
  let screen: string;
  if (tool) screen = `/tools/${tool}`;
  else if (route === '/' || route === '/history') screen = route;
  else if (route === settingsRoute) screen = settingsRoute;
  else if (route.startsWith(`${settingsRoute}/`)) {
    const group = route.slice(settingsRoute.length + 1);
    screen = Object.hasOwn(SETTINGS_SCREENS, group)
      ? SETTINGS_SCREENS[group]
      : settingsRoute;
  } else return null;
  const location = PAGE_ORIGIN + screen;
  const title = PAGES.get(location);
  if (title === undefined) return null;
  return { page_location: location, page_title: title };
}

/**
 * Reports each screen as it shows: once when it changes, and not while the
 * window is hidden (started at login, say), when nobody is looking at it.
 * The screen waiting there is reported when the window is first seen.
 */
export function pageViews(
  send: Send = track,
): (path: string, visible: boolean) => void {
  let last: string | null = null;
  return (path, visible) => {
    if (!visible) return;
    const page = pageOf(path);
    if (!page || page.page_location === last) return;
    last = page.page_location;
    send('page_view', page);
  };
}

/** The window's own page views. */
export const pageShown = pageViews();

/** How a tool came to be opened. */
export type OpenedVia = UsageParams<'tool_opened'>['via'];

/** Reports a tool opened, if the route is a tool's page; nothing for Home,
 *  History, Settings or a route that isn't one. */
export function toolOpened(
  path: string,
  via: OpenedVia,
  send: Send = track,
): void {
  const tool = toolOf(path);
  if (tool) send('tool_opened', { tool_id: tool, via });
}

/** The parts of the window whose links open tools, as they mark themselves
 *  (`data-opens-via`). */
export function linkVia(mark: string | null | undefined): OpenedVia | null {
  return mark === 'home' || mark === 'sidebar' ? mark : null;
}

/** How main says a page it asks for came to be asked for, as the page
 *  counts it: picked in the launcher or opened by a link, or null. */
export function askedVia(raw: unknown): OpenedVia | null {
  return raw === 'launcher' || raw === 'link' ? raw : null;
}

/** A setting's change, as it is reported. */
export type SettingChange = { setting: TrackedSetting; value: string };

/** The app's settings whose changes are counted, by their name here. A
 *  folder, a proxy, a speed limit and the browser signed in with are the
 *  person's own, so they aren't here and nothing is said of them. */
const APP_SETTINGS: Readonly<Record<string, TrackedSetting>> = {
  preferCompatible: 'prefer_compatible',
  embedMetadata: 'embed_metadata',
  maxConcurrent: 'max_concurrent',
};

/** The launcher's settings whose changes are counted, likewise. */
const LAUNCHER_SETTINGS: Readonly<Record<string, TrackedSetting>> = {
  enabled: 'launcher_enabled',
  hotkey: 'launcher_hotkey',
  openAtLogin: 'launcher_open_at_login',
  showInMenuBar: 'launcher_show_in_menu_bar',
  showOn: 'launcher_show_on',
  useFinderSelection: 'launcher_use_finder_selection',
  notifyRuns: 'launcher_notify_runs',
  returnOnFile: 'launcher_return_on_file',
  saveResults: 'launcher_save_results',
  confirmSeconds: 'launcher_confirm_seconds',
  clipboardEnabled: 'launcher_clipboard_history',
};

/** A setting's new value as one of its listed choices, or only that it
 *  changed: a hotkey's keys or a number off the list never leave here. */
function valueOf(setting: TrackedSetting, raw: unknown): string {
  const value =
    typeof raw === 'boolean' || typeof raw === 'number' ? String(raw) : raw;
  const choices: readonly string[] = TRACKED_SETTINGS[setting];
  return typeof value === 'string' && choices.includes(value) ? value : CHANGED;
}

function changesIn(
  table: Readonly<Record<string, TrackedSetting>>,
  patch: object,
): SettingChange[] {
  return Object.entries(patch).flatMap(([key, raw]) => {
    if (!Object.hasOwn(table, key) || raw === undefined) return [];
    return [{ setting: table[key], value: valueOf(table[key], raw) }];
  });
}

/** What to report of a change saved in Settings › Preferences. */
export const appSettingChanges = (patch: object): SettingChange[] =>
  changesIn(APP_SETTINGS, patch);

/** What to report of a change saved in Settings › Launcher. Of clipboard
 *  history, only that it was turned on or off. */
export function launcherSettingChanges(patch: object): SettingChange[] {
  const { clipboardHistory, ...rest } = patch as {
    clipboardHistory?: unknown;
  };
  const clipboard =
    typeof clipboardHistory === 'object' && clipboardHistory !== null
      ? (clipboardHistory as { enabled?: unknown }).enabled
      : undefined;
  return changesIn(LAUNCHER_SETTINGS, {
    ...rest,
    ...(clipboard !== undefined && { clipboardEnabled: clipboard }),
  });
}

/** What to report of the choice between the two launchers. */
export const launcherKindChange = (kind: unknown): SettingChange[] => [
  { setting: 'launcher_kind', value: valueOf('launcher_kind', kind) },
];

/** Reports settings changed. */
export function settingsChanged(
  changes: SettingChange[],
  send: Send = track,
): void {
  for (const change of changes) send('setting_changed', change);
}
