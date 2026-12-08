// SPDX-License-Identifier: GPL-3.0-or-later
// The colour schemes as the app's pages reach them. The core keeps the
// schemes and decides every change to them (offlane-core's
// shared/launcher/schemeList); main passes each change on and keeps what
// the core last said. Here are the pages' messages, the check main makes of
// what the core says, and how schemes the app kept itself, before the core
// kept them, are moved into the core. No Electron, Node or React imports.
import {
  type Appearance,
  isAppearance,
  isSchemeId,
  SCHEME_MODES,
  SCHEME_TOKENS,
  type Scheme,
  type SchemeBody,
  schemeBodyOf,
} from 'offlane-core/shared/launcher/scheme';
import {
  BUILT_IN_SCHEMES,
  DEFAULT_SCHEME_ID,
  isBuiltInScheme,
} from 'offlane-core/shared/launcher/schemeBuiltIns';
import {
  DEFAULT_SCHEME_STATE,
  type ListedScheme,
  MAX_CUSTOM_SCHEMES,
  type SchemeState,
  type SchemesView,
} from 'offlane-core/shared/launcher/schemeList';

/** The pages' messages about colour schemes. */
export const SCHEMES_IPC = {
  /** Settings: the list, and each change to it. Each change answers with
   *  the list as it then stands. */
  view: 'launcher-schemes:view',
  choose: 'launcher-schemes:choose',
  appearance: 'launcher-schemes:appearance',
  add: 'launcher-schemes:add',
  change: 'launcher-schemes:change',
  remove: 'launcher-schemes:remove',
  /** A scheme into a file the person names, and one out of a file they
   *  choose; main shows the dialogs and reads and writes the files. */
  exportFile: 'launcher-schemes:export-file',
  importFile: 'launcher-schemes:import-file',
  /** A scheme's link, put on the clipboard. */
  copyLink: 'launcher-schemes:copy-link',
  /** main → Settings: the list changed from elsewhere (a link added one). */
  changed: 'launcher-schemes:changed',
  /** The launcher's page: what it is drawn by. */
  inUse: 'launcher-scheme:in-use',
  /** main → the launcher's page: that changed. */
  inUseChanged: 'launcher-scheme:in-use-changed',
} as const;

/** Settings' way to the schemes, as the main window's preload offers it. */
export interface SchemesApi {
  view(): Promise<SchemesView>;
  choose(id: string): Promise<SchemesView>;
  setAppearance(appearance: Appearance): Promise<SchemesView>;
  /** Adds a scheme; answers the list and the id it was given. */
  add(scheme: SchemeBody): Promise<{ view: SchemesView; id: string }>;
  change(id: string, scheme: SchemeBody): Promise<SchemesView>;
  remove(id: string): Promise<SchemesView>;
  /** Whether a file was written: not if the person cancelled. */
  exportFile(id: string): Promise<boolean>;
  /** The list and the new scheme's id; null if the person cancelled. */
  importFile(): Promise<{ view: SchemesView; id: string } | null>;
  copyLink(id: string): Promise<void>;
  /** Calls `cb` when the list changes from elsewhere. Returns an
   *  unsubscribe. */
  onChanged(cb: (view: SchemesView) => void): () => void;
}

/** The core's topic for the schemes as they are after a change. */
export const SCHEMES_TOPIC = 'launcher:schemes';

/** The list as the core sends it before anything is heard from it: a new
 *  install's. */
export const FIRST_VIEW: SchemesView = Object.freeze({
  schemes: BUILT_IN_SCHEMES.map((scheme) => ({ ...scheme, builtIn: true })),
  chosen: DEFAULT_SCHEME_ID,
  appearance: DEFAULT_SCHEME_STATE.appearance,
});

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

/**
 * The list the core said, checked whole and made only of what a list
 * holds; null for anything else. The core is trusted no further than a
 * page is with what main draws by: one badly formed scheme, a choice that
 * names none, or more than there may be, and none of it is taken.
 */
export function schemesViewOf(raw: unknown): SchemesView | null {
  if (!isRecord(raw)) return null;
  const { schemes, chosen, appearance } = raw;
  if (!Array.isArray(schemes)) return null;
  if (schemes.length > BUILT_IN_SCHEMES.length + MAX_CUSTOM_SCHEMES) {
    return null;
  }
  if (!isAppearance(appearance)) return null;
  const listed: ListedScheme[] = [];
  const seen = new Set<string>();
  for (const one of schemes) {
    if (!isRecord(one) || !isSchemeId(one.id) || seen.has(one.id)) {
      return null;
    }
    if (one.builtIn !== isBuiltInScheme(one.id)) return null;
    let body: SchemeBody;
    try {
      body = schemeBodyOf(one);
    } catch {
      return null;
    }
    seen.add(one.id);
    listed.push({ id: one.id, ...body, builtIn: one.builtIn });
  }
  if (typeof chosen !== 'string' || !seen.has(chosen)) return null;
  return { schemes: listed, chosen, appearance };
}

/** A change the core made, as it answers one that adds a scheme: the list,
 *  and the id the scheme has. Null for anything else. */
export function schemeSavedOf(
  raw: unknown,
): { view: SchemesView; id: string } | null {
  if (!isRecord(raw)) return null;
  const view = schemesViewOf(raw.view);
  if (!view || typeof raw.id !== 'string') return null;
  const { id } = raw;
  return view.schemes.some((one) => one.id === id) ? { view, id } : null;
}

/** The kept state a list stands for: what is in use is worked out from
 *  it (schemeInUse). */
export const stateOfView = (view: SchemesView): SchemeState => ({
  chosen: view.chosen,
  appearance: view.appearance,
  custom: view.schemes
    .filter((one) => !one.builtIn)
    .map(({ builtIn: _builtIn, ...scheme }) => scheme),
});

/** Whether two schemes are the same: the same name, and every colour of
 *  both sets the same. */
export function sameScheme(a: SchemeBody, b: SchemeBody): boolean {
  if (a.name !== b.name) return false;
  return SCHEME_MODES.every((mode) =>
    SCHEME_TOKENS.every(
      (token) => a[mode][token].toLowerCase() === b[mode][token].toLowerCase(),
    ),
  );
}

const bodyOf = ({ name, light, dark }: Scheme): SchemeBody => ({
  name,
  light,
  dark,
});

/**
 * Which of the schemes the app kept itself (`kept`, read as it was kept)
 * the core is still to be given, in the order they were kept: those it
 * doesn't have already, so a move cut short and tried again never adds one
 * twice, and no more than it has room for.
 */
export function schemesToMove(
  kept: SchemeState,
  now: SchemesView,
): SchemeBody[] {
  const have = now.schemes.filter((one) => !one.builtIn);
  const room = Math.max(0, MAX_CUSTOM_SCHEMES - have.length);
  const moving: SchemeBody[] = [];
  for (const scheme of kept.custom) {
    const body = bodyOf(scheme);
    if (have.some((one) => sameScheme(one, body))) continue;
    if (moving.some((one) => sameScheme(one, body))) continue;
    moving.push(body);
  }
  return moving.slice(0, room);
}

/**
 * What to put in use once the app's schemes are in the core: the one that
 * was in use, under the id the core gave it, and the set that was used.
 * Only while the core still has a new install's choice (`before`, as it
 * was before the move): one the person made there since is theirs, and
 * stays. Null when nothing is to change.
 */
export function switchAfterMove(
  kept: SchemeState,
  before: SchemesView,
  after: SchemesView,
): { id?: string; appearance?: Appearance } | null {
  if (
    before.chosen !== DEFAULT_SCHEME_ID ||
    before.appearance !== DEFAULT_SCHEME_STATE.appearance
  ) {
    return null;
  }
  let id: string | undefined;
  if (isBuiltInScheme(kept.chosen)) {
    if (kept.chosen !== after.chosen) id = kept.chosen;
  } else {
    const was = kept.custom.find((one) => one.id === kept.chosen);
    const body = was && bodyOf(was);
    const found =
      body &&
      after.schemes.find((one) => !one.builtIn && sameScheme(one, body));
    if (found && found.id !== after.chosen) id = found.id;
  }
  const appearance =
    kept.appearance !== after.appearance ? kept.appearance : undefined;
  if (id === undefined && appearance === undefined) return null;
  return {
    ...(id !== undefined && { id }),
    ...(appearance !== undefined && { appearance }),
  };
}
