import { type LazyExoticComponent, lazy } from 'react';

import { catalog, groups } from 'offlane-core/shared';
import type { Options } from 'offlane-core/shared/tools';
import { WandSparkles } from '../components/icons';
import type {
  StandardTool,
  StandardToolPage,
  SteppedToolPage,
} from '../toolkit/standardTool';
import type { Tool, ToolGroup, ToolPage } from '../toolkit/types';
import {
  folderOfKey,
  groupsWithIcons,
  toolFolder,
  toolsFromCatalog,
} from './fromCatalog';
import { offeredCatalog, offeredGroups, withAppTools } from './appTools';
import { iconNamed } from './icons';

export type { Tool, ToolGroup } from '../toolkit/types';

// What each tool is comes from the core's catalogue (less the tools whose
// pages are still to come, see TOOLS_TO_COME); its page and its
// banner are in its folder here, src/tools/<group>/<id>/, found by the
// bundler. Manifests are there at once, as the sidebar, Home and search list
// them; each page loads the first time it is opened.
const pages = require.context(
  '../../tools',
  true,
  /^\.\/[^/]+\/[^/]+\/page\.tsx$/,
  'lazy',
);
const bannerFiles = require.context(
  '../../tools',
  true,
  /^\.\/[^/]+\/[^/]+\/banner\.webp$/,
);

const pageKey = (tool: Tool) => `./${toolFolder(tool.group, tool.id)}/page.tsx`;

/** Each banner's address, by `<group>/<id>`: a picture is imported as the
 *  address it is served at. */
const banners = new Map(
  bannerFiles.keys().map((key) => {
    const file = bannerFiles<string | { default: string }>(key);
    return [folderOfKey(key), typeof file === 'string' ? file : file.default];
  }),
);

/** The groups the app lists. */
const shownGroups = offeredGroups(groups, catalog);

const pictures = {
  icon: iconNamed,
  fallbackIcon: WandSparkles,
  banners,
  pages: pages.keys().map(folderOfKey),
};

/**
 * The tools whose parts are all there. One that is not is left out with an
 * error in the console, so a mistake in one tool never stops the others.
 */
function discover(): Tool[] {
  const { tools: found, problems } = toolsFromCatalog(
    withAppTools(offeredCatalog(catalog)),
    shownGroups,
    pictures,
  );
  for (const problem of problems) console.error(problem);
  return found;
}

const byName = (a: Tool, b: Tool) => a.name.localeCompare(b.name);
const found = discover();

/**
 * The groups in display order, each with its tools in alphabetical order. The
 * sidebar, quick search and Home page all list tools from here. Every tool
 * gets its own route at `/<id>`.
 */
export const toolGroups: ToolGroup[] = groupsWithIcons(
  shownGroups,
  pictures,
).map((group) => ({
  ...group,
  tools: found.filter((tool) => tool.group === group.id).sort(byName),
}));

export const tools: Tool[] = toolGroups.flatMap((group) => group.tools);

/** The tools offered first: in the sidebar's Pinned list. */
export const featuredTools = tools.filter((tool) => tool.featured);

type PageModule = { default: ToolPage };

/** Pages already loaded, so they can show without waiting. */
const ready = new Map<string, ToolPage>();
/** Pages first shown before they had loaded; each keeps its stand-in. */
const waiting = new Map<string, LazyExoticComponent<ToolPage>>();

const load = (tool: Tool) =>
  pages<Promise<PageModule>>(pageKey(tool)).then((module) => {
    ready.set(tool.id, module.default);
    return module;
  });

/**
 * The tool's page. One already loaded shows at once; otherwise a stand-in
 * loads it and shows it when it arrives. A tool always gets the same one, so
 * its page never remounts when its code arrives.
 */
export function pageOf(tool: Tool): ToolPage {
  const pending = waiting.get(tool.id);
  if (pending) return pending;
  const page = ready.get(tool.id);
  if (page) return page;
  const stand = lazy(() => load(tool));
  waiting.set(tool.id, stand);
  return stand;
}

/**
 * The form of a standard tool (its input, options and action), or the one a
 * tool with a page of its own has as a later step, loading its page if need
 * be; null for a tool with a page of its own and no such form, which can't
 * be a step.
 */
export const configOf = (tool: Tool): Promise<StandardTool<Options> | null> =>
  load(tool).then((module) => {
    const page = module.default as Partial<StandardToolPage & SteppedToolPage>;
    // A tool whose list is its page (Batch Rename's names, all shown before
    // anything happens) opens in a tab of its own: a step has no list.
    if (page.config?.list) return null;
    return page.config ?? page.step ?? null;
  });

/**
 * Loads every tool's page in the background, a few at a time, once the
 * window is idle, so a tool opens at once even the first time. Starting up
 * still loads only the manifests.
 */
export function preloadPages() {
  const queue = tools.filter((tool) => !ready.has(tool.id));
  const next = (): Promise<void> | undefined => {
    const tool = queue.shift();
    return tool && load(tool).then(next, next);
  };
  const start = () => {
    for (let lane = 0; lane < 4; lane += 1) void next();
  };
  if ('requestIdleCallback' in window) requestIdleCallback(start);
  else setTimeout(start, 500);
}
