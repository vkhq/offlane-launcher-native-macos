// SPDX-License-Identifier: GPL-3.0-or-later
// Projects, as the app draws them: the open project in the menu bar, with
// Close Project, and the browsers Save as Project may read, in Settings.
// What a project is, how it opens and closes, which browsers are read and
// what the launcher's rows and forms say are the core's (offlane-core/
// shared/projects/ and its `projects.*` methods); here are only the checks
// of what the core says and what the page sends, and the page's messages.
//
// No Electron, Node or React here: main, the preload, the page and the
// unit tests load it.
import { browserFor } from 'offlane-core/shared/launcher/browserTab';
import type { ProjectMenuLine } from 'offlane-core/shared/projects/launcher';
import {
  isProjectId,
  PROJECT_COLOURS,
  type ProjectColour,
} from 'offlane-core/shared/projects/types';

/** The longest project name the menu keeps: a menu shortens it further. */
const NAME_MOST = 200;

/**
 * The open project as the menu bar may show it, if `raw` is one: its id as
 * the core makes them, a name of words without control characters, and a
 * colour of the core's. Null for anything else, so the menu leaves it out.
 */
export function projectMenuLineOf(raw: unknown): ProjectMenuLine | null {
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
    return null;
  }
  const { id, name, colour } = raw as Record<string, unknown>;
  if (!isProjectId(id) || typeof name !== 'string') return null;
  if (!PROJECT_COLOURS.includes(colour as ProjectColour)) return null;
  // Control characters are what is taken out.
  // oxlint-disable-next-line no-control-regex
  const clean = name.replace(/[\u0000-\u001f\u007f-\u009f]/g, ' ').trim();
  if (clean === '') return null;
  return {
    id,
    name: [...clean].slice(0, NAME_MOST).join(''),
    colour: colour as ProjectColour,
  };
}

// ---- The browsers Save as Project may read

/** The main window's messages for Settings › Launcher › Save as Project. */
export const PROJECTS_IPC = {
  /** The browsers whose tabs Save as Project may read, by bundle id. */
  browsers: 'projects:browsers',
  /** Stops reading one. Allowing one is done only in Save as Project. */
  stopReading: 'projects:stop-reading',
} as const;

/** What the main window's preload exposes as `window.projects`. */
export interface ProjectsApi {
  browsers(): Promise<{ browsers: string[] }>;
  stopReading(bundleId: string): Promise<{ browsers: string[] }>;
}

/** A browser the page asked to stop reading: one Offlane can read, as the
 *  core checks again. The page can only turn one off, never on. */
export function stopReadingParams(raw: unknown): {
  bundleId: string;
  allowed: false;
} {
  if (typeof raw !== 'string' || browserFor(raw) === null) {
    throw new Error('Invalid request');
  }
  return { bundleId: raw, allowed: false };
}

/** The browsers allowed, by name, in the order allowed; any the core
 *  names that Offlane can't read are left out. */
export function allowedBrowsers(
  answer: unknown,
): { bundleId: string; name: string }[] {
  const listed = (answer as { browsers?: unknown } | null)?.browsers;
  if (!Array.isArray(listed)) return [];
  return listed.flatMap((bundleId: unknown) => {
    const browser = typeof bundleId === 'string' ? browserFor(bundleId) : null;
    return browser && typeof bundleId === 'string'
      ? [{ bundleId, name: browser.name }]
      : [];
  });
}
