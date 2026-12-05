// What the ⌘K panel lists for what is typed in it: the actions in their
// groups, or those that match, best first. No Electron, Node or React
// imports, so the launcher page and the unit tests load it.
import { matchQuality, MIN_MATCH } from 'offlane-core/shared/launcher/rank';
import type {
  ActionDescriptor,
  ActionGroup,
} from 'offlane-core/shared/launcher/types';

/** How many tools are listed until something is typed. */
export const PANEL_TOOLS = 6;

/** Each group's heading; the first group has none, and the last is set
 *  apart by a line alone. */
export const GROUP_HEADINGS: Record<ActionGroup, string | null> = {
  main: null,
  file: 'File',
  tools: 'Tools',
  danger: null,
};

export interface PanelSection {
  group: ActionGroup | null;
  actions: ActionDescriptor[];
}

export interface PanelList {
  /** In order; the actions run on in this order from one to the next. */
  sections: PanelSection[];
  /** Tools left out until something is typed. */
  more: number;
}

/** How well an action matches what is typed, as the launcher's own list
 *  matches: by its title and the words it goes by. */
const matchOf = (filter: string, action: ActionDescriptor) =>
  matchQuality(filter, { title: action.title, keywords: action.keywords });

/**
 * The panel's list. With nothing typed: the actions by group, in the order
 * given (see orderActions), with only the first PANEL_TOOLS tools. Typed:
 * every action that matches, best first, one that can't be undone still
 * last; equal ones as given.
 */
export function panelList(
  actions: readonly ActionDescriptor[],
  filter: string,
): PanelList {
  if (!filter.trim()) {
    const sections: PanelSection[] = [];
    let more = 0;
    for (const action of actions) {
      const last = sections.at(-1);
      if (last?.group === action.group) {
        if (action.group === 'tools' && last.actions.length >= PANEL_TOOLS) {
          more += 1;
          continue;
        }
        last.actions.push(action);
      } else sections.push({ group: action.group, actions: [action] });
    }
    return { sections, more };
  }
  const found = actions
    .map((action, place) => ({ action, place, match: matchOf(filter, action) }))
    .filter(({ match }) => match >= MIN_MATCH)
    .sort(
      (a, b) =>
        Number(a.action.group === 'danger') -
          Number(b.action.group === 'danger') ||
        b.match - a.match ||
        a.place - b.place,
    )
    .map(({ action }) => action);
  return {
    sections: found.length > 0 ? [{ group: null, actions: found }] : [],
    more: 0,
  };
}
