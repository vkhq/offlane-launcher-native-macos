import type { ExternalToolId } from '../../../shared/externalTools';
import type { CantRun } from '../../../shared/launcher/cantRun';
import { ITEM_ACTIONS } from '../../../shared/launcher/commands';
import type { FileKind } from '../../../shared/fileKinds';
import { listsTool, toolsForKinds } from '../../../shared/launcher/fileTools';
import {
  FINDER_REFUSED_ID,
  type FinderContext,
} from '../../../shared/launcher/finder';
import type { Launch } from '../../../shared/launcher/launch';
import type { LauncherItem } from '../../../shared/launcher/types';
import { groups } from '../../../tools/groups';
import type { ToolManifest } from '../../toolkit/types';

// Offlane's tools, as launcher items. Found the way the main window finds
// them (discover() in src/renderer/tools/index.ts), but from their
// manifests alone: importing that module would also bundle every tool's
// page into the launcher.
const manifests = require.context(
  '../../../tools',
  true,
  /^\.\/[^/]+\/[^/]+\/manifest\.ts$/,
);

/** A tool as the launcher lists it: its item and its manifest (for icons). */
export interface ToolEntry {
  item: LauncherItem;
  manifest: ToolManifest;
  /** Its group's id (src/tools/groups.ts), e.g. "video". */
  group: string;
}

/**
 * The tools whose folders are well formed, with the same checks as the
 * main window: the id is its folder's name, and its group is a known one.
 * One that fails is left out with an error in the console.
 */
function discover(): ToolEntry[] {
  const found: ToolEntry[] = [];
  for (const key of manifests.keys()) {
    const [, groupId, folder] = key.split('/');
    const problem = (message: string) =>
      console.error(`Tool ${key.slice(2)} is left out: ${message}`);
    const manifest = manifests<{ default?: ToolManifest }>(key).default;
    const group = groups.find((known) => known.id === groupId);
    if (!manifest) {
      problem('its manifest has no default export (see defineTool).');
    } else if (manifest.id !== folder) {
      problem(`its id "${manifest.id}" should be its folder's name.`);
    } else if (!group) {
      problem(`"${groupId}" is not a group listed in src/tools/groups.ts.`);
    } else if (found.some((other) => other.manifest.id === manifest.id)) {
      problem(`another group already has a tool "${manifest.id}".`);
    } else {
      found.push({
        item: {
          id: `tool:${manifest.id}`,
          source: 'tool',
          title: manifest.name,
          subtitle: group.name,
          keywords: manifest.keywords,
          description: manifest.description,
          actions: [...ITEM_ACTIONS.tool],
        },
        manifest,
        group: group.id,
      });
    }
  }
  return found;
}

const entries = discover();

// How each tool behaves with files held, from its launch.ts: pure, so the
// launcher page loads it as main does, without the tool's page.
const launchModules = require.context(
  '../../../tools',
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
 *  files are being dragged: by name, as what is used most only main knows. */
export function toolsForDrag(
  kinds: readonly FileKind[],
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
      enabledBy: manifest.enabledBy,
    })),
    enabledExternal,
    {},
    0,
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

/** Every kind of file, for a tool that takes any. */
const ANY_KIND: readonly FileKind[] = [
  'video',
  'audio',
  'image',
  'pdf',
  'file',
];

/** The kinds of file a tool takes, by its id; none for a tool that takes
 *  no file, which opens as it always has. */
export function toolKindsOf(toolId: string): readonly FileKind[] {
  const accepts = toolEntries.get(`tool:${toolId}`)?.manifest.accepts ?? [];
  return accepts.includes('file') ? ANY_KIND : accepts;
}
