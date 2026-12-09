// SPDX-License-Identifier: GPL-3.0-or-later
// The overlays on screen: which show, where each is, and when each goes.
// One window an overlay, never the key window but for a grid's, each put
// where the service asked and gone when it says, when its time is up, or
// when the launcher is turned off. A lock alone has one on every display,
// so the keyboard's being locked is seen, and its Unlock button reached,
// wherever the person looks. A window whose overlay has gone is kept,
// hidden and told to show nothing, for the next of its kind, so a note
// shows at once.
// No Electron import: the windows and the displays are passed in, so unit
// tests drive this with fakes (see overlayWindow.ts for the real ones).
import type { GridInput } from 'offlane-core/shared/windows/grid';

import {
  MAX_OVERLAYS,
  type OverlayKind,
  type OverlayRect,
  type OverlayView,
  overlayAnchor,
  overlayBounds,
  overlayInput,
  overlayKind,
  overlayPress,
} from '../../../shared/launcher/overlay';

/** One overlay's window, as this uses it. */
export interface OverlayWindow {
  /** Its page, by its number, to tell which overlay a press came from. */
  readonly pageId: number;
  setBounds(bounds: OverlayRect): void;
  /** Whether clicks and the pointer go through it. */
  setClickThrough(on: boolean): void;
  /** Tells its page what to show; null for nothing. */
  send(view: OverlayView | null): void;
  /** Shows it, once its page has what to draw: without taking the keys,
   *  but for a grid's, which takes them. */
  show(): void;
  hide(): void;
  destroy(): void;
}

export interface OverlaysDeps {
  /** Makes a window of a kind, hidden. A grid's calls `lostKeys` when
   *  another window takes the keys from it while it shows. */
  make(kind: OverlayKind, lostKeys: () => void): OverlayWindow;
  /** Where the pointer is. */
  pointer(): { x: number; y: number };
  /** The work area of the display a point is on. */
  workArea(point: { x: number; y: number }): OverlayRect;
  /** The whole of every display, the one with the pointer first. */
  displays(): OverlayRect[];
  /** An overlay was pressed: on a row of its list, or anywhere else. */
  pressed(id: string, itemId: string | null): void;
  /** A key or a drag on a grid, the drag's point on the screen. */
  input(id: string, input: GridInput): void;
  /** Calls back after a time; what it answers stops it. The clock's own
   *  timer unless a test gives another. */
  later?: (fn: () => void, ms: number) => () => void;
}

interface Shown {
  view: OverlayView;
  window: OverlayWindow;
  /** A lock's windows on the other displays, made for it alone. */
  others: OverlayWindow[];
  kind: OverlayKind;
  /** Stops the timer it goes by, if it goes by itself. */
  cancel: (() => void) | null;
}

const clockLater = (fn: () => void, ms: number) => {
  const timer = setTimeout(fn, ms);
  return () => clearTimeout(timer);
};

export class Overlays {
  /** Those on screen, by id, the oldest first. */
  private readonly shown = new Map<string, Shown>();
  /** A hidden window kept for the next overlay, of each kind. */
  private readonly spare = new Map<OverlayKind, OverlayWindow>();
  private readonly later: NonNullable<OverlaysDeps['later']>;

  constructor(private readonly deps: OverlaysDeps) {
    this.later = deps.later ?? clockLater;
  }

  /** Shows an overlay, in place of any with its id. One more than there
   *  may be at once takes the place of the oldest. */
  show(view: OverlayView): void {
    const kind = overlayKind(view);
    const before = this.shown.get(view.id);
    // One of another kind needs another window: the old one goes first.
    if (before && before.kind !== kind) this.hide(view.id);
    const kept = this.shown.get(view.id);
    kept?.cancel?.();
    if (!kept && this.shown.size >= MAX_OVERLAYS) {
      const [oldest] = this.shown.keys();
      this.hide(oldest);
    }
    const window = kept?.window ?? this.take(kind);
    // The displays may have changed since a lock was last drawn: those on
    // the others are made afresh each time.
    for (const other of kept?.others ?? []) other.destroy();
    const others: OverlayWindow[] = [];
    const pointer = this.deps.pointer();
    const displays = kind === 'lock' ? this.deps.displays() : [];
    if (displays.length > 0) {
      const [first, ...rest] = displays;
      this.put(window, view, first);
      for (const display of rest) {
        // A lock's window never takes the keys, so it never loses them.
        const other = this.deps.make(kind, () => {});
        this.put(other, view, display);
        others.push(other);
      }
    } else {
      const area = this.deps.workArea(overlayAnchor(view.place, pointer));
      this.put(window, view, overlayBounds(view, pointer, area));
    }
    this.shown.set(view.id, {
      view,
      window,
      others,
      kind,
      cancel:
        view.ms === undefined
          ? null
          : this.later(() => {
              // Only if it is still the one this timer was started for.
              if (this.shown.get(view.id)?.view === view) this.hide(view.id);
            }, view.ms),
    });
  }

  /** The overlay with that id goes; nothing if there is none. */
  hide(id: string): void {
    const gone = this.shown.get(id);
    if (!gone) return;
    this.shown.delete(id);
    gone.cancel?.();
    for (const other of gone.others) other.destroy();
    gone.window.hide();
    // Its page keeps nothing of what it showed.
    gone.window.send(null);
    if (this.spare.has(gone.kind)) gone.window.destroy();
    else this.spare.set(gone.kind, gone.window);
  }

  /** Every overlay goes: the launcher's screen has stood down, or lost the
   *  service that would have told each to go. */
  hideAll(): void {
    // Taking one out of a map while going through it is safe.
    for (const id of this.shown.keys()) this.hide(id);
  }

  /** Gone for good, with the windows kept, as the launcher is turned off. */
  destroy(): void {
    this.hideAll();
    for (const window of this.spare.values()) window.destroy();
    this.spare.clear();
  }

  /** Which overlays show, by id, the oldest first. */
  ids(): string[] {
    return [...this.shown.keys()];
  }

  /**
   * A press, from an overlay's page, which is untrusted: taken only from
   * the page of an overlay that shows and takes clicks, and of a row only
   * if it lists it. Whether it was taken.
   */
  pressedFrom(pageId: number, itemId: unknown): boolean {
    const shown = this.byPage(pageId);
    if (!shown) return false;
    const pressed = overlayPress(shown.view, itemId);
    if (pressed === undefined) return false;
    this.deps.pressed(shown.view.id, pressed);
    return true;
  }

  /**
   * A key or a drag, from a grid's page, which is untrusted: taken only
   * from the page of a grid that shows, and only as input a grid takes,
   * its point put on the screen by where the grid is. Whether it was taken.
   */
  inputFrom(pageId: number, value: unknown): boolean {
    const shown = this.byPage(pageId);
    if (!shown) return false;
    const input = overlayInput(shown.view, value);
    if (!input) return false;
    this.deps.input(shown.view.id, input);
    return true;
  }

  /** The overlay a page shows, if it shows one. */
  private byPage(pageId: number): Shown | undefined {
    for (const shown of this.shown.values()) {
      if (shown.window.pageId === pageId) return shown;
      if (shown.others.some((other) => other.pageId === pageId)) return shown;
    }
    return undefined;
  }

  /** Puts a window where it goes, tells it what to show, and shows it. */
  private put(window: OverlayWindow, view: OverlayView, bounds: OverlayRect) {
    window.setBounds(bounds);
    window.setClickThrough(view.clickThrough);
    window.send(view);
    window.show();
  }

  /** A grid's window lost the keys to another, which leaves the grid as
   *  Esc would; nothing if it shows no grid now, as when it was hidden. */
  private lostKeys(window: OverlayWindow): void {
    const shown = this.byPage(window.pageId);
    if (shown?.window !== window || shown.kind !== 'grid') return;
    this.deps.input(shown.view.id, { key: 'escape' });
  }

  private take(kind: OverlayKind): OverlayWindow {
    const spare = this.spare.get(kind);
    if (spare) {
      this.spare.delete(kind);
      return spare;
    }
    const made: OverlayWindow = this.deps.make(kind, () => this.lostKeys(made));
    return made;
  }
}
