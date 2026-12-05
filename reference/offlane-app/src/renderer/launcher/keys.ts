import { ACTION_KEYS } from 'offlane-core/shared/launcher/commands';
import type {
  ActionId,
  LauncherItem,
} from 'offlane-core/shared/launcher/types';

/** How far a key moves the selection: ↑/↓, or Ctrl-P/Ctrl-N as in Emacs and
 *  macOS text fields. Wraps around at either end. */
export function keyStep(event: React.KeyboardEvent): number {
  const plain = !event.metaKey && !event.altKey && !event.shiftKey;
  if (!plain) return 0;
  if (event.ctrlKey) {
    if (event.key === 'n') return 1;
    if (event.key === 'p') return -1;
    return 0;
  }
  if (event.key === 'ArrowDown') return 1;
  if (event.key === 'ArrowUp') return -1;
  return 0;
}

/** The action of `item` a key does from the list, if any (⌘⇧P pins). */
export function keyedAction(
  event: React.KeyboardEvent,
  item: LauncherItem | undefined,
): ActionId | null {
  if (!item || event.key.length !== 1) return null;
  const pressed = `${event.metaKey ? '⌘' : ''}${event.ctrlKey ? '⌃' : ''}${
    event.altKey ? '⌥' : ''
  }${event.shiftKey ? '⇧' : ''}${event.key.toUpperCase()}`;
  return item.actions.find((id) => ACTION_KEYS[id] === pressed) ?? null;
}
