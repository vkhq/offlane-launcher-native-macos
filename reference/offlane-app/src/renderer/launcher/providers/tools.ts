import type { ExternalToolId } from 'offlane-core/shared/externalTools';
import type { CantRun } from 'offlane-core/shared/launcher/cantRun';
import { ITEM_ACTIONS } from 'offlane-core/shared/launcher/commands';
import type { FileKind } from 'offlane-core/shared/fileKinds';
import {
  listsTool,
  toolsForKinds,
} from 'offlane-core/shared/launcher/fileTools';
import {
  FINDER_REFUSED_ID,
  type FinderContext,
} from 'offlane-core/shared/launcher/finder';
import type { Launch } from 'offlane-core/shared/launcher/launch';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';
import { catalog, groups } from 'offlane-core/shared';
import { fitsPicked, kindsToPick } from '../../../shared/acceptFiles';
import { WandSparkles } from '../../components/icons';
import type { ToolManifest } from '../../toolkit/types';
import { offeredCatalog, offeredGroups } from '../../tools/appTools';
import { toolsFromCatalog } from '../../tools/fromCatalog';
import { iconNamed } from '../../tools/icons';

// Offlane's tools, as launcher items, from the core's catalogue with the
// same checks as the main window (discover() in src/renderer/tools/index.ts),
// but without looking for their pages: importing that module would also
// bundle every tool's page into the launcher. The tools whose pages are
// still to come are left out here too.

/** A tool as the launcher lists it: its item and its manifest (for icons). */
export interface ToolEntry {
  item: LauncherItem;
  manifest: ToolManifest;
  /** Its group's id, e.g. "video". */
  group: string;
}

/** The groups the app lists. */
const shownGroups = offeredGroups(groups, catalog);

/**
 * The catalogue's tools in groups the app lists. One that fails a check is
 * left out with an error in the console.
 */
function discover(): ToolEntry[] {
  const { tools, problems } = toolsFromCatalog(
    offeredCatalog(catalog),
    shownGroups,
    {
      icon: iconNamed,
      fallbackIcon: WandSparkles,
    },
  );
  for (const problem of problems) console.error(problem);
  return tools.map(({ group, ...manifest }) => ({
    item: {
      id: `tool:${manifest.id}`,
      source: 'tool',
      title: manifest.name,
      subtitle: shownGroups.find((known) => known.id === group)?.name ?? group,
      keywords: manifest.keywords,
      description: manifest.description,
      actions: [...ITEM_ACTIONS.tool],
    },
    manifest,
    group,
  }));
}

const entries = discover();

// How each tool behaves with files held, from its launch.ts in the
// offlane-core package: pure, so the launcher page loads the same file the
// core runs, without the tool's page. Reached by its folder, as the
// package's exports name a tool's files one by one, never a folder of them.
const launchModules = require.context(
  '../../../../node_modules/offlane-core/tools',
  true,
  /^\.\/[^/]+\/[^/]+\/launch\.ts$/,
);

/** Each tool's launch, by tool id; a tool without one opens, as an editor
 *  does. */
export const toolLaunches: ReadonlyMap<string, Launch> = new Map(
  launchModules.keys().flatMap((key) => {
    const launch = launchModules<{ default?: Launch }>(key).default;
    return launch ? [[key.split('/')[2], launch] as const] : [];
  }),
);

/** Each tool by its item id: its manifest (for its icon) and group. */
export const toolEntries = new Map(
  entries.map((entry) => [entry.item.id, entry]),
);

/** Why this Mac can't run each tool it can't now, by tool id, as main
 *  says it. */
export type CantRunTools = Readonly<Record<string, CantRun>>;

/** A tool's item, dimmed with why this Mac can't run it, if it can't: it
 *  still opens, and its page says what to do. */
function withReason(entry: ToolEntry, cantRun: CantRunTools): LauncherItem {
  const why = Object.hasOwn(cantRun, entry.manifest.id)
    ? cantRun[entry.manifest.id]
    : undefined;
  return why
    ? { ...entry.item, subtitle: why.short, dimmed: why.words }
    : entry.item;
}

/**
 * The tools to list: those that are ready (`ready`), except one that waits
 * for a program the person installs (Download Video, on yt-dlp) until it is
 * turned on. A tool that isn't ready is listed only while its alias is
 * typed whole (`named`), so the alias still opens its page. One this Mac
 * can't run now (`cantRun`) is dimmed, saying why.
 */
export function listedToolItems(
  enabledExternal: readonly ExternalToolId[],
  ready: ReadonlySet<string>,
  named: (itemId: string) => boolean = () => false,
  cantRun: CantRunTools = {},
): LauncherItem[] {
  return listed(enabledExternal, ready, named).map((entry) =>
    withReason(entry, cantRun),
  );
}

/**
 * The tools the app pins (`featured`), by name, of those that are ready:
 * what the launcher suggests before anything is typed, where apps and use
 * leave room.
 */
export function featuredToolItems(
  enabledExternal: readonly ExternalToolId[],
  ready: ReadonlySet<string>,
  cantRun: CantRunTools = {},
): LauncherItem[] {
  return listed(enabledExternal, ready)
    .filter(({ manifest }) => manifest.featured)
    .map((entry) => withReason(entry, cantRun))
    .sort((a, b) => a.title.localeCompare(b.title));
}

const listed = (
  enabledExternal: readonly ExternalToolId[],
  ready: ReadonlySet<string>,
  named: (itemId: string) => boolean = () => false,
) =>
  entries.filter(({ item, manifest }) =>
    listsTool(manifest, ready, enabledExternal, named(item.id)),
  );

/** The tools that take all files of these kinds, as they are offered while
 *  files are being dragged: by name, as what is used most only main knows.
 *  Their real names aren't known until they are dropped, so they go by the
 *  names their types give them (`names`, see namesOfDrag): a tool that
 *  takes only some extensions, or reads only some documents, is offered
 *  for those alone, and for none when there are no names. */
export function toolsForDrag(
  kinds: readonly FileKind[],
  names: readonly string[] | null,
  enabledExternal: readonly ExternalToolId[],
  ready: ReadonlySet<string>,
): LauncherItem[] {
  const tools = toolsForKinds(
    kinds,
    listed(enabledExternal, ready).map(({ manifest }) => ({
      id: manifest.id,
      name: manifest.name,
      accepts: manifest.accepts ?? [],
      oneFile: manifest.oneFile,
      readsText: manifest.readsText,
      extensions: manifest.extensions,
      enabledBy: manifest.enabledBy,
    })),
    enabledExternal,
    {},
    0,
    names ?? undefined,
  );
  return tools.flatMap(({ id }) => toolEntries.get(`tool:${id}`)?.item ?? []);
}

/** What a tool offered for what is held is also found by: as it is when
 *  nothing is held, and by its name, for a row of one of its choices. */
export function toolWords(toolId: string, choice?: string) {
  const item = toolEntries.get(`tool:${toolId}`)?.item;
  return (
    item && {
      subtitle: item.subtitle,
      keywords: [item.title.toLowerCase(), ...(item.keywords ?? [])],
      description: item.description,
      own: toolLaunches.get(toolId)?.choices?.find(({ id }) => id === choice)
        ?.words,
    }
  );
}

/** The row that helps when macOS won't let Offlane ask Finder what is
 *  selected, until something is typed. */
export function finderItems(
  finder: FinderContext | null,
  query: string,
): LauncherItem[] {
  if (!finder || query.trim()) return [];
  return [
    {
      id: FINDER_REFUSED_ID,
      source: 'context',
      title: 'Allow Offlane to see Finder’s selection',
      actions: [...ITEM_ACTIONS.context],
    },
  ];
}

/** The kinds of file a tool takes, by its id (see kindsToPick); none for a
 *  tool that takes no file, which opens as it always has. */
export function toolKindsOf(toolId: string): readonly FileKind[] {
  const manifest = toolEntries.get(`tool:${toolId}`)?.manifest;
  return kindsToPick(manifest?.accepts ?? [], manifest?.extensions);
}

/** Whether a row found is a file the tool picked first takes (see
 *  fitsPicked), by its id. */
export const fitsToolFirst = (
  item: Pick<LauncherItem, 'source' | 'kind' | 'folder' | 'title'>,
  toolId: string,
  kinds: readonly FileKind[],
): boolean =>
  fitsPicked(
    item,
    kinds,
    toolEntries.get(`tool:${toolId}`)?.manifest.extensions,
  );
