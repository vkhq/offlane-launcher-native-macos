import { useEffect, useMemo, useReducer } from 'react';

import {
  type FormValues,
  type LauncherView,
  type OpenView,
  stackReducer,
} from 'offlane-core/shared/launcher/views';

import { forgetShowPictures } from '../useIcons';

/** The views open over the search, kept up to date with main's patches. */
export function useViewStack() {
  const [stack, dispatch] = useReducer(stackReducer, [] as readonly OpenView[]);

  useEffect(
    () =>
      window.launcher.onViewPatch((patch) =>
        dispatch({ type: 'patch', patch }),
      ),
    [],
  );

  const actions = useMemo(
    () => ({
      push: (viewId: string, view: LauncherView) =>
        dispatch({ type: 'push', viewId, view }),
      pop: () => dispatch({ type: 'pop' }),
      // The pictures made for the views, the windows' thumbnails, go with
      // them.
      clear: () => {
        forgetShowPictures();
        dispatch({ type: 'clear' });
      },
      setQuery: (query: string) => dispatch({ type: 'query', query }),
      setFilter: (filter: string) => dispatch({ type: 'filter', filter }),
      keep: (values: FormValues) => dispatch({ type: 'values', values }),
      select: (itemId: string | null) => dispatch({ type: 'select', itemId }),
    }),
    [],
  );
  /** The one on top, if any. */
  return { top: stack.at(-1), ...actions };
}
