// What the launcher suggests before anything is typed: what is used most,
// with room kept for Offlane's own tools, which people can't use if they
// never see them. No Electron, Node or React imports, so the launcher page
// and the unit tests load it.
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

/** How many suggestions there are. */
export const SUGGESTIONS = 5;

/** How many of them are tools, at least. */
export const SUGGESTED_TOOLS = 2;

/** The tools suggested after the app's pinned ones, in this order, while
 *  use hasn't put enough tools among the suggestions. */
export const SUGGESTED_TOOL_ORDER = [
  'tool:compress-video',
  'tool:trim-video',
  'tool:video-to-gif',
  'tool:extract-audio',
  'tool:convert-audio',
] as const;

/**
 * The tools to suggest where use leaves room, best first: the pinned ones
 * (`featured`), then those of SUGGESTED_TOOL_ORDER that are listed
 * (`listed`, only tools that can run), each once.
 */
export function toolsToSuggest(
  featured: readonly LauncherItem[],
  listed: readonly LauncherItem[],
): LauncherItem[] {
  const ordered = SUGGESTED_TOOL_ORDER.flatMap(
    (id) => listed.find((item) => item.id === id) ?? [],
  );
  const seen = new Set<string>();
  return [...featured, ...ordered].filter(({ id }) => {
    if (seen.has(id)) return false;
    seen.add(id);
    return true;
  });
}

/**
 * The suggestions: the items used most (`used`, best first, apps among
 * them), with at least SUGGESTED_TOOLS tools. A tool that was used counts;
 * any still wanting come from `tools` and take the last places, in place of
 * the apps least used, so what is used most still comes first. With too
 * little to fill the list, `fill` follows.
 */
export function mixSuggestions(
  used: readonly LauncherItem[],
  tools: readonly LauncherItem[],
  fill: readonly LauncherItem[] = [],
): LauncherItem[] {
  const top = used.slice(0, SUGGESTIONS);
  const usedTools = top.filter(({ source }) => source === 'tool').length;
  const shown = new Set(top.map(({ id }) => id));
  const extra = tools
    .filter(({ id }) => !shown.has(id))
    .slice(0, Math.max(0, SUGGESTED_TOOLS - usedTools));
  // The apps (and commands) used least give up their places, never a tool.
  let over = top.length + extra.length - SUGGESTIONS;
  const kept = [...top]
    .reverse()
    .filter(({ source }) => {
      if (over <= 0 || source === 'tool') return true;
      over -= 1;
      return false;
    })
    .reverse();
  const mixed = [...kept, ...extra];
  const taken = new Set(mixed.map(({ id }) => id));
  return [...mixed, ...fill.filter(({ id }) => !taken.has(id))].slice(
    0,
    SUGGESTIONS,
  );
}
