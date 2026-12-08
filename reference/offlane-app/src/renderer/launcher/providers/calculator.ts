import { useEffect, useMemo, useState } from 'react';

import { readColour } from 'offlane-core/shared/launcher/calc/colour';
import {
  looksNumeric,
  type Separators,
} from 'offlane-core/shared/launcher/calc/nl';
import type { NumberStyle } from 'offlane-core/shared/launcher/calc/numbers';
import {
  CALC_ANSWER_ID,
  type CalcAnswer,
  type CalcOutcome,
  type Moment,
} from 'offlane-core/shared/launcher/calc/types';
import { calcRow } from 'offlane-core/shared/launcher/commands';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

type Calculate = (
  input: string,
  locale?: string,
  moment?: Moment,
  numbers?: NumberStyle,
) => CalcOutcome | null;

/** The calculator and its maths engine, once something has looked like a
 *  sum: then it stays. */
let calculate: Calculate | null = null;
let loading: Promise<void> | null = null;

function load(): Promise<void> {
  loading ??= import('../../../shared/launcher/calc')
    .then((module) => {
      calculate = module.calculate;
    })
    .catch((error) => {
      // Tried again at the next keystroke.
      loading = null;
      console.error('[launcher] calculator failed to load:', error);
    });
  return loading;
}

/** The answer to `query`, if it is a calculation; null for no query. Its
 *  numbers are read and written as `numbers` says: the Region's way, or with
 *  the decimal sign chosen in Settings. Until main has said which, they are
 *  the locale's own. */
export function useCalculator(
  query: string | null,
  locale: string | undefined,
  numbers: NumberStyle | undefined,
): CalcOutcome | null {
  const [ready, setReady] = useState(calculate !== null);
  // A question about colours needs no engine, and often has no digit in it
  // ("mix red and blue"), so it is answered before anything is loaded.
  const colour = useMemo(
    () => (query === null ? null : readColour(query)),
    [query],
  );
  const wanted = query !== null && colour === null && looksNumeric(query);

  useEffect(() => {
    if (!wanted || ready) return;
    let current = true;
    void load().then(() => {
      if (current) setReady(calculate !== null);
    });
    return () => {
      current = false;
    };
    // `query`, so that a failed load is tried again.
  }, [wanted, ready, query]);

  return useMemo(
    () =>
      colour ??
      (ready && wanted
        ? (calculate?.(query, locale, undefined, numbers) ?? null)
        : null),
    [colour, ready, wanted, query, locale, numbers],
  );
}

/** An answer's row, built as every launcher builds it: its lines in parts
 *  to colour, read with the signs the answer was written with; the colours
 *  to show beside an answer that is one; and what can be done to it. */
export const answerItem = (
  answer: CalcAnswer,
  numbers: Separators,
): LauncherItem => ({
  id: CALC_ANSWER_ID,
  ...calcRow(answer, numbers),
});
