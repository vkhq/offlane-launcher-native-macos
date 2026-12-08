// The parts a calculation's line is coloured in: numbers, units and
// operators. No Electron, Node or React imports, so the page and the unit
// tests load it.
import type {
  CalcSpan,
  CalcSpanKind,
} from 'offlane-core/shared/launcher/calc/highlight';

const KINDS: ReadonlySet<string> = new Set<CalcSpanKind>([
  'number',
  'unit',
  'operator',
  'text',
]);

const isSpan = (value: unknown): value is CalcSpan =>
  typeof value === 'object' &&
  value !== null &&
  typeof (value as CalcSpan).text === 'string' &&
  KINDS.has((value as CalcSpan).kind);

/**
 * A line's parts, to colour; null where the line is drawn plain instead.
 * The parts only say how the line is coloured, never what it says: joined,
 * they must be the line itself, so that a row can't show one thing and
 * copy, or be read out as, another.
 */
export function spansOf(line: string, parts: unknown): CalcSpan[] | null {
  if (!Array.isArray(parts) || !parts.every(isSpan)) return null;
  // Nothing to colour: the line as it is draws the same.
  if (parts.every(({ kind }) => kind === 'text')) return null;
  return parts.map(({ text }) => text).join('') === line ? parts : null;
}
