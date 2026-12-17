import { useEffect, useState } from 'react';

import {
  CircleAlert,
  CircleDot,
  LoaderCircle,
  Play,
  Square,
} from '../components/icons';
import { formatClock } from '../toolkit/Recorder';
import { Pause } from '../toolkit/playerIcons';
import {
  type BarView,
  type RecordAct,
  secondsAt,
} from '../../shared/recordScreen';

/** A button on the bar: the launcher's small button, which the bar can't
 *  be dragged by. */
const button =
  'flex h-launcher-tag items-center gap-1 rounded-launcher-button-css squircle px-2 text-launcher-small font-medium text-launcher-ink outline-none [-webkit-app-region:no-drag] hover:bg-launcher-active focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-launcher-focus';

/** The time shown, counted on from what main last said while recording. */
function useSeconds(view: BarView | null): number {
  const [now, setNow] = useState(() => Date.now());
  const running = view?.state === 'recording';
  useEffect(() => {
    if (!running) return;
    setNow(Date.now());
    // Often, so a second is never shown late; only the words change, so
    // Reduce Motion has nothing to stop.
    const timer = setInterval(() => setNow(Date.now()), 250);
    return () => clearInterval(timer);
  }, [running]);
  return view ? secondsAt(view, now) : 0;
}

/** The line under the time: how the recording stands, in words. */
function statusOf(view: BarView): string {
  if (view.state === 'saving') return 'Saving…';
  if (view.state === 'recording' || view.state === 'paused') {
    if (view.note) return view.note;
    if (view.low) return 'The disk is nearly full';
    return view.state === 'paused' ? 'Paused' : 'Recording';
  }
  return view.state === 'idle' ? (view.note ?? '') : '';
}

/**
 * The bar a screen recording shows over every app: the time, Pause or
 * Resume, and Stop; Saving… once stopped; and, for a moment, why it ended
 * where it ended by itself. It can be dragged by anything but its buttons.
 * A screen reader finds it as a toolbar, hears the time when it asks, and
 * is told each change of state (paused, the disk nearly full, saving)
 * without being interrupted.
 */
export function RecordingBar() {
  const [view, setView] = useState<BarView | null>(null);
  useEffect(() => window.launcher.onRecordingBar(setView), []);
  const seconds = useSeconds(view);
  if (!view) return null;
  const act = (what: RecordAct) => window.launcher.recordingBarAct(what);
  const taking = view.state === 'recording' || view.state === 'paused';
  const warn = taking && (view.low || !!view.note);
  const status = statusOf(view);
  const ended = view.state === 'idle';

  return (
    <div
      role="toolbar"
      aria-label="Screen Recording"
      className="flex h-full items-center gap-3 px-3 [-webkit-app-region:drag] motion-safe:animate-fade-in"
    >
      <span
        aria-hidden
        className="grid size-launcher-icon-tile shrink-0 place-items-center"
      >
        {view.state === 'saving' ? (
          <LoaderCircle
            size={18}
            className="animate-spin text-launcher-soft motion-reduce:animate-none"
          />
        ) : warn || (ended && view.kept !== true) ? (
          <CircleAlert size={18} className="text-launcher-error" />
        ) : view.state === 'paused' ? (
          <Pause size={16} className="text-launcher-soft" />
        ) : ended ? (
          <Square size={14} className="text-launcher-soft" />
        ) : (
          <CircleDot size={16} className="text-launcher-error" />
        )}
      </span>
      <div className="min-w-0 flex-1">
        {!ended && (
          <p
            role="timer"
            aria-label={`Recorded ${formatClock(seconds)}`}
            className="text-launcher-title font-medium text-launcher-ink tabular-nums"
          >
            {view.state === 'saving' ? 'Saving' : formatClock(seconds)}
          </p>
        )}
        <p
          aria-live="polite"
          className={`text-launcher-small ${warn ? 'text-launcher-error-soft' : 'text-launcher-soft'} ${ended ? 'line-clamp-2' : 'truncate'}`}
        >
          {status}
        </p>
      </div>
      {taking && (
        <div className="flex shrink-0 items-center gap-1">
          <button
            type="button"
            onClick={() => act(view.state === 'paused' ? 'resume' : 'pause')}
            className={button}
          >
            {view.state === 'paused' ? (
              <Play size={12} filled aria-hidden />
            ) : (
              <Pause size={12} aria-hidden />
            )}
            {view.state === 'paused' ? 'Resume' : 'Pause'}
          </button>
          <button
            type="button"
            onClick={() => act('stop')}
            className={`${button} bg-launcher-bar`}
          >
            <Square size={11} aria-hidden />
            Stop
          </button>
        </div>
      )}
    </div>
  );
}
