// SPDX-License-Identifier: GPL-3.0-or-later
// The gaps Window Layouts leaves, as Settings › Launcher offers them: the
// sizes to choose from, how each is said, and reading a choice back. The
// core keeps the gaps and checks them again. No Electron, Node or React
// imports, so the Settings page and the unit tests load it.
import { isGap, MAX_GAP } from 'offlane-core/shared/windows/layout';

/** The sizes offered, in points: enough steps to pick from without a
 *  long list. */
export const GAP_STEPS: readonly number[] = [
  0, 2, 4, 6, 8, 10, 12, 16, 20, 24, 32,
];

/** How a gap is said in the list. */
export const gapLabel = (points: number): string =>
  points === 0 ? 'None' : points === 1 ? '1 Point' : `${points} Points`;

/**
 * The choices for one gap. A gap the core keeps that isn't one of the steps
 * (set before, or up to MAX_GAP) is offered too, in its place, so the list
 * shows what is kept rather than nothing.
 */
export function gapChoices(
  current: unknown,
): { value: string; label: string }[] {
  const points = GAP_STEPS.filter((step) => step <= MAX_GAP);
  if (isGap(current) && !points.includes(current)) points.push(current);
  return points
    .toSorted((a, b) => a - b)
    .map((step) => ({ value: String(step), label: gapLabel(step) }));
}

/** The gap a choice names, or null for anything that isn't one. */
export function readGap(value: string): number | null {
  if (!/^\d{1,3}$/.test(value)) return null;
  const points = Number(value);
  return isGap(points) ? points : null;
}
