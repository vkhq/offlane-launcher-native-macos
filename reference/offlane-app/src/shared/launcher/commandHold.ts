// ⌘ held down on its own in the launcher shows which row each of ⌘1 to ⌘9
// runs. No Electron, Node or React imports, so the launcher page and the
// unit tests load it.
import type { Timers } from './laterHide';

/** How long ⌘ is held alone before the numbers show: less, and ⌘K or ⌘Y
 *  pressed quickly would flash them. */
export const COMMAND_HOLD_MS = 300;

/** How many rows have a number. */
const NUMBERED = 9;

/** The key that runs a row from the list, by its place among all the
 *  rows, counted across sections: "⌘1" for the first; none after the
 *  ninth. */
export const rowShortcut = (index: number): string | null =>
  index >= 0 && index < NUMBERED ? `⌘${index + 1}` : null;

/** The row a number key runs with ⌘ (the same count as rowShortcut), or
 *  null for any other key. */
export const rowOfKey = (key: string): number | null =>
  /^[1-9]$/.test(key) ? Number(key) - 1 : null;

const realTimers: Timers = {
  set: (fn, ms) => setTimeout(fn, ms),
  clear: (handle) => clearTimeout(handle as ReturnType<typeof setTimeout>),
};

/**
 * Whether ⌘ has been held alone long enough to show the numbers. Any other
 * key, letting go of ⌘, or the panel losing the keys or hiding, puts them
 * away; `changed` hears each change.
 */
export class CommandHold {
  private handle: unknown = null;
  private shown = false;

  constructor(
    private readonly changed: (shown: boolean) => void,
    private readonly timers: Timers = realTimers,
  ) {}

  get showing(): boolean {
    return this.shown;
  }

  /** A key went down. */
  down(key: string, repeat = false): void {
    if (key !== 'Meta') return this.stop();
    if (repeat || this.handle !== null || this.shown) return;
    this.handle = this.timers.set(() => {
      this.handle = null;
      this.show(true);
    }, COMMAND_HOLD_MS);
  }

  /** A key came up. */
  up(key: string): void {
    if (key === 'Meta') this.stop();
  }

  /** The panel lost the keys, or is hiding. */
  stop(): void {
    if (this.handle !== null) this.timers.clear(this.handle);
    this.handle = null;
    this.show(false);
  }

  private show(shown: boolean): void {
    if (this.shown === shown) return;
    this.shown = shown;
    this.changed(shown);
  }
}
