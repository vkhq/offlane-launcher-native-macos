// Which of the pictures the launcher's page asks main for by key are good
// only while the panel shows, and what is done with each answer. No
// Electron, Node or React imports, so the launcher page and the unit tests
// load it.
import {
  cyclerShotOf,
  windowShotOf,
} from 'offlane-core/shared/windows/windowList';
import { keptPictureOf } from '../capture/keptList';

/**
 * Whether a key's picture is good only for this show: a window's thumbnail
 * is what the window showed as it was made, and its key, the system's number
 * for the window, stays the same while what the window shows changes. So is
 * one in Window Cycler's strip, for as long as the strip shows. A capture's
 * in the list of those kept goes with the list, so none is kept once it may
 * have been deleted. An app's icon, or a site's, is the same all session.
 */
export const forThisShow = (key: string): boolean =>
  windowShotOf(key) !== null ||
  cyclerShotOf(key) !== null ||
  keptPictureOf(key) !== null;

/** What is done with the keys of one answer. */
export interface Answered {
  /** The keys that came with a picture, to draw. */
  found: string[];
  /** The keys asked for again at once: thumbnails left out so that the
   *  answer wasn't too large to send. */
  again: string[];
  /** The keys main has no picture for: not asked for again, all session
   *  for an icon and until the views go for a thumbnail. */
  none: string[];
}

/**
 * Sorts the keys of one answer. Main leaves out of an answer the thumbnails
 * that would make it too large, and expects them to be asked for again; it
 * makes at least one each time while it can make any. So the thumbnails
 * missing are asked again only after an answer that brought a thumbnail:
 * one that brought none (Screen Recording turned off, a window gone, the
 * list forgotten) would bring none again, and asking would never end.
 */
export function sortAnswer(
  batch: readonly string[],
  answer: Readonly<Record<string, string>>,
): Answered {
  const found: string[] = [];
  const missing: string[] = [];
  for (const key of new Set(batch)) {
    const url = Object.hasOwn(answer, key) ? answer[key] : undefined;
    if (typeof url === 'string' && url.length > 0) found.push(key);
    else missing.push(key);
  }
  const progressed = found.some(forThisShow);
  const again = progressed ? missing.filter(forThisShow) : [];
  const none = missing.filter((key) => !again.includes(key));
  return { found, again, none };
}
