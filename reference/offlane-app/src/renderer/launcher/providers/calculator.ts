import { useEffect, useMemo, useState } from 'react';

import { looksNumeric } from 'offlane-core/shared/launcher/calc/nl';
import {
  CALC_ANSWER_ID,
  type CalcAnswer,
  type CalcOutcome,
} from 'offlane-core/shared/launcher/calc/types';
import { ITEM_ACTIONS } from 'offlane-core/shared/launcher/commands';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

type Calculate = (input: string, locale?: string) => CalcOutcome | null;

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

/** The answer to `query`, if it is a calculation; null for no query. */
export function useCalculator(
  query: string | null,
  locale: string | undefined,
): CalcOutcome | null {
  const [ready, setReady] = useState(calculate !== null);
  const wanted = query !== null && looksNumeric(query);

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
    () => (ready && wanted ? (calculate?.(query, locale) ?? null) : null),
    [ready, wanted, query, locale],
  );
}

/** An answer's row. */
export const answerItem = (answer: CalcAnswer): LauncherItem => ({
  id: CALC_ANSWER_ID,
  source: 'calc',
  title: answer.result,
  subtitle: answer.expression,
  actions: [...ITEM_ACTIONS.calc],
});
