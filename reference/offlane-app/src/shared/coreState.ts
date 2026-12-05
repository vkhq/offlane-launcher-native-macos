// SPDX-License-Identifier: GPL-3.0-or-later
// What the app's pages are told while Offlane's core is away: it went (it
// stopped, or was restarted) and the app is reaching it again. Each page has
// a channel of its own, as every message the app sends belongs to one page.
// No Electron, Node or React import: both preloads and the pages read it.

/** main → page: the core went away (the words to show), or is back (null). */
export const CORE_STATE_IPC = {
  /** To the main window's page. */
  main: 'core-state',
  /** To the launcher's page. */
  launcher: 'launcher-core-state',
} as const;

/** What a page shows while the core is away; null while it answers. */
export type CoreAway = string | null;

/** The words shown while the app reaches the core again. */
export const RECONNECTING = 'Reconnecting…';
