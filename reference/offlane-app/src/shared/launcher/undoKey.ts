// Whose ⌘Z is in the launcher's search field: the field's own, which takes
// back what was typed, or the launcher's, which undoes the run that just
// ended or brings back what was just hidden or disabled. No Electron, Node
// or React imports, so the launcher page and the unit tests load it.
import { UNDO_KEY_MS } from 'offlane-core/shared/launcher/undo';

export interface UndoKeyFacts {
  /** Whether anything is typed in the field. */
  typed: boolean;
  /** How long ago the field's text was last changed by typing. */
  sinceEditMs: number;
  /** How long ago something was hidden or disabled from the ⌘K menu, or
   *  null if nothing was this show. */
  sinceHideMs: number | null;
}

/**
 * Whether ⌘Z is the launcher's. Just after Hide from Launcher or Disable
 * Command it is, whatever is in the field, since the row was found by
 * typing and its note says ⌘Z undoes it; typing anything after hands the
 * key back to the field. Otherwise only with nothing typed, and nothing
 * typed lately.
 */
export function undoKeyIsLaunchers({
  typed,
  sinceEditMs,
  sinceHideMs,
}: UndoKeyFacts): boolean {
  if (
    sinceHideMs !== null &&
    sinceHideMs >= 0 &&
    sinceHideMs <= UNDO_KEY_MS &&
    sinceEditMs > sinceHideMs
  ) {
    return true;
  }
  return !typed && sinceEditMs > UNDO_KEY_MS;
}
