// Whether the panel, having just lost the keys, should stay for a drag that has
// begun in another app. macOS says only which mouse buttons are down and how
// often a drag has begun, so it is worked out a look at a time. No imports, so
// unit tests load it.

/** What macOS says at one moment. */
export interface DragLook {
  /** Which buttons are down; bit 0 is the left. */
  buttons: number;
  /** Rises as a drag begins, anywhere. */
  dragCount: number;
}

export type DragStep =
  /** The button is down, and it may yet be a drag. */
  | 'wait'
  /** Something is being dragged. */
  | 'dragging'
  /** It was, and has been let go of, somewhere. */
  | 'ended'
  /** It was only a click, or text being selected. */
  | 'hide';

const LEFT = 1;

/** One press, from when the panel lost the keys. */
export class DragPhase {
  private dragging = false;
  private over: DragStep | null = null;

  constructor(private readonly atBlur: DragLook) {
    // Nothing is held: another app came forward, as with ⌘Tab.
    if (!(atBlur.buttons & LEFT)) this.over = 'hide';
  }

  /** What to do now. Once it has ended, or it is to hide, that stands. */
  look({ buttons, dragCount }: DragLook): DragStep {
    if (this.over) return this.over;
    if (dragCount !== this.atBlur.dragCount) this.dragging = true;
    if (buttons & LEFT) return this.dragging ? 'dragging' : 'wait';
    this.over = this.dragging ? 'ended' : 'hide';
    return this.over;
  }
}

/** How often a drag is looked at, and for how long at most. */
export const DRAG_TICK_MS = 50;
export const DRAG_LIMIT_MS = 60_000;

/** How long after a drag has ended its drop may still be on its way. */
export const DROP_GRACE_MS = 300;

/** Follows one press from when the panel lost the keys: whether it stays
 *  for now. `ms` is the time since then. */
export class DragWatch {
  private readonly phase: DragPhase;
  private endedAt: number | null = null;

  constructor(atBlur: DragLook) {
    this.phase = new DragPhase(atBlur);
  }

  tick(now: DragLook & { ms: number }): 'stay' | 'hide' {
    const step = this.phase.look(now);
    if (step === 'hide') return 'hide';
    if (step !== 'ended') return 'stay';
    this.endedAt ??= now.ms;
    // A drop on the panel gives it the keys, which ends this.
    return now.ms - this.endedAt >= DROP_GRACE_MS ? 'hide' : 'stay';
  }
}
