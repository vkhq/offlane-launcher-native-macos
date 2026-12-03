// When the launcher should keep its Quick Look preview, take the keyboard
// for it, or go. No Electron, Node or React imports, so the unit tests can
// load it.

/** How often a preview is looked at. */
export const PREVIEW_TICK_MS = 100;
/** Ticks to wait for the preview to come on screen: the first takes over a
 *  second. */
const OPENING_TICKS = 40;
/** Ticks, once it is on screen, to try to take the keyboard: it can't while
 *  it is still animating in. */
const FOCUS_TICKS = 20;
/** Ticks with the keyboard before it counts as held: as it finishes opening,
 *  the preview loses it once more. */
const HELD_TICKS = 5;
/** Ticks with the keyboard elsewhere before the launcher hides. */
const LOST_TICKS = 3;

export interface PreviewNow {
  open: boolean;
  /** Whether the preview or the launcher has the keyboard. */
  keyboard: boolean;
}

/** What to do: nothing, take the keyboard, stop watching (the preview was
 *  closed), or hide the launcher (another app has the keyboard). */
export type PreviewStep = 'wait' | 'focus' | 'closed' | 'hide';

/** Follows one preview, a tick at a time. */
export class PreviewWatch {
  private ticks = 0;
  private tries = 0;
  private lost = 0;
  private opened = false;
  private had = 0;

  tick({ open, keyboard }: PreviewNow): PreviewStep {
    this.ticks += 1;
    if (!open) {
      return this.opened || this.ticks >= OPENING_TICKS ? 'closed' : 'wait';
    }
    this.opened = true;
    if (keyboard) {
      this.had += 1;
      this.lost = 0;
      return 'wait';
    }
    // With the preview just opened, nothing of Offlane's has the keyboard,
    // and what is typed would go to the app behind.
    if (this.had < HELD_TICKS && this.tries < FOCUS_TICKS) {
      this.had = 0;
      this.tries += 1;
      return 'focus';
    }
    this.lost += 1;
    return this.lost >= LOST_TICKS ? 'hide' : 'wait';
  }
}
