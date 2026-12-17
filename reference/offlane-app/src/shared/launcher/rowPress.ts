// What a click on a row of the launcher's results, or a cell of its grids,
// does. The pointer resting on a row does nothing: the selection stays
// where the keys or a click left it. A click selects, as the arrow keys
// would, and a double click does what ↵ does, once.
// No Electron, Node or React imports, so the page and the unit tests load it.

/** What a click does: tick a file, select the row, run it, or nothing. */
export type RowPress = 'tick' | 'select' | 'run' | 'none';

/** A click as the page sees it: which click of a run of them it is (the
 *  event's `detail`), and whether ⌘ was held. */
export interface Press {
  count: number;
  command: boolean;
}

/**
 * What a click on a row does. The first click of a double click selects and
 * the second runs, so the row runs once, never once per click as well; a
 * third click in a row does nothing, so a row that asks before it runs, or
 * that starts a tool, still runs only once. ⌘-click ticks a file to hold
 * several together, and ⌘ with a double click adds nothing to that.
 */
export function rowPress(
  { count, command }: Press,
  tickable: boolean,
): RowPress {
  if (command) {
    if (count !== 1) return 'none';
    return tickable ? 'tick' : 'select';
  }
  if (count === 1) return 'select';
  if (count === 2) return 'run';
  return 'none';
}

/**
 * Whether pressing on a row keeps the keys where they are by cancelling the
 * press, so typing goes on in the search field at once. A row that can be
 * dragged out can't be cancelled, as that would stop the drag from
 * starting; it gives the keys back after the click instead.
 */
export const keepsKeysOnPress = (dragsOut: boolean) => !dragsOut;
