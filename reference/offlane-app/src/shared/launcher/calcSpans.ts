// The parts a calculation's line is coloured in: numbers, units, operators
// and the words that join an amount to what it is given in. No Electron,
// Node or React imports, so the page and the unit tests load it.
import type {
  CalcCard,
  CalcSpan,
  CalcSpanKind,
} from 'offlane-core/shared/launcher/calc/highlight';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

const KINDS: ReadonlySet<string> = new Set<CalcSpanKind>([
  'number',
  'unit',
  'operator',
  'connector',
  'text',
]);

const isSpan = (value: unknown): value is CalcSpan =>
  typeof value === 'object' &&
  value !== null &&
  typeof (value as CalcSpan).text === 'string' &&
  KINDS.has((value as CalcSpan).kind);

/** The most parts a line is drawn in: far more than any sum typed has. */
const MAX_SPANS = 400;

/** A line's parts, whatever their kinds, if they are parts at all. */
const partsOf = (parts: unknown): CalcSpan[] | null =>
  Array.isArray(parts) && parts.length <= MAX_SPANS && parts.every(isSpan)
    ? parts
    : null;

const joined = (spans: readonly CalcSpan[]) =>
  spans.map(({ text }) => text).join('');

/**
 * A line's parts, to colour; null where the line is drawn plain instead.
 * The parts only say how the line is coloured, never what it says: joined,
 * they must be the line itself, so that a row can't show one thing and
 * copy, or be read out as, another.
 */
export function spansOf(line: string, parts: unknown): CalcSpan[] | null {
  const spans = partsOf(parts);
  if (!spans) return null;
  // Nothing to colour: the line as it is draws the same.
  if (spans.every(({ kind }) => kind === 'text')) return null;
  return joined(spans) === line ? spans : null;
}

/** The longest name a unit's pill shows: "Degrees Fahrenheit" and the
 *  longest currency's name fit with room to spare. */
const MAX_NAME = 48;

/** A unit's name in full, if it is one to show: a short line of words. */
function nameOf(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  const name = value.trim();
  return name !== '' &&
    name.length <= MAX_NAME &&
    // Letters, and the marks a name of money has: "St. Helena Pounds",
    // "Bosnia-Herzegovina Convertible Marks", "São Tomé & Príncipe Dobras".
    /^[\p{L}\p{M}][\p{L}\p{M} .'’&()-]*$/u.test(name)
    ? name
    : undefined;
}

/**
 * The card a calculation is drawn as, or null where it stays a row. As with
 * a row's lines, the card only says how the row is drawn, never what it
 * says: its answer joined is the row's title, and what was worked out is
 * the row's subtitle, or the start of it where the subtitle says more after
 * (the day a money answer's rates are from).
 */
export function cardOf(
  item: Pick<LauncherItem, 'title' | 'subtitle' | 'calc'>,
): CalcCard | null {
  const card: unknown = item.calc?.card;
  if (typeof card !== 'object' || card === null) return null;
  const { left: leftParts, right: rightParts } = card as CalcCard;
  const left = partsOf(leftParts);
  const right = partsOf(rightParts);
  if (!left || !right || left.length === 0 || right.length === 0) return null;
  if (joined(right) !== item.title) return null;
  const said = joined(left);
  const subtitle = item.subtitle ?? '';
  const whole =
    said === subtitle ||
    (said.trim() !== '' &&
      subtitle.startsWith(said) &&
      /^\s/u.test(subtitle.slice(said.length)));
  if (!whole) return null;
  const leftName = nameOf((card as CalcCard).leftName);
  const rightName = nameOf((card as CalcCard).rightName);
  return {
    left,
    right,
    ...(leftName ? { leftName } : {}),
    ...(rightName ? { rightName } : {}),
  };
}

/**
 * An amount read aloud with its unit's name in full: "6 Feet" for "6 ft".
 * Where the parts are no single amount with a unit (a sum, a plain number),
 * they are read as they are.
 */
function spoken(spans: readonly CalcSpan[], name: string | undefined): string {
  const text = joined(spans).trim();
  if (!name) return text;
  const number = spans.findIndex(({ kind }) => kind === 'number');
  const rest = spans.slice(number + 1).filter(({ text }) => text.trim());
  if (number === -1 || rest.length === 0) return text;
  if (!rest.every(({ kind }) => kind === 'unit')) return text;
  return `${joined(spans.slice(0, number + 1)).trim()} ${name}`;
}

/**
 * What VoiceOver says for a card, as one: "6 Feet to meter equals 1.8288
 * Meters". Each amount is read with its unit's name in full, and the words
 * after the connector as they are written.
 */
export function cardLabel(card: CalcCard): string {
  const joint = card.left.findIndex(({ kind }) => kind === 'connector');
  const from = joint === -1 ? card.left : card.left.slice(0, joint);
  const to = joint === -1 ? '' : joined(card.left.slice(joint)).trim();
  const left = [spoken(from, card.leftName), to].filter(Boolean).join(' ');
  return `${left} equals ${spoken(card.right, card.rightName)}`;
}

/** How large a half of a card draws its text: as large as the card's own
 *  size while it fits, then smaller, down to the least. */
export type CardTextSize = 'large' | 'middle' | 'least';

/** The most characters a half of the card shows at each size before it
 *  goes down to the next: a half is about 320 points wide, and a digit of
 *  Inter's semibold is about 0.62 of the size. Past what fits at the least
 *  size, the text ends with "…". */
export const CARD_TEXT_FITS: Readonly<Record<'large' | 'middle', number>> = {
  large: 18,
  middle: 22,
};

/** The size a half of a card draws its text at, by how long it is. */
export function cardTextSize(spans: readonly CalcSpan[]): CardTextSize {
  const length = [...joined(spans)].length;
  if (length <= CARD_TEXT_FITS.large) return 'large';
  if (length <= CARD_TEXT_FITS.middle) return 'middle';
  return 'least';
}
