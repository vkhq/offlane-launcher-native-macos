// The keys around a click on a row or a cell that drags out. Pressing on it
// can't be cancelled without stopping the drag, so the search field loses
// the keys for a moment; they are given back once the click is done, so
// that typing goes on and ↵ runs the row clicked.

/** The element that has the keys, if any has. */
export const focusedElement = () =>
  document.activeElement instanceof HTMLElement ? document.activeElement : null;

/** Gives the keys back to what had them when a row was pressed, and
 *  forgets it. Nothing was kept for a press that was cancelled. */
export function giveKeysBack(keys: { current: HTMLElement | null }) {
  const had = keys.current;
  keys.current = null;
  if (had && had.isConnected && had !== document.activeElement) had.focus();
}
