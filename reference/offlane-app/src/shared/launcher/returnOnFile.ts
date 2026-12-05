// SPDX-License-Identifier: GPL-3.0-or-later
// What ↵ does on a file found, as Settings › Launcher says: opens it, or
// shows what can be done with it, as ⇥ does. Only that: ⇥, ⌘↵ and every
// other row are as they were. No Electron, Node or React imports, so the
// launcher page and the unit tests load it.
import type {
  LauncherItem,
  LauncherSettings,
} from 'offlane-core/shared/launcher/types';

/** What the footer calls ↵ on a file when it shows what can be done. */
export const SHOW_ACTIONS = 'Show What Can Be Done';

/** Whether ↵ on this row holds its file, to show what can be done with it,
 *  rather than opening it: a file found, or one Offlane made. Not a
 *  folder's, which isn't held so, nor a run's row. */
export const enterHolds = (
  item: LauncherItem | undefined,
  returnOnFile: LauncherSettings['returnOnFile'],
): boolean =>
  returnOnFile === 'actions' &&
  !!item &&
  (item.source === 'file' || item.source === 'output') &&
  !item.folder;
