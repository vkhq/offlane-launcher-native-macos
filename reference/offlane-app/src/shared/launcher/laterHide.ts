// When the launcher hides by itself after showing a note ("Copied", "Paused
// 2 downloads"): the one place that decides it, for every action that asks
// (RunDone.thenHide). No Electron, Node or React imports, so the launcher
// page and the unit tests load it.
import type { RunDone } from 'offlane-core/shared/launcher/types';

/** How long a note is seen before the panel hides: a short one, and one
 *  that takes reading (RunDone.slow). */
export const NOTE_THEN_HIDE_MS = 900;
export const SLOW_NOTE_THEN_HIDE_MS = 1500;

/** How far the pointer must go, in pixels, to count as moved: a panel that
 *  changes under a still pointer can report a move of none. */
const MOVED_PX = 3;

/** How long the note of a result is seen before the panel hides, or null if
 *  it doesn't hide by itself. */
export const hideDelay = (result: RunDone): number | null =>
  result.hide || !result.thenHide
    ? null
    : result.slow
      ? SLOW_NOTE_THEN_HIDE_MS
      : NOTE_THEN_HIDE_MS;

/** Timers, given so tests can run them by hand. */
export interface Timers {
  set: (fn: () => void, ms: number) => unknown;
  clear: (handle: unknown) => void;
}

const realTimers: Timers = {
  set: (fn, ms) => setTimeout(fn, ms),
  clear: (handle) => clearTimeout(handle as ReturnType<typeof setTimeout>),
};

/**
 * Hides the panel once a note has been seen, unless the person does
 * something first: a key press, or moving the pointer, calls it off, so a
 * panel being used never goes from under them.
 */
export class LaterHide {
  private handle: unknown = null;
  /** Where the pointer was first seen since it was armed. */
  private from: { x: number; y: number } | null = null;

  constructor(
    private readonly hide: () => void,
    private readonly timers: Timers = realTimers,
  ) {}

  /** Whether it will hide. */
  get armed(): boolean {
    return this.handle !== null;
  }

  /** Hides in `ms`, in place of any hiding already due. */
  arm(ms: number): void {
    this.cancel();
    this.handle = this.timers.set(() => {
      this.handle = null;
      this.hide();
    }, ms);
  }

  /** Calls it off: the panel is hiding anyway, or the person acted. */
  cancel(): void {
    if (this.handle !== null) this.timers.clear(this.handle);
    this.handle = null;
    this.from = null;
  }

  /** A key was pressed. */
  key(): void {
    this.cancel();
  }

  /** The pointer is at (x, y) on the screen: once it has really moved, it
   *  calls the hiding off. */
  pointer(x: number, y: number): void {
    if (this.handle === null) return;
    if (!this.from) {
      this.from = { x, y };
      return;
    }
    if (Math.hypot(x - this.from.x, y - this.from.y) >= MOVED_PX) {
      this.cancel();
    }
  }
}
