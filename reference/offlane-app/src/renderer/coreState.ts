import { useSyncExternalStore } from 'react';

import type { CoreAway } from '../shared/coreState';
import { liveStore } from './liveStore';

/** Listens for whether the core is away; gives a function that stops. */
type OnAway = (cb: (away: CoreAway) => void) => () => void;

/** Whether Offlane's core is away, as one page's preload tells it. */
const awayStore = (onAway: () => OnAway | undefined) =>
  liveStore<CoreAway>(null, (set) => {
    onAway()?.(set);
  });

const inWindow = awayStore(() => window.coreState?.onAway);
const inLauncher = awayStore(() => window.launcher?.onCoreAway);

/**
 * The words to show while Offlane's core is away (the app is reaching it
 * again), or null while it answers: in the main window.
 */
export const useCoreAway = (): CoreAway =>
  useSyncExternalStore(inWindow.subscribe, inWindow.get);

/** The same, in the launcher's panel. */
export const useLauncherCoreAway = (): CoreAway =>
  useSyncExternalStore(inLauncher.subscribe, inLauncher.get);
