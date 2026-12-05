// Several file rows chosen at once, to be held together with ⇥. Rows are
// chosen by item id, so rows that arrive late never change what is chosen.
// No Electron, Node or React imports, so the page and the unit tests load it.
import { holdsFile } from './escape';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

/** The rows chosen, in the order they were chosen. */
export interface Ticks {
  ids: readonly string[];
  /** Where ⇧↓ and ⇧↑ extend from: the row first chosen with them. */
  anchor: string | null;
  /** What was chosen before the anchor was set, which extending keeps. */
  base: readonly string[];
}

export const NO_TICKS: Ticks = { ids: [], anchor: null, base: [] };

/** Whether a row can be chosen: a file or an output, not a folder. */
export const tickable = (item: LauncherItem | undefined) =>
  holdsFile(item) && !item?.folder;

/**
 * ⇧↓ (`step` 1) or ⇧↑ (−1): the selection moves to the next file row that
 * way, over any other kind of row, and every file row from where it began
 * to there is chosen. Going back the other way chooses fewer again.
 */
export function extendTicks(
  ticks: Ticks,
  rows: readonly LauncherItem[],
  active: number,
  step: 1 | -1,
): { ticks: Ticks; active: number } {
  let next = active + step;
  while (next >= 0 && next < rows.length && !tickable(rows[next])) next += step;
  if (next < 0 || next >= rows.length) return { ticks, active };
  const listed =
    ticks.anchor !== null && rows.some(({ id }) => id === ticks.anchor);
  const anchor = listed
    ? (ticks.anchor as string)
    : tickable(rows[active])
      ? rows[active].id
      : rows[next].id;
  const base = listed ? ticks.base : ticks.ids;
  const from = rows.findIndex(({ id }) => id === anchor);
  const range = rows
    .slice(Math.min(from, next), Math.max(from, next) + 1)
    .filter(tickable)
    .map(({ id }) => id);
  const ids = [...base.filter((id) => !range.includes(id)), ...range];
  return { ticks: { ids, anchor, base }, active: next };
}

/** ⌘-click: chooses a file row, or no longer; others stay chosen. */
export function toggleTick(ticks: Ticks, item: LauncherItem): Ticks {
  if (!tickable(item)) return ticks;
  const ids = ticks.ids.includes(item.id)
    ? ticks.ids.filter((id) => id !== item.id)
    : [...ticks.ids, item.id];
  return { ids, anchor: item.id, base: ids };
}

/** The chosen rows that are listed now, in the list's order: how ⇥ holds
 *  them. */
export const tickedInOrder = (
  ticks: Ticks,
  rows: readonly LauncherItem[],
): LauncherItem[] => rows.filter(({ id }) => ticks.ids.includes(id));

/** Whether a row is chosen, as a screen reader is told: with rows chosen,
 *  those; otherwise, the selected row. */
export const ariaSelected = (
  item: LauncherItem,
  active: boolean,
  ticks: Ticks,
): boolean => (ticks.ids.length > 0 ? ticks.ids.includes(item.id) : active);
