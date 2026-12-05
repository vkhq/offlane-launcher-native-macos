// What the keys do in the ⌘K menu, and which of its items typing selects.
// No Electron, Node or React imports, so the launcher page and the unit
// tests load it.
import { normalize } from 'offlane-core/shared/launcher/normalize';

/** A key pressed in the menu's filter field, as the page sees it. */
export interface MenuKeyPress {
  key: string;
  metaKey: boolean;
}

/** What a key does: moves the selection to an item, runs the selected one,
 *  closes the menu, or keeps the keys in it; null leaves it to the field. */
export type MenuKeyEffect =
  | { kind: 'select'; index: number }
  | { kind: 'run' }
  | { kind: 'close' }
  | { kind: 'stay' }
  | null;

/**
 * What a key does in a menu of `count` items with `selected` chosen. ↑ and
 * ↓ go round from one end to the other, ↵ runs, Esc closes it and so does
 * ⌘K, which opened it. ⇥ stays: the keys don't leave an open menu for what
 * lies under it. Everything else is typed into the filter.
 */
export function menuKey(
  press: MenuKeyPress,
  selected: number,
  count: number,
): MenuKeyEffect {
  if (press.key === 'ArrowDown' || press.key === 'ArrowUp') {
    if (count === 0) return { kind: 'stay' };
    const step = press.key === 'ArrowDown' ? 1 : -1;
    return { kind: 'select', index: (selected + step + count) % count };
  }
  if (press.key === 'Enter') return { kind: 'run' };
  if (press.key === 'Escape' || (press.key === 'k' && press.metaKey)) {
    return { kind: 'close' };
  }
  if (press.key === 'Tab') return { kind: 'stay' };
  return null;
}

/**
 * Which item typing selects: the first whose name begins with what is
 * typed, as in any menu; failing that, the first, which is the best match.
 */
export function typeSelect(titles: readonly string[], typed: string): number {
  const start = normalize(typed.trim());
  if (!start) return 0;
  const found = titles.findIndex((title) => normalize(title).startsWith(start));
  return Math.max(0, found);
}
