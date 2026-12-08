// SPDX-License-Identifier: GPL-3.0-or-later
// Settings › Launcher's switches that change how the whole Mac behaves:
// Close Last Window Quits and Dismiss All Notifications. Whether each works,
// and why not, is the core's (see offlane-core/shared/launcher/lastWindow.ts
// and notificationCenter.ts); here are only the page's messages for the
// apps that stay open, and what each row says of how its switch stands. No
// Electron, Node or React imports, so main, the preload, the page and the
// unit tests load it.
import type { ExcludedApp } from 'offlane-core/shared/launcher/clipboard';
import type { SwitchStatus } from 'offlane-core/shared/launcher/lastWindow';
import type { LauncherSettingsState } from 'offlane-core/shared/launcher/types';

/** The main window's messages for the apps that stay open as their last
 *  window closes, each answered with the settings as they then stand. */
export const LAST_WINDOW_IPC = {
  /** Has the person choose an app to add. */
  add: 'launcher-settings:add-last-window-app',
  /** Takes one off, by its bundle id. */
  remove: 'launcher-settings:remove-last-window-app',
} as const;

/** What the main window's preload exposes as `window.lastWindowApps`. */
export interface LastWindowAppsApi {
  add(): Promise<LauncherSettingsState>;
  remove(bundleId: string): Promise<LauncherSettingsState>;
}

/** What a switch's row says under its name, and what it offers. */
export interface SwitchNote {
  text: string;
  /** Said as something wrong: it is on, and can't work as it stands. */
  wrong: boolean;
  /** Whether to offer Open System Settings for Accessibility. */
  allow: boolean;
}

/** What a switch's row says when nothing is wrong. */
export const LAST_WINDOW_NOTE =
  'Quits an app when you close its last window, as ⌘Q would. Finder, apps that live in the menu bar and those added below stay open.';
export const DISMISS_NOTE =
  'Lets Dismiss All Notifications, in the launcher, close every notification on screen.';

/** What is said while Accessibility is missing. */
export const NEEDS_ACCESSIBILITY =
  'Needs Accessibility: allow Offlane in System Settings › Privacy & Security › Accessibility.';

/**
 * What a switch's row says, from how the core says it stands: why it can't
 * work here first, as nothing the person allows would change that; then the
 * permission it is waiting for; else what it does.
 */
export function switchNote(status: SwitchStatus, plain: string): SwitchNote {
  if (status.problem) {
    return { text: status.problem, wrong: true, allow: false };
  }
  if (status.missing.includes('accessibility')) {
    return { text: NEEDS_ACCESSIBILITY, wrong: true, allow: true };
  }
  return { text: plain, wrong: false, allow: false };
}

/** What the row of apps that stay open says: which they are, if any. */
export const keepNote = (apps: readonly Pick<ExcludedApp, 'name'>[]) =>
  apps.length === 0
    ? 'Apps added here stay open when their last window closes.'
    : `These stay open when their last window closes: ${apps.map(({ name }) => name).join(', ')}.`;
