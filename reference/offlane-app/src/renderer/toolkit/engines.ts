import { useMemo, useSyncExternalStore } from 'react';

import {
  type EngineArea,
  type EngineOffer,
  type EngineView,
  SOURCE_AREA,
  firstEngine,
  languageChoices,
  resolveEngine,
} from 'offlane-core/shared/engines';
import type { Reason } from 'offlane-core/shared/helper/reasons';
import type { CantRun } from 'offlane-core/shared/launcher/cantRun';
import {
  type EngineFiles,
  offersForFiles,
} from 'offlane-core/shared/media/engines';
import {
  type MacChoiceSetting,
  type Options,
  engineOption,
} from 'offlane-core/shared/tools';
import { openLanguageSheet } from '../engines/downloads';
import { liveStore } from '../liveStore';
import { openSettings } from '../settingsModal';
import { outOfReach } from './readiness';
import { useMacView } from './ready';

/** What main says each tool's engines are (see EngineView); null until it
 *  has. */
const store = liveStore<EngineView | null>(null, (set) => {
  if (!window.engines) return;
  // Its changes from now on, then how it stands, unless a change came first.
  let changed = false;
  window.engines.onChanged((view) => {
    changed = true;
    set(view);
  });
  window.engines
    .view()
    .then((view) => changed || set(view))
    .catch((error: unknown) =>
      console.warn('The engines tools offer were not read:', error),
    );
});

/** No files: what a tool offers before it is given any. */
const noFiles: EngineFiles = { inputs: [], attachments: {} };

/**
 * The engines tool `toolId` offers, kept up to date; null until known.
 * With `files`, as they stand for those files: macOS's is held back where
 * it can't read one, as main holds it back for the run.
 */
export function useEngineOffers(
  toolId: string,
  files: EngineFiles = noFiles,
): readonly EngineOffer[] | null {
  const view = useSyncExternalStore(store.subscribe, store.get);
  const offers = view ? (view[toolId] ?? []) : null;
  // Worked out again only when the names change, not at each render.
  const key = JSON.stringify(files);
  return useMemo(
    () => offers && offersForFiles(toolId, offers, JSON.parse(key)),
    [toolId, offers, key],
  );
}

/**
 * The engine `area`'s work runs on for a tool whose Engine option is for
 * other work (Burn In Subtitles hears speech on the first: macOS's where it
 * can, else one downloaded), as main resolves it; null for no area, or
 * while it isn't known. Every tool with an Engine option for the area
 * lists the same engines, so the first such tool's are taken.
 */
export function useAreaEngine(area: EngineArea | null): EngineOffer | null {
  const view = useSyncExternalStore(store.subscribe, store.get);
  return useMemo(() => {
    if (!area || !view) return null;
    const offers = Object.values(view).find((list) => list[0]?.area === area);
    return offers ? firstEngine(offers) : null;
  }, [area, view]);
}

/** Every engine of `area` (Whisper's sizes, say), ready or not, as the
 *  first tool offering them lists them; null while they aren't known. */
export function useAreaOffers(area: EngineArea): readonly EngineOffer[] | null {
  const view = useSyncExternalStore(store.subscribe, store.get);
  if (!view) return null;
  return Object.values(view).find((list) => list[0]?.area === area) ?? [];
}

/**
 * A Language option as it stands with `engine` (the tool's own engine,
 * if it has one): the languages and Automatic of the engine that does its
 * work, a downloaded engine having its own (see languageChoices), else
 * this Mac's list; `list` is undefined while that isn't known, which for
 * a tool with an Engine option (`hasEngine`) includes while its engine
 * isn't, so a language only a downloaded engine has isn't let go of for
 * the Mac's list in the meantime. `adds` is the engine whose languages
 * it lists when the option ends with "Add Language…", to add one to.
 */
export function useLanguageChoices(
  setting: MacChoiceSetting | null,
  engine: EngineOffer | null,
  hasEngine: boolean,
): {
  setting: MacChoiceSetting | null;
  list: readonly string[] | undefined;
  adds: Pick<EngineOffer, 'id' | 'area'> | null;
} {
  const view = useMacView();
  const area = setting ? SOURCE_AREA[setting.source] : null;
  const own = engine && engine.area === area;
  const other = useAreaEngine(own ? null : area);
  if (!setting) return { setting, list: undefined, adds: null };
  const doing = own ? engine : other;
  const { list, automatic, adds } = languageChoices(
    setting.source,
    view?.choices ?? {},
    hasEngine && !engine ? undefined : doing,
    setting.automatic,
  );
  const { automatic: _was, ...rest } = setting;
  return {
    setting: { ...rest, ...(automatic && { automatic }) },
    list,
    adds: adds && doing ? { id: doing.id, area: doing.area } : null,
  };
}

/** Why no engine of `tool` can run on this Mac, kept up to date; null
 *  while one can, or it isn't known (see outOfReach). */
export function useOutOfReach(tool: { id: string }): CantRun | null {
  const offers = useEngineOffers(tool.id);
  const view = useMacView();
  return useMemo(
    () => outOfReach(tool.id, offers, view),
    [tool.id, offers, view],
  );
}

/** The names of `inputs` and of the file chosen for each file option, as
 *  useEngineOffers takes them. */
export function engineFiles(
  inputs: readonly ({ name: string } | string | null | undefined)[],
  attachments: Readonly<Record<string, { name: string } | undefined>>,
): EngineFiles {
  return {
    inputs: inputs.flatMap((input) =>
      input && typeof input !== 'string' ? [input.name] : [],
    ),
    attachments: Object.fromEntries(
      Object.entries(attachments).flatMap(([key, file]) =>
        file ? [[key, file.name]] : [],
      ),
    ),
  };
}

/** The engine `values` run on, of `offers`; null for a tool without an
 *  Engine option, or while its engines aren't known. */
export function chosenEngine(
  options: Options,
  values: Readonly<Record<string, unknown>>,
  offers: readonly EngineOffer[] | null,
): EngineOffer | null {
  const found = engineOption(options);
  if (!found || !offers) return null;
  return resolveEngine(offers, String(values[found[0]] ?? ''));
}

/**
 * Why a tool with an Engine option can't run on the engine chosen: macOS's
 * reason, if that is the one; null if it can run. Undefined for a tool
 * without one, or while its engines aren't known, when the Mac's reason
 * for the tool holds instead.
 */
export function engineReason(
  options: Options,
  values: Readonly<Record<string, unknown>>,
  offers: readonly EngineOffer[] | null,
): Reason | null | undefined {
  const offer = chosenEngine(options, values, offers);
  if (!offer) return undefined;
  return offer.ready ? null : offer.reason;
}

/** Engines are downloaded and removed in Settings › Engines. */
export const manageEngines = () => openSettings('engines');

/** "Add Language…", for an engine whose languages are downloaded one by
 *  one: the sheet of its languages, to download one. The tool whose page
 *  asked switches to the engine once the language is here. */
export const addLanguage = (
  engine: Pick<EngineOffer, 'id' | 'area'>,
  toolId?: string,
) => openLanguageSheet({ area: engine.area, id: engine.id, toolId });
