// SPDX-License-Identifier: GPL-3.0-or-later
import type { CatalogEntry, ToolGroupInfo } from 'offlane-core/shared';

import type { AppIcon } from '../components/icons';
import type { Tool } from '../toolkit/types';

// The core's tool catalogue says what each tool is; the app has the rest:
// its icon's drawing, its banner and its page, each in the tool's folder
// here. This joins the two, with the checks that keep one tool's mistake
// from stopping the others. Pure, so the tests run it as the pages do.

/** What the app has for the catalogue's tools. */
export type ToolPictures = {
  /** The drawing for an icon's name; undefined for one the app lacks. */
  icon: (name: string) => AppIcon | undefined;
  /** Drawn for a name the app has no drawing for. */
  fallbackIcon: AppIcon;
  /** A tool's banner, by `<group>/<id>`, for those that have one. */
  banners?: ReadonlyMap<string, string>;
  /**
   * The tools that have a page, as `<group>/<id>`. Given, a tool with no
   * page is left out, and a page with no tool is named as a problem; left
   * out, as the launcher does, pages aren't looked at.
   */
  pages?: readonly string[];
};

/** A group as the app lists it, with its icon drawn. */
export type GroupInfo = { id: string; name: string; icon: AppIcon };

/** The folder a tool's page and banner sit in, under src/tools. */
export const toolFolder = (group: string, id: string) => `${group}/${id}`;

/** The groups, in the catalogue's order, with their icons drawn. */
export function groupsWithIcons(
  groups: readonly ToolGroupInfo[],
  pictures: ToolPictures,
): GroupInfo[] {
  return groups.map((group) => ({
    id: group.id,
    name: group.name,
    icon: pictures.icon(group.icon) ?? pictures.fallbackIcon,
  }));
}

/**
 * The catalogue's tools as the app lists them, in the catalogue's order,
 * and what is wrong, in words for the console. A tool in a group the app
 * doesn't list, with an id another tool has, or (when pages are given)
 * without a page is left out; one whose icon the app can't draw is listed
 * with the fallback icon.
 */
export function toolsFromCatalog(
  catalog: readonly CatalogEntry[],
  groups: readonly ToolGroupInfo[],
  pictures: ToolPictures,
): { tools: Tool[]; problems: string[] } {
  const tools: Tool[] = [];
  const problems: string[] = [];
  const pages = pictures.pages && new Set(pictures.pages);
  for (const { group, manifest } of catalog) {
    const folder = toolFolder(group, manifest.id);
    const problem = (message: string) =>
      problems.push(`Tool ${folder} is left out: ${message}`);
    if (!groups.some((known) => known.id === group)) {
      problem(`"${group}" is not a group the catalogue lists.`);
    } else if (tools.some((other) => other.id === manifest.id)) {
      problem(`another group already has a tool "${manifest.id}".`);
    } else if (pages && !pages.has(folder)) {
      problem('it has no page.tsx.');
    } else {
      const icon = pictures.icon(manifest.icon);
      if (!icon) {
        problems.push(
          `Tool ${folder} has no drawing for its icon "${manifest.icon}".`,
        );
      }
      const banner = pictures.banners?.get(folder);
      tools.push({
        ...manifest,
        icon: icon ?? pictures.fallbackIcon,
        ...(banner !== undefined && { banner }),
        group,
      });
    }
  }
  for (const folder of pages ?? []) {
    if (
      !catalog.some(
        (entry) => toolFolder(entry.group, entry.manifest.id) === folder,
      )
    ) {
      problems.push(`The page in ${folder} has no tool in the catalogue.`);
    }
  }
  return { tools, problems };
}

/** `<group>/<id>` from a key that require.context gives for a file in a
 *  tool's folder, such as `./video/trim-video/page.tsx`. */
export const folderOfKey = (key: string) =>
  key.split('/').slice(1, 3).join('/');
