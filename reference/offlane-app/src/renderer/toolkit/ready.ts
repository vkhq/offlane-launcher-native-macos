import { useMemo, useSyncExternalStore } from 'react';

import {
  type MacView,
  type Reason,
  toolReason,
} from 'offlane-core/shared/helper/reasons';
import { catalog } from 'offlane-core/shared';
import { readyToolIds } from 'offlane-core/shared/launcher/fileTools';
import { liveStore } from '../liveStore';
import { tools } from '../tools';
import { appToolsMissing } from '../tools/appTools';
import { useConnectedIds } from './jobs';
import type { Tool } from './types';

/**
 * The ids of the tools that can run, as the launcher counts them (see
 * readyToolIds); null until the main process has said which have a back
 * end, so nothing is shown as coming soon before that is known.
 */
export function useReadyIds(): ReadonlySet<string> | null {
  const connected = useConnectedIds();
  return useMemo(
    () =>
      connected === null
        ? null
        : new Set([
            ...readyToolIds(tools, connected),
            // The app's own tools run through methods of their own, never
            // as a job: each is as ready as its page says.
            ...appToolsMissing(catalog).map(({ manifest }) => manifest.id),
          ]),
    [connected],
  );
}

/** What main says of this Mac (see MacView); null until it has. */
const macStore = liveStore<MacView | null>(null, (set) => {
  if (!window.mac) return;
  // Its changes from now on, then how it stands, unless a change came first.
  let changed = false;
  window.mac.onChanged((view) => {
    changed = true;
    set(view);
  });
  window.mac
    .view()
    .then((view) => changed || set(view))
    .catch((error: unknown) =>
      console.warn('What this Mac can do was not read:', error),
    );
});

/** What main says of this Mac, kept up to date; null until it has. */
export const useMacView = (): MacView | null =>
  useSyncExternalStore(macStore.subscribe, macStore.get);

/**
 * Why `tool` can't run on this Mac, or null if it can (or needs nothing of
 * macOS). Until main has said, it is being checked; with no way to ask
 * main at all, it can't be known.
 */
export function useMacReason(
  tool: Pick<Tool, 'id' | 'name' | 'needs'>,
): Reason | null {
  const view = useMacView();
  const needs = tool.needs ?? [];
  if (needs.length === 0) return null;
  if (view) return view.reasons[tool.id] ?? null;
  return toolReason(tool.name, needs, {
    status: typeof window.mac === 'undefined' ? 'unknown' : 'checking',
  });
}
