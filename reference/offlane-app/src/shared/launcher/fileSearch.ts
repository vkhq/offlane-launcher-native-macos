// SPDX-License-Identifier: GPL-3.0-or-later
// What Settings › Launcher › File Search says of Offlane's own file index,
// and which of its buttons can be pressed. The index itself, and whether a
// look or a delete may go ahead, is the core's (see
// offlane-core/shared/launcher/fileIndex.ts); here are only the main
// window's messages for it and how its status is put into words. No
// Electron, Node or React imports, so main, the preload, the page and the
// unit tests load it.
import {
  ACCESS_LOST_NOTE,
  type FileIndexStatus,
  listingNote,
  MAX_INDEX_FOLDERS,
} from 'offlane-core/shared/launcher/fileIndex';
import type { LauncherSettingsState } from 'offlane-core/shared/launcher/types';

/** The main window's messages for the file index, each answered with the
 *  settings as they then stand, but for opening System Settings; and the
 *  core's word that the settings changed. */
export const FILE_SEARCH_IPC = {
  /** Has the person choose a folder to add, in the core's own dialog. */
  addFolder: 'launcher-settings:add-index-folder',
  /** Takes one off, by the folder as the settings list it. */
  removeFolder: 'launcher-settings:remove-index-folder',
  /** Has the index look through every folder again. */
  lookAgain: 'launcher-settings:look-again-for-files',
  /** Deletes the index, every file of it, after the page asked. */
  deleteIndex: 'launcher-settings:delete-file-index',
  /** Shows System Settings › Privacy & Security › Full Disk Access. */
  openFullDisk: 'launcher-settings:open-full-disk-access',
  /** The core's topic, sent to the page whenever the launcher's settings
   *  change, the file index's status among them: Settings › Launcher then
   *  asks for them again. */
  changed: 'launcher:settings',
} as const;

/** The longest folder the core takes off the list. */
export const MAX_FOLDER_LENGTH = 1024;

/** What the main window's preload exposes as `window.fileSearch`. */
export interface FileSearchApi {
  addFolder(): Promise<LauncherSettingsState>;
  removeFolder(folder: string): Promise<LauncherSettingsState>;
  lookAgain(): Promise<LauncherSettingsState>;
  deleteIndex(): Promise<LauncherSettingsState>;
  openFullDisk(): Promise<void>;
  /** Called whenever the core says the launcher's settings changed;
   *  returns an unsubscribe. */
  onChanged(listener: () => void): () => void;
}

/** What is said while the index has never been asked for, or was deleted. */
export const NOT_ASKED_LINE =
  'Off. Type f and a space in the launcher to search your files.';

/** What is said when the index failed and the core gave no reason. */
export const FAILED_LINE = 'The file index couldn’t be opened.';

/** What is said of Full Disk Access while Offlane has it. */
export const FULL_DISK_ON = 'Full Disk Access: On';

/** What is said of Full Disk Access while Offlane hasn't it. */
export const FULL_DISK_OFF =
  'Full Disk Access: Off. Some folders aren’t listed.';

/** What is said of Full Disk Access before the index has checked it. */
export const FULL_DISK_UNKNOWN =
  'Full Disk Access: Not checked yet. It is checked each time the index starts.';

/** What is asked before the index is deleted. */
export const DELETE_INDEX_ASK = {
  title: 'Delete the file index?',
  body: 'Offlane forgets every file it listed and stops listing them. Searching files asks again, as the first time.',
  confirm: 'Delete',
} as const;

/** The states in which the index is reading folders or opening itself, so
 *  that another look can't be asked for. */
const UNDER_WAY: ReadonlySet<FileIndexStatus['state']> = new Set([
  'starting',
  'converting',
  'looking',
]);

/** A count as the files view writes one, with commas. */
const count = (n: number) => n.toLocaleString('en-GB');

/**
 * A size on disk as Finder writes one, in thousands rather than 1,024s:
 * whole kilobytes and megabytes, and gigabytes to one place.
 */
export function sizeText(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes < 1000) return 'under 1 KB';
  if (bytes < 1e6) return `${Math.round(bytes / 1e3)} KB`;
  if (bytes < 1e9) return `${Math.round(bytes / 1e6)} MB`;
  return `${(bytes / 1e9).toFixed(1)} GB`;
}

/** How many are listed, and the space they take. */
const listedText = ({ files, bytes }: FileIndexStatus) =>
  `${count(files)} ${files === 1 ? 'file or folder' : 'files and folders'} listed · ${sizeText(bytes)}`;

/**
 * The File Search status line, from how the core says the index stands:
 * never asked for; failed, with the core's reason; waiting for disk space;
 * its first look under way, with how many so far; else how many are listed
 * and the space they take, and whether it is looking again.
 */
export function fileIndexLine(status: FileIndexStatus): string {
  if (!status.asked) return NOT_ASKED_LINE;
  if (status.state === 'failed') return status.message || FAILED_LINE;
  if (status.state === 'waiting') {
    return `Waiting for free disk space. ${listedText(status)}`;
  }
  if (status.firstLook && status.state !== 'off') {
    return listingNote(status.files);
  }
  const listed = listedText(status);
  return status.state === 'looking' ? `${listed} · Looking again…` : listed;
}

/** What the Full Disk Access row says, and whether it offers to open the
 *  pane where it is turned on. */
export interface FullDiskLine {
  text: string;
  /** Said as something wrong: access Offlane had was taken away. */
  wrong: boolean;
  /** Whether to offer Open Privacy Settings. */
  open: boolean;
}

/**
 * What the Full Disk Access row says: the files view's own note once access
 * Offlane had is taken away; else whether it is on, and the pane to turn it
 * on in while it isn't.
 */
export function fullDiskLine(status: FileIndexStatus): FullDiskLine {
  if (status.accessLost) {
    return { text: `${ACCESS_LOST_NOTE}.`, wrong: true, open: true };
  }
  if (status.fullDiskAccess === true) {
    return { text: FULL_DISK_ON, wrong: false, open: false };
  }
  if (status.fullDiskAccess === false) {
    return { text: FULL_DISK_OFF, wrong: false, open: true };
  }
  return { text: FULL_DISK_UNKNOWN, wrong: false, open: true };
}

/** Which of File Search's buttons can be pressed. */
export interface FileSearchButtons {
  lookAgain: boolean;
  deleteIndex: boolean;
  addFolder: boolean;
}

/**
 * Which buttons can be pressed: Look Again while the index is on and no
 * look is under way; Delete Index… while there is an index to delete; Add
 * Folder… until the most folders the core keeps are listed.
 */
export function fileSearchButtons(status: FileIndexStatus): FileSearchButtons {
  const on = status.asked && status.state !== 'off';
  return {
    lookAgain: on && !UNDER_WAY.has(status.state),
    deleteIndex: status.asked,
    addFolder: addedFolders(status).length < MAX_INDEX_FOLDERS,
  };
}

/** The folders the person added, which can be taken off: every folder
 *  looked in but the home folder, which comes first. */
export const addedFolders = (status: FileIndexStatus): string[] =>
  status.folders.slice(1);

/** A folder as the page sends it to be taken off, checked: text, not empty
 *  and no longer than the core takes. Null for anything else. */
export function folderToRemove(folder: unknown): string | null {
  return typeof folder === 'string' &&
    folder.length > 0 &&
    folder.length <= MAX_FOLDER_LENGTH
    ? folder
    : null;
}
