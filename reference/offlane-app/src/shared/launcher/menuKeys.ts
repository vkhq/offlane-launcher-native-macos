// What the keys do in the ⌘K menu, and which of its items typing selects.
// How the selection moves, and what → and ← do with a sub-menu, is the
// core's (actionMenu.ts), so every launcher moves alike; what is added here
// is only what the filter field needs. No Electron, Node or React imports,
// so the launcher page and the unit tests load it.
import {
  type MenuKey,
  type MenuState,
  type MenuStep,
  menuKey as menuStep,
} from 'offlane-core/shared/launcher/actionMenu';
import {
  DEFAULT_MOVE_KEYS,
  type MoveKeys,
  moveOf,
} from 'offlane-core/shared/launcher/moveKeys';
import { normalize } from 'offlane-core/shared/launcher/normalize';
import type { ActionDescriptor } from 'offlane-core/shared/launcher/types';

/** A key pressed in the menu's filter field, as the page sees it. */
export interface MenuKeyPress {
  key: string;
  metaKey: boolean;
  altKey?: boolean;
  shiftKey?: boolean;
  ctrlKey?: boolean;
}

/** What a key does: moves through the menu (and may run an action or close
 *  it: see the step), closes the whole menu, or keeps the keys in it; null
 *  leaves it to the field. */
export type MenuKeyEffect =
  | { kind: 'step'; step: MenuStep }
  | { kind: 'close' }
  | { kind: 'stay' }
  | null;

const MENU_KEYS: readonly string[] = [
  'ArrowUp',
  'ArrowDown',
  'ArrowRight',
  'ArrowLeft',
  'Enter',
  'Escape',
] satisfies MenuKey[];

/**
 * What a key does in the open menu, whose rows are `actions` as they are
 * listed. ↑ and ↓ move, stopping at the ends; → opens the selected row's
 * sub-menu and ← closes it; ↵ runs, or opens a sub-menu; Esc closes the
 * sub-menu, or else the menu. ⌘K, which opened the menu, closes all of it.
 * ⇥ stays: the keys don't leave an open menu for what lies under it. An
 * arrow held with ⌘, ⌥, ⌃ or ⇧ is the field's, to move in or select what is
 * typed, and so is everything else. The sets of ⌃ keys that are on (`sets`)
 * move as ↓ and ↑ do; one that is off leaves its keys to the field.
 */
export function menuKey(
  given: MenuKeyPress,
  state: MenuState,
  actions: readonly ActionDescriptor[],
  sets: MoveKeys = DEFAULT_MOVE_KEYS,
): MenuKeyEffect {
  if (given.key === 'k' && given.metaKey) return { kind: 'close' };
  if (given.key === 'Tab') return { kind: 'stay' };
  // ⌃N and ⌃P, or ⌃J and ⌃K: the arrow each stands for. The page keys
  // aren't the menu's.
  const move = given.ctrlKey ? moveOf(given, sets) : null;
  const press: MenuKeyPress =
    move === 'down' || move === 'up'
      ? { key: move === 'down' ? 'ArrowDown' : 'ArrowUp', metaKey: false }
      : given;
  if (!MENU_KEYS.includes(press.key)) return null;
  const sideways = press.key === 'ArrowRight' || press.key === 'ArrowLeft';
  if (
    sideways &&
    (press.metaKey || press.altKey || press.shiftKey || press.ctrlKey)
  ) {
    return null;
  }
  // With no rows, ↑ and ↓ have nowhere to go, and ↵ nothing to run: the
  // menu stays as it is, open, for what is typed to be changed.
  if (actions.length === 0 && press.key !== 'Escape') {
    return sideways ? null : { kind: 'stay' };
  }
  const step = menuStep(state, press.key as MenuKey, actions);
  return step.handled ? { kind: 'step', step } : null;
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
