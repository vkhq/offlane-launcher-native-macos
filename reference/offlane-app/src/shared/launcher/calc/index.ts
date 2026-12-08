// The calculator: reads what was typed (nl.ts), has the maths engine work it
// out, and writes the answer with the decimal sign the person chose, or
// their Region's. Loading this loads
// the engine, so the launcher page imports it only once something looks like
// a sum. No Electron, Node or React imports.
import { all, create, type MathNode, type Unit } from 'mathjs';

import { tidy, write } from './format';
import { readMedia } from './media';
import {
  constantNames,
  functionNames,
  MAX_INPUT,
  plainNumbers,
  powerLabel,
  type Reading,
  readCalculation,
  separatorsOf,
} from 'offlane-core/shared/launcher/calc/nl';
import type { NumberStyle } from 'offlane-core/shared/launcher/calc/numbers';
import { readTime } from 'offlane-core/shared/launcher/calc/time';
import type {
  CalcOutcome,
  Moment,
} from 'offlane-core/shared/launcher/calc/types';
import {
  EXTRA_UNITS,
  labelOfUnit,
  unitNames,
} from 'offlane-core/shared/launcher/calc/units';

const math = create(all);
for (const [name, definition] of EXTRA_UNITS) math.createUnit(name, definition);

// Kept from here; on the instance itself, whatever could change it or run
// more text is off. checkNode refuses them by name too.
const parse = math.parse.bind(math);
const off = () => {
  throw new Error('Not allowed');
};
math.import(
  Object.fromEntries(
    [
      'import',
      'config',
      'createUnit',
      'evaluate',
      'compile',
      'parse',
      'parser',
      'simplify',
      'derivative',
      'resolve',
      'reviver',
    ].map((name) => [name, off]),
  ),
  { override: true },
);

const OPERATORS = new Set(['+', '-', '*', '/', '^', '%', '!']);

/** Whether a part of a sum is one a sum may have: numbers, the names above
 *  and plain operators. No assignments, ranges, lists, text or properties. */
function checkNode(node: MathNode, parent?: MathNode): boolean {
  switch (node.type) {
    case 'ConstantNode':
      return typeof (node as unknown as { value: unknown }).value === 'number';
    case 'ParenthesisNode':
      return true;
    case 'OperatorNode':
      return OPERATORS.has((node as unknown as { op: string }).op);
    case 'FunctionNode':
      return functionNames.has(
        (node as unknown as { fn: { name?: string } }).fn.name ?? '',
      );
    case 'SymbolNode': {
      const { name } = node as unknown as { name: string };
      return (
        constantNames.has(name) ||
        unitNames.has(name) ||
        (parent?.type === 'FunctionNode' && functionNames.has(name))
      );
    }
    default:
      return false;
  }
}

/** What a reading comes to; null for what has no answer. */
function workOut({ code, to }: Reading): number | Unit | null {
  try {
    const node = parse(code) as MathNode;
    let allowed = true;
    node.traverse((child, _path, parent) => {
      allowed &&= checkNode(child, parent);
    });
    if (!allowed) return null;
    const value: unknown = node.compile().evaluate();
    if (math.isUnit(value)) return to ? value.to(to.name) : value;
    return typeof value === 'number' && !to ? value : null;
  } catch {
    return null;
  }
}

/** An engine's units as people write them: "km km / hour" is "km²/h". */
function writeUnits(units: string): string {
  return units
    .split(' / ')
    .map((side) => {
      const powers = new Map<string, number>();
      for (const part of side.replace(/[()]/g, '').split(' ')) {
        const [name, power = '1'] = part.split('^');
        powers.set(name, (powers.get(name) ?? 0) + Number(power));
      }
      return [...powers]
        .map(
          ([name, power]) =>
            labelOfUnit(name) + (power === 1 ? '' : powerLabel(String(power))),
        )
        .join('·');
    })
    .join('/');
}

/** An amount in the units to show it in. */
function inUnits(unit: Unit, to: Reading['to']): [number, string] {
  if (to) return [unit.toNumber(to.name), to.label];
  let units = unit.formatUnits();
  // A distance over a speed is a time, in whichever unit suits it.
  if (/[ /]/.test(units) && unit.equalBase(math.unit('s'))) {
    const seconds = Math.abs(unit.toNumber('s'));
    units = seconds >= 3600 ? 'hour' : seconds >= 60 ? 'minute' : 's';
  }
  // A bitrate times a time is a size.
  if (/[ /]/.test(units) && unit.equalBase(math.unit('B'))) {
    const bytes = Math.abs(unit.toNumber('B'));
    units = bytes >= 1e9 ? 'GB' : bytes >= 1e6 ? 'MB' : 'kB';
  }
  return [unit.toNumber(units), writeUnits(units)];
}

const here = (): Moment => ({
  now: Date.now(),
  timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
});

/**
 * The answer to what was typed; null if it isn't a calculation or has no
 * answer. Dates and times of day are written as the locale does. Numbers
 * are read and written as `numbers` says, which is the locale's own way
 * unless the person chose a decimal sign: the one choice does both, so that
 * what is shown or copied can be typed back. Never throws.
 */
export function calculate(
  input: string,
  locale?: string,
  moment: Moment = here(),
  numbers: NumberStyle = { ...separatorsOf(locale), locale },
): CalcOutcome | null {
  if (input.length > MAX_INPUT) return null;
  try {
    const text = input
      .trim()
      .replace(/^=+\s*/, '')
      .replace(/\s*[?=]\s*$/, '');
    return (
      readMedia(plainNumbers(text, numbers), numbers) ??
      readTime(text, locale, moment, numbers) ??
      readSum(input, numbers)
    );
  } catch {
    return null;
  }
}

function readSum(input: string, numbers: NumberStyle): CalcOutcome | null {
  const reading = readCalculation(input, numbers);
  if (!reading?.worthwhile) return null;
  const value = workOut(reading);
  if (value === null) return null;
  const [amount, label] =
    typeof value === 'number'
      ? [value, reading.suffix ?? '']
      : inUnits(value, reading.to);
  if (!Number.isFinite(amount)) return null;
  const tidied = tidy(amount);
  // "25%" and "30°", but "5 km".
  const space = label && !/^[%°]$/.test(label) ? ' ' : '';
  const unit = space + label;
  return {
    result: write(tidied, numbers, true) + unit,
    copy: write(tidied, numbers, false) + unit,
    expression: reading.expression,
  };
}
