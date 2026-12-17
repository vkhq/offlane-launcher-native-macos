// What the page knows of engine downloads, kept in step with main: how
// each is going and what Settings › Engines lists; the sheet asked for,
// if one is, and the language sheet; and, by tool, the engine (or the
// engine's language) a person asked to download from that tool's page,
// which the tool switches to once it is there.

import { useEffect, useSyncExternalStore } from 'react';

import {
  type EngineDownload,
  type EngineDownloadsView,
  isGoing,
} from 'offlane-core/shared/engineDownloads';
import {
  languageKey,
  needsLanguage,
} from 'offlane-core/shared/engineLanguages';
import type { EngineArea, EngineOffer } from 'offlane-core/shared/engines';
import { liveStore } from '../liveStore';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/** What main says of the downloads; null until it has. */
const store = liveStore<EngineDownloadsView | null>(null, (set) => {
  // A page with no way to ask (most bench stories) never knows.
  if (!window.engineDownloads) return;
  let changed = false;
  window.engineDownloads.onChanged((view) => {
    changed = true;
    set(view);
  });
  window.engineDownloads
    .view()
    .then((view) => changed || set(view))
    .catch((error: unknown) =>
      console.warn('The engine downloads were not read:', error),
    );
});

export const useEngineDownloads = () =>
  useSyncExternalStore(store.subscribe, store.get);

/** Sets what main said, for a bench story with no main. */
export const setEngineDownloadsView = (view: EngineDownloadsView) =>
  store.set(view);

// The sheet.

/** An engine to show the sheet for, and who asked. */
export type SheetTarget = {
  area: EngineArea;
  id: string;
  /** One of the engine's languages, by its code, to download that (and
   *  whatever of the engine isn't here yet). */
  language?: string;
  /** The tool whose page asked: it switches to the engine once it is
   *  downloaded. */
  toolId?: string;
};

type SheetAsk = SheetTarget & {
  /** Told whether its download started. */
  done: (started: boolean) => void;
};

let asked: SheetAsk | null = null;
const sheetListeners = new Set<() => void>();
const setAsked = (next: SheetAsk | null) => {
  asked = next;
  sheetListeners.forEach((listener) => listener());
};

/** The sheet asked for, if one is. */
export const useSheetAsked = () =>
  useSyncExternalStore(
    (listener) => {
      sheetListeners.add(listener);
      return () => sheetListeners.delete(listener);
    },
    () => asked,
  );

/**
 * Shows the download sheet for an engine; resolves with whether its
 * download started (false on Cancel). Nothing downloads before the sheet's
 * Download is pressed. While one sheet is showing, another isn't opened
 * over it: a second press resolves false.
 */
export function openDownloadSheet(target: SheetTarget): Promise<boolean> {
  if (asked) return Promise.resolve(false);
  return new Promise((resolve) => {
    setAsked({
      ...target,
      done: (started) => {
        setAsked(null);
        if (started && target.toolId) {
          setPending(target.toolId, {
            engine: target.id,
            ...(target.language !== undefined && {
              language: target.language,
            }),
            seen: false,
          });
        }
        resolve(started);
      },
    });
  });
}

// The language sheet: the languages an engine offers, to choose one.

/** An engine to choose a language of, and who asked. */
export type LanguageTarget = Omit<SheetTarget, 'language'>;

let languagesAsked: LanguageTarget | null = null;
const languageListeners = new Set<() => void>();
const setLanguagesAsked = (next: LanguageTarget | null) => {
  languagesAsked = next;
  languageListeners.forEach((listener) => listener());
};

/** The language sheet asked for, if one is. */
export const useLanguagesAsked = () =>
  useSyncExternalStore(
    (listener) => {
      languageListeners.add(listener);
      return () => languageListeners.delete(listener);
    },
    () => languagesAsked,
  );

/** Shows the languages engine `target` offers, to choose one to download;
 *  not while a sheet of either kind is showing. */
export function openLanguageSheet(target: LanguageTarget): void {
  if (languagesAsked || asked) return;
  setLanguagesAsked(target);
}

/** Closes the language sheet. */
export const closeLanguageSheet = () => setLanguagesAsked(null);

/**
 * What choosing to download an engine opens: its sheet, or for one with
 * no language of its own (Mozilla's), its language sheet, as the engine
 * alone would do nothing.
 */
export function openEngineSheet(target: SheetTarget): void {
  if (target.language === undefined && needsLanguage(target.area, target.id)) {
    openLanguageSheet(target);
  } else void openDownloadSheet(target);
}

// Downloads asked for from a tool's page.

/** The engine a tool's page asked to download, with the language when
 *  one was, and whether its download has been seen under way yet (until
 *  it has, its absence means only that main hasn't said so). */
type Pending = { engine: string; language?: string; seen: boolean };

const pending = liveStore<Record<string, Pending>>({}, () => {});

function setPending(toolId: string, value: Pending | null) {
  const next = { ...pending.get() };
  if (value) next[toolId] = value;
  else delete next[toolId];
  pending.set(next);
}

/**
 * The download a tool's page shows in place of its button: the one asked
 * for from that tool, until it is done (when `use` switches the tool's
 * Engine option to it), stopped, or its failure is put aside; else, while
 * the tool can't run (`blocked`), any engine of its area under way. Null
 * when there is none. A language is done once the engine lists it.
 */
export function useToolDownload(
  toolId: string,
  area: EngineArea | null,
  offers: readonly EngineOffer[] | null,
  blocked: boolean,
  use: (engine: string) => void,
): {
  offer: EngineOffer;
  language?: string;
  download: EngineDownload | null;
} | null {
  const view = useEngineDownloads();
  const asks = useSyncExternalStore(pending.subscribe, pending.get);
  const ask = asks[toolId] ?? null;
  const offer = ask && offers?.find((one) => one.id === ask.engine);
  const key =
    ask &&
    (ask.language === undefined
      ? ask.engine
      : languageKey(ask.engine, ask.language));
  const download = key && view ? (view.downloads[key] ?? null) : null;
  // Done: the tool runs on it from now on. Seen going and now gone without
  // being done: stopped, so nothing more is shown.
  // A language counts once the engine lists it and nothing of it is still
  // coming: one of Mozilla's directions may have been here before.
  const ready =
    !!offer?.ready &&
    (ask?.language === undefined ||
      (!!offer.languages?.includes(ask.language) && !isGoing(download)));
  const gone = !!ask?.seen && !download && !ready;
  useEffect(() => {
    if (!ask) return;
    if (ready) {
      use(ask.engine);
      setPending(toolId, null);
    } else if (gone) setPending(toolId, null);
    else if (download && !ask.seen) {
      setPending(toolId, { ...ask, seen: true });
    }
  });
  if (ask && offer && !ready && !gone) {
    return {
      offer,
      ...(ask.language !== undefined && { language: ask.language }),
      download,
    };
  }
  if (!blocked || !view || !offers) return null;
  for (const candidate of offers) {
    const going = view.downloads[candidate.id];
    if (going && going.state !== 'error') {
      return { offer: candidate, download: going };
    }
  }
  return null;
}

/** Puts aside what a tool's page shows of a download that failed. */
export const dismissToolDownload = (toolId: string) => setPending(toolId, null);

// Actions. Each resolves with why it failed, in words, or null.

async function act(action: () => Promise<void>): Promise<string | null> {
  try {
    await action();
    return null;
  } catch (error) {
    return errorText(error);
  }
}

export const startEngineDownload = (
  area: EngineArea,
  id: string,
  language?: string,
) => act(() => window.engineDownloads.start(area, id, language));

export const cancelEngineDownload = (
  area: EngineArea,
  id: string,
  language?: string,
) => act(() => window.engineDownloads.cancel(area, id, language));

export const removeEnginePart = (id: string) =>
  act(() => window.engineDownloads.remove(id));

export const updateEngineFamily = (program: string) =>
  act(() => window.engineDownloads.update(program));
