// The rows offered for whatever was typed, as Settings › Launcher orders
// and hides them: what a move or a switch there asks the core to keep. The
// core arranges the rows themselves (arrangeFallbacks). No Electron, Node or
// React imports, so the unit tests can load it.
import type {
  NoMatchChoice,
  NoMatchRows,
} from 'offlane-core/shared/launcher/fallbacks';

/**
 * The order to keep once the row `id` has moved one place up (`by` -1) or
 * down (`by` 1) among those listed: every row's id, so that rows the core
 * had only in their own order stay where they are seen. Null where there is
 * nothing to change: no such row, or it is at that end already.
 */
export function movedOrder(
  choices: readonly NoMatchChoice[],
  id: string,
  by: -1 | 1,
): string[] | null {
  const from = choices.findIndex((choice) => choice.id === id);
  const to = from + by;
  if (from === -1 || to < 0 || to >= choices.length) return null;
  const order = choices.map((choice) => choice.id);
  [order[from], order[to]] = [order[to], order[from]];
  return order;
}

/** The rows never listed, once the row `id` is shown or hidden: the others
 *  as they were. */
export function hiddenWith(
  choices: readonly NoMatchChoice[],
  id: string,
  shown: boolean,
): string[] {
  return choices
    .filter((choice) => (choice.id === id ? !shown : !choice.shown))
    .map((choice) => choice.id);
}

/** A move as a change to the setting, or null for none. */
export const moveChange = (
  choices: readonly NoMatchChoice[],
  id: string,
  by: -1 | 1,
): Partial<NoMatchRows> | null => {
  const order = movedOrder(choices, id, by);
  return order && { order };
};
