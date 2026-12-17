// How Settings › Launcher words each thing pinned, hidden or disabled, and
// the button that lets go of it. No Electron, Node or React imports, so
// Settings and the unit tests load it.
import type { PinRow } from 'offlane-core/shared/launcher/pins';

/** "videos", "images": the kind of file an action is pinned for. */
const KIND_WORDS: Record<string, string> = {
  video: 'videos',
  audio: 'sound files',
  image: 'images',
  pdf: 'PDFs',
  document: 'documents',
};

export interface PinWords {
  /** What is said under its name. */
  note: string;
  /** Its button, which is also said with its name: "Enable Sleep". */
  button: string;
}

/**
 * A row's words. A command taken out of the launcher is disabled, not only
 * hidden: its hotkey and its link are off too, and its button says it is
 * turned back on. Anything else hidden is shown again, and a pin unpinned.
 */
export function pinWords({ id, what, kind }: PinRow): PinWords {
  if (what === 'hidden') {
    return id.startsWith('command:')
      ? { note: 'Disabled: its hotkey and link are off too', button: 'Enable' }
      : { note: 'Hidden from the launcher', button: 'Show' };
  }
  return {
    note: kind ? `Pinned for ${KIND_WORDS[kind] ?? 'files'}` : 'Pinned',
    button: 'Unpin',
  };
}
