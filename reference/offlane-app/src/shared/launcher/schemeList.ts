// The person's colour schemes: which is chosen, which of its two sets is
// used, and those they made or were given. Every change is a pure function
// from one state to the next, so whatever keeps the state (a file today)
// only reads and writes it. No Electron, Node or React imports.
import {
  type Appearance,
  isAppearance,
  isSchemeId,
  MAX_SCHEME_NAME,
  readableScheme,
  rgbaOf,
  type Scheme,
  type SchemeBody,
  schemeBodyOf,
  type SchemeColours,
  type SchemeMode,
  schemeNameOf,
  withAlpha,
} from './scheme';
import {
  BUILT_IN_SCHEMES,
  DEFAULT_SCHEME_ID,
  isBuiltInScheme,
} from './schemeBuiltIns';

/** What is kept. */
export interface SchemeState {
  /** The scheme in use, by id. */
  chosen: string;
  /** Which of its sets is used. */
  appearance: Appearance;
  /** The schemes that aren't Offlane's own, oldest first. */
  custom: Scheme[];
}

/** The most schemes of the person's own that are kept. */
export const MAX_CUSTOM_SCHEMES = 50;

/** What a new install has: the launcher as it has always been drawn. */
export const DEFAULT_SCHEME_STATE: SchemeState = Object.freeze({
  chosen: DEFAULT_SCHEME_ID,
  appearance: 'dark',
  custom: [],
}) as SchemeState;

/** Every scheme there is: Offlane's own, then the person's. */
export const schemesOf = (state: SchemeState): Scheme[] => [
  ...BUILT_IN_SCHEMES,
  ...state.custom,
];

/** The scheme with this id, if there is one. */
export const schemeWithId = (
  state: SchemeState,
  id: string,
): Scheme | undefined => schemesOf(state).find((scheme) => scheme.id === id);

/**
 * The state that was kept, as far as it can be read. Whatever kept it is
 * not trusted more than a page is: a scheme that is badly formed is left
 * out, a choice that names none falls back to Offlane's own, and anything
 * unreadable gives a new install's state. A scheme kept before a contrast
 * rule tightened is still read: it was allowed when it was saved.
 */
export function schemeStateOf(raw: unknown): SchemeState {
  if (typeof raw !== 'object' || raw === null) return DEFAULT_SCHEME_STATE;
  const given = raw as Record<string, unknown>;
  const custom: Scheme[] = [];
  const seen = new Set<string>();
  for (const one of Array.isArray(given.custom) ? given.custom : []) {
    if (custom.length >= MAX_CUSTOM_SCHEMES) break;
    const id = (one as { id?: unknown } | null)?.id;
    if (!isSchemeId(id) || isBuiltInScheme(id) || seen.has(id)) continue;
    try {
      custom.push({ id, ...schemeBodyOf(one) });
      seen.add(id);
    } catch {
      // Left out: the rest are still the person's.
    }
  }
  const state: SchemeState = {
    chosen: DEFAULT_SCHEME_ID,
    appearance: isAppearance(given.appearance)
      ? given.appearance
      : DEFAULT_SCHEME_STATE.appearance,
    custom,
  };
  if (isSchemeId(given.chosen) && schemeWithId(state, given.chosen)) {
    state.chosen = given.chosen;
  }
  return state;
}

/** With this scheme in use. Throws for one there isn't. */
export function withChosen(state: SchemeState, id: unknown): SchemeState {
  if (!isSchemeId(id) || !schemeWithId(state, id)) {
    throw new Error('There is no such colour scheme.');
  }
  return { ...state, chosen: id };
}

/** With this choice of which set is used. */
export function withAppearance(state: SchemeState, raw: unknown): SchemeState {
  if (!isAppearance(raw)) throw new Error('Invalid request');
  return { ...state, appearance: raw };
}

/**
 * With a scheme added, under `newId`. Refused, saying why, if it is badly
 * formed, if any of its text can't be read well enough, or if there are as
 * many as are kept already.
 */
export function withAdded(
  state: SchemeState,
  raw: unknown,
  newId: string,
): SchemeState {
  const body = readableScheme(raw);
  if (state.custom.length >= MAX_CUSTOM_SCHEMES) {
    throw new Error(
      `Offlane keeps up to ${MAX_CUSTOM_SCHEMES} colour schemes of your own. Remove one first.`,
    );
  }
  if (!isSchemeId(newId) || schemeWithId(state, newId)) {
    throw new Error('The colour scheme couldn’t be added. Try again.');
  }
  return { ...state, custom: [...state.custom, { id: newId, ...body }] };
}

/**
 * With one of the person's schemes changed. Refused, saying why, for one of
 * Offlane's own, one there isn't, or a change that is badly formed or
 * leaves text that can't be read well enough.
 */
export function withChanged(
  state: SchemeState,
  id: unknown,
  raw: unknown,
): SchemeState {
  if (!isSchemeId(id) || !state.custom.some((scheme) => scheme.id === id)) {
    throw new Error(
      isSchemeId(id) && isBuiltInScheme(id)
        ? 'Offlane’s own colour schemes can’t be changed. Duplicate it first.'
        : 'There is no such colour scheme.',
    );
  }
  const body = readableScheme(raw);
  return {
    ...state,
    custom: state.custom.map((scheme) =>
      scheme.id === id ? { id, ...body } : scheme,
    ),
  };
}

/** With one of the person's schemes gone; if it was in use, Offlane's own
 *  is. Refused for one of Offlane's own, or one there isn't. */
export function withRemoved(state: SchemeState, id: unknown): SchemeState {
  if (!isSchemeId(id) || !state.custom.some((scheme) => scheme.id === id)) {
    throw new Error(
      isSchemeId(id) && isBuiltInScheme(id)
        ? 'Offlane’s own colour schemes can’t be removed.'
        : 'There is no such colour scheme.',
    );
  }
  return {
    ...state,
    chosen: state.chosen === id ? DEFAULT_SCHEME_ID : state.chosen,
    custom: state.custom.filter((scheme) => scheme.id !== id),
  };
}

/** A name for a copy of a scheme that none of `taken` has: “Sand Copy”,
 *  then “Sand Copy 2”, cut to fit. */
export function copyName(taken: readonly string[], name: string): string {
  for (let count = 1; ; count += 1) {
    const ending = count === 1 ? ' Copy' : ` Copy ${count}`;
    const tried = schemeNameOf(
      `${name.slice(0, MAX_SCHEME_NAME - ending.length).trim()}${ending}`,
    );
    if (!taken.includes(tried)) return tried;
  }
}

/** Which set is used while macOS is dark, or isn't. */
export const modeOf = (
  appearance: Appearance,
  systemDark: boolean,
): SchemeMode =>
  appearance === 'system' ? (systemDark ? 'dark' : 'light') : appearance;

/** What the launcher is drawn by now. */
export interface SchemeInUse {
  mode: SchemeMode;
  /** The set to draw by; null for the launcher's own dark colours, which
   *  its CSS already has, Increase Contrast's among them. */
  colours: SchemeColours | null;
}

/** How much of the panel's material a tint lets through, at most, while
 *  the material is the other appearance's: next to none, so a light set
 *  isn't greyed by dark glass behind it. */
const MISMATCHED_TINT = 0.94;

/**
 * What the launcher is drawn by, for this state. `material` is the
 * appearance the panel's glass was made in, which stays as it is until the
 * panel is next made: while the set in use is the other one, its tint is
 * drawn nearly solid over it.
 */
export function schemeInUse(
  state: SchemeState,
  systemDark: boolean,
  material?: SchemeMode,
): SchemeInUse {
  const mode = modeOf(state.appearance, systemDark);
  const matches = material === undefined || material === mode;
  if (state.chosen === DEFAULT_SCHEME_ID && mode === 'dark' && matches) {
    return { mode, colours: null };
  }
  const scheme =
    schemeWithId(state, state.chosen) ?? (BUILT_IN_SCHEMES[0] as Scheme);
  const colours = scheme[mode];
  if (matches || rgbaOf(colours.tint).a >= MISMATCHED_TINT) {
    return { mode, colours };
  }
  return {
    mode,
    colours: { ...colours, tint: withAlpha(colours.tint, MISMATCHED_TINT) },
  };
}

/** A scheme as Settings lists it. */
export interface ListedScheme extends Scheme {
  /** One of Offlane's own: it can be chosen and duplicated, not changed. */
  builtIn: boolean;
}

/** The schemes as Settings shows them. */
export interface SchemesView {
  schemes: ListedScheme[];
  chosen: string;
  appearance: Appearance;
}

export const schemesView = (state: SchemeState): SchemesView => ({
  schemes: schemesOf(state).map((scheme) => ({
    ...scheme,
    builtIn: isBuiltInScheme(scheme.id),
  })),
  chosen: state.chosen,
  appearance: state.appearance,
});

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
