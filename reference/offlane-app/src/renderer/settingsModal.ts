import { useSyncExternalStore } from 'react';

import { FOLDER_GROUP } from './settings/folder/group';

/** Whether the Settings modal is showing, the group it opens on, and the
 *  section of it to bring into view, where one was asked for. */
type State = { open: boolean; group: string | null; section: string | null };

let state: State = { open: false, group: null, section: null };
const listeners = new Set<() => void>();

const set = (next: State) => {
  state = next;
  listeners.forEach((listener) => listener());
};

/** Shows Settings, on `group` if given, else where it was last left, with
 *  `section` in view (see `settingsSection`). */
export const openSettings = (group?: string, section?: string) =>
  set({ open: true, group: group ?? state.group, section: section ?? null });

export const closeSettings = () =>
  set({ ...state, open: false, section: null });

/** The section Settings was opened for, told once: whoever draws it brings
 *  it into view. */
export function settingsSection(section: string): boolean {
  if (!state.open || state.section !== section) return false;
  state = { ...state, section: null };
  return true;
}

/**
 * Tells a page when the person may have changed something it shows: as the
 * window comes forward, from another window or app, and as Settings closes
 * over the page, which gives no focus event. Answers what stops it.
 */
export function onBack(listener: () => void): () => void {
  let open = state.open;
  const changed = () => {
    if (open && !state.open) listener();
    open = state.open;
  };
  listeners.add(changed);
  window.addEventListener('focus', listener);
  return () => {
    listeners.delete(changed);
    window.removeEventListener('focus', listener);
  };
}

/** The group Settings opens on, as last asked for. */
export const settingsGroup = () => state.group;

/** The group shown when one a link names isn't in Settings yet. The
 *  Offlane folder's links are made before its page is there, so they land
 *  on Preferences, never on whatever group happens to be first. */
const STAND_INS: Readonly<Record<string, string>> = {
  [FOLDER_GROUP]: 'preferences',
};

/**
 * The group to show of those listed: the one asked for, else its stand-in,
 * else the first. While searching, only the groups that match are listed.
 */
export function groupToShow(
  wanted: string | null,
  listed: readonly string[],
): string | null {
  if (wanted !== null && listed.includes(wanted)) return wanted;
  const standIn = wanted === null ? undefined : STAND_INS[wanted];
  if (standIn !== undefined && listed.includes(standIn)) return standIn;
  return listed[0] ?? null;
}

/** Remembers the group shown, so Settings reopens on it, with `section` in
 *  view if given: a group chosen from a search found by a section's words.
 *  Choosing a group drops a section asked for before. */
export const setSettingsGroup = (group: string, section?: string) =>
  set({ ...state, group, section: section ?? null });

/** Brings `section` of the group shown into view: a search that has just
 *  found the group by that section's words. */
export const showSettingsSection = (section: string) =>
  set({ ...state, section });

/** How long a search must be still before the page moves to what it found,
 *  so it doesn't jump on each key. */
export const SEARCH_SCROLL_WAIT_MS = 300;

/** Brings `section` into view once the search has been still for a moment,
 *  then tells `shown`. Answers what cancels it, as the next key does. */
export function showSettingsSectionSoon(
  section: string,
  shown: () => void = () => {},
): () => void {
  const timer = setTimeout(() => {
    showSettingsSection(section);
    shown();
  }, SEARCH_SCROLL_WAIT_MS);
  return () => clearTimeout(timer);
}

/**
 * Links to Settings: "/settings", or "/settings/<group>" to open on a group.
 * Settings is a modal, not a page, so these never become tabs.
 */
export const settingsPath = '/settings';

export function openSettingsPath(path: string): boolean {
  if (path !== settingsPath && !path.startsWith(`${settingsPath}/`)) {
    return false;
  }
  openSettings(path.slice(settingsPath.length + 1) || undefined);
  return true;
}

export const useSettingsModal = () =>
  useSyncExternalStore(
    (listener) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    () => state,
    // The same for a page rendered to markup, as tests do.
    () => state,
  );
