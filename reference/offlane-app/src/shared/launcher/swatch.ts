// The colours drawn beside a calculation whose answer is a colour, or is how
// two colours compare. No Electron, Node or React imports, so the page and
// the unit tests load it.
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

/** A colour as the calculator writes one: six hex digits, or eight with its
 *  alpha. */
const HEX = /^#(?:[0-9a-f]{6}|[0-9a-f]{8})$/i;

/** What a swatch is filled with. */
export interface Swatch {
  /** The whole of it: the colour, or for a contrast what the text is on. */
  ground: string;
  /** For a contrast: the text's colour, drawn as a dot on its ground. */
  text?: string;
}

/**
 * The swatch of a calculation's row; null for a row with no colour to show.
 * A row names one colour, or for a contrast the text's and then its
 * ground's. Each goes into the picture as a fill, so anything that isn't
 * plainly a colour leaves the row without a swatch rather than with half
 * of one.
 */
export function swatchOf(item: Pick<LauncherItem, 'calc'>): Swatch | null {
  const colours = item.calc?.swatch;
  if (!Array.isArray(colours) || colours.length < 1 || colours.length > 2) {
    return null;
  }
  if (!colours.every((one) => typeof one === 'string' && HEX.test(one))) {
    return null;
  }
  const [first, second] = colours;
  return second === undefined
    ? { ground: first }
    : { ground: second, text: first };
}
