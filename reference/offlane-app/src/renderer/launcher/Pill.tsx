import { useEffect, useState } from 'react';

import type { PillView } from '../../shared/launcher/pill';
import { Check, CircleAlert, LoaderCircle } from '../components/icons';

/**
 * The pill a hotkey's run shows near the pointer: as a run's card in the
 * panel shows it, without its buttons, as nothing in it can be pressed. It
 * fades in, unless Reduce Motion is on, and says once how it ended.
 */
export function Pill() {
  const [view, setView] = useState<PillView | null>(null);
  useEffect(() => window.launcher.onPill(setView), []);
  if (!view) return null;
  const { title, detail, state, progress } = view;
  return (
    <div className="flex h-full items-center motion-safe:animate-fade-in">
      <div className="relative w-full overflow-hidden px-3 py-2">
        <div className="flex items-center gap-3">
          {state === 'running' ? (
            <LoaderCircle
              size={18}
              className="shrink-0 animate-spin text-launcher-soft motion-reduce:animate-none"
            />
          ) : state === 'done' ? (
            <Check size={18} className="shrink-0 text-emerald-400" />
          ) : (
            <CircleAlert size={18} className="shrink-0 text-red-400" />
          )}
          <div className="min-w-0 flex-1">
            <p className="truncate text-[13px] font-medium text-white">
              {title}
            </p>
            <p
              className={`truncate text-[12px] ${state === 'failed' ? 'text-red-300' : 'text-launcher-soft'}`}
            >
              {detail}
            </p>
          </div>
        </div>
        {state === 'running' && (
          <div
            role="progressbar"
            aria-label={title}
            aria-valuemin={0}
            aria-valuemax={100}
            aria-valuenow={progress ?? undefined}
            className="mt-1.5 h-1 overflow-hidden rounded-full bg-launcher-line"
          >
            <svg
              aria-hidden
              viewBox="0 0 100 1"
              preserveAspectRatio="none"
              className={`h-full w-full text-white ${progress === null ? 'animate-pulse motion-reduce:animate-none' : ''}`}
            >
              <rect width={progress ?? 12} height="1" fill="currentColor" />
            </svg>
          </div>
        )}
        {/* Said once as it ends, for VoiceOver. */}
        <p aria-live="polite" className="sr-only">
          {state === 'running' ? '' : `${title}. ${detail}`}
        </p>
      </div>
    </div>
  );
}
