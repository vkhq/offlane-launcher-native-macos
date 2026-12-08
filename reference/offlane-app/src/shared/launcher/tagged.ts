// "#work": the quicklinks tagged work, in a section of their own. What is
// asked and which are tagged is the core's to say; this only puts the two
// together for the page's list. No Electron, Node or React imports, so the
// launcher page and the unit tests load it.
import {
  type QuicklinkSummary,
  quicklinkItem,
  taggedWith,
  tagQuery,
} from 'offlane-core/shared/launcher/quicklinks';
import { rank, type RankContext } from 'offlane-core/shared/launcher/rank';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

/** What the section of tagged quicklinks is called. */
export const TAGGED_HEADING = 'Quicklinks';

/**
 * The quicklinks a query asks for by tag, as rows: those with a tag that
 * starts with what follows the #, by name; or, with more words after it
 * ("#work jira"), those of them the words match, best first. Null for a
 * query that isn't one, or that finds none: it is then searched as any
 * other, so a # typed for something else still finds it.
 */
export function taggedRows(
  query: string,
  links: readonly QuicklinkSummary[],
  context: RankContext,
  limit: number,
): LauncherItem[] | null {
  const asked = tagQuery(query);
  if (!asked) return null;
  const tagged = taggedWith(links, asked.tag).map((link) =>
    quicklinkItem(link),
  );
  const found = asked.rest
    ? rank(asked.rest, tagged, context, limit)
    : tagged.slice(0, limit);
  return found.length > 0 ? found : null;
}
