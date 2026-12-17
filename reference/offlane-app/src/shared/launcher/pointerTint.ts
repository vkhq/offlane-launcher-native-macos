// When the launcher's rows show the hover tint under the pointer. Rows
// change under a still pointer as the person types, and the page then
// reports the pointer as over a new row, sometimes with a move of none; a
// tint there would look like a second selection. So the tint shows only
// once the pointer has really moved over the list, and goes again at the
// next key press, until the pointer moves once more. It never touches the
// selection. No Electron, Node or React imports, so the launcher page and
// the unit tests load it.

/** How far the pointer must go, in pixels, to count as moved: a list that
 *  changes under a still pointer can report a move of none, or of a pixel. */
export const TINT_MOVED_PX = 3;

/**
 * Whether the pointer has moved over the list since the last key press.
 * `change` is told each time that turns on or off, and only then, so the
 * page sets its flag without drawing the list again.
 */
export class PointerTint {
  private on = false;
  /** Where the pointer was first seen since the last key press. */
  private from: { x: number; y: number } | null = null;

  constructor(private readonly change: (on: boolean) => void) {}

  /** Whether rows may show the tint. */
  get shown(): boolean {
    return this.on;
  }

  /** The pointer is at (x, y) on the screen, over the list. */
  pointer(x: number, y: number): void {
    if (this.on) return;
    if (!this.from) {
      this.from = { x, y };
      return;
    }
    if (Math.hypot(x - this.from.x, y - this.from.y) >= TINT_MOVED_PX) {
      this.set(true);
    }
  }

  /** A key was pressed: the rows may move under the pointer, so the tint
   *  goes until it really moves again, measured from where it is then. */
  key(): void {
    this.from = null;
    this.set(false);
  }

  private set(on: boolean): void {
    if (on === this.on) return;
    this.on = on;
    this.change(on);
  }
}
