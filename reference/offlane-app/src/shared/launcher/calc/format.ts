// How the calculator writes numbers. No Electron, Node or React imports.
import {
  type NumberStyle,
  writeNumber,
} from 'offlane-core/shared/launcher/calc/numbers';

/** A number without what binary arithmetic leaves at its end. */
export const tidy = (value: number) => {
  const tidied = Number.isSafeInteger(value)
    ? value
    : Number(value.toPrecision(14));
  return tidied === 0 ? 0 : tidied;
};

/** A number with the decimal sign chosen, to ten figures or the whole
 *  number. */
export function write(value: number, numbers: NumberStyle, grouped: boolean) {
  const size = Math.abs(value);
  if (size !== 0 && (size >= 1e15 || size < 1e-6)) {
    return writeNumber(value, numbers, {
      notation: 'scientific',
      maximumSignificantDigits: 10,
    });
  }
  const figures = size === 0 ? 0 : Math.floor(Math.log10(size));
  return writeNumber(value, numbers, {
    useGrouping: grouped,
    maximumFractionDigits: Math.min(20, Math.max(2, 9 - figures)),
  });
}
