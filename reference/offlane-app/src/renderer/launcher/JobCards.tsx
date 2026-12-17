import { type RefObject, useEffect, useRef, useState } from 'react';

import {
  jobAnnouncement,
  type QuickJob,
  type QuickJobAction,
  quickJobActions,
  quickJobTitles,
} from 'offlane-core/shared/launcher/quickJobs';
import { Check, CircleAlert, LoaderCircle } from '../components/icons';
import { isKey } from './keys';

type JobCardsProps = {
  jobs: readonly QuickJob[];
  /** The one just started: it takes the keys. */
  focusId: string | null;
  inputRef: RefObject<HTMLInputElement | null>;
  onAction: (id: string, action: QuickJobAction) => void;
  /** ⌘Z: undoes the run that just ended. */
  onUndo: () => void;
};

export const JOB_CARDS_ID = 'launcher-jobs';

/** A card's buttons that do something to it, not its title. */
const BUTTONS = 'button:not([data-title])';

/** Moves the keys to the first job's main button, if there is one. */
export function focusJobs(): boolean {
  const button = document.querySelector<HTMLElement>(
    `#${JOB_CARDS_ID} ${BUTTONS}`,
  );
  button?.focus();
  return button !== null;
}

/** The run whose card has the keys, if one has. */
export function focusedJob(): string | null {
  const card = document.activeElement?.closest<HTMLElement>(
    `#${JOB_CARDS_ID} [data-job]`,
  );
  return card?.dataset.job ?? null;
}

/** The quick conversions under way, and those just ended, under the search
 *  field. ←/→ go between a card's buttons, ↑/↓ between cards and on to the
 *  results; typing goes on in the search field. */
export function JobCards({
  jobs,
  focusId,
  inputRef,
  onAction,
  onUndo,
}: JobCardsProps) {
  // Said once as each starts and ends, never each step of its progress.
  const [told] = useState(() => new Map<string, QuickJob['state']>());
  const [said, setSaid] = useState('');
  useEffect(() => {
    const now = jobAnnouncement(told, jobs);
    if (now) setSaid(now);
  }, [jobs, told]);
  const live = (
    <p aria-live="polite" className="sr-only">
      {said}
    </p>
  );
  if (jobs.length === 0) return live;
  return (
    <>
      {live}
      <div
        id={JOB_CARDS_ID}
        role="region"
        aria-label="Jobs"
        className="flex max-h-44 shrink-0 flex-col gap-1.5 overflow-y-auto overscroll-none px-2 pb-1.5"
        onKeyDown={(event) => {
          const { key, metaKey, ctrlKey, altKey } = event;
          const all = [
            ...event.currentTarget.querySelectorAll<HTMLElement>('button'),
          ];
          const toInput = () => inputRef.current?.focus();
          // ⌘Z: undoes the run that just ended, as in the search field.
          if (isKey(event, 'undo')) {
            event.preventDefault();
            if (!event.repeat) onUndo();
            return;
          }
          // ⌘.: cancels the run whose card has the keys, if it is under way.
          if (isKey(event, 'cancel')) {
            event.preventDefault();
            const card = (
              document.activeElement as HTMLElement | null
            )?.closest<HTMLElement>('[data-job]');
            const job = jobs.find(({ id }) => id === card?.dataset.job);
            if (job?.state === 'running' && !event.repeat) {
              onAction(job.id, 'cancel');
            }
            return;
          }
          const cards = [...event.currentTarget.children];
          const here = all.indexOf(document.activeElement as HTMLElement);
          const card = cards.findIndex((one) =>
            one.contains(document.activeElement),
          );
          if (key === 'ArrowRight' || key === 'ArrowLeft') {
            event.preventDefault();
            const next = all[here + (key === 'ArrowRight' ? 1 : -1)];
            if (next && cards[card]?.contains(next)) next.focus();
          } else if (key === 'ArrowDown' || key === 'ArrowUp') {
            event.preventDefault();
            const next = cards[card + (key === 'ArrowDown' ? 1 : -1)];
            const button = next?.querySelector<HTMLElement>(BUTTONS);
            if (button) button.focus();
            else toInput();
          } else if (key === 'Escape') {
            event.preventDefault();
            toInput();
          } else if (
            key !== ' ' &&
            (key.length === 1 || key === 'Backspace') &&
            !metaKey &&
            !ctrlKey &&
            !altKey
          ) {
            // The key lands where the cursor now is.
            toInput();
          }
        }}
      >
        {jobs.map((job) => (
          <JobCard
            key={job.id}
            job={job}
            takesKeys={job.id === focusId}
            inputRef={inputRef}
            onAction={(action) => onAction(job.id, action)}
          />
        ))}
      </div>
    </>
  );
}

function JobCard({
  job,
  takesKeys,
  inputRef,
  onAction,
}: {
  job: QuickJob;
  takesKeys: boolean;
  inputRef: RefObject<HTMLInputElement | null>;
  onAction: (action: QuickJobAction) => void;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const actions = quickJobActions(job);
  const main = actions[0];
  /** Whether the keys were here, as they are lost with a button that goes. */
  const held = useRef(false);

  useEffect(() => {
    if (takesKeys) ref.current?.querySelector<HTMLElement>(BUTTONS)?.focus();
  }, [takesKeys]);
  // Its buttons change as it ends: the keys stay, on the new main one.
  useEffect(() => {
    if (held.current) ref.current?.querySelector<HTMLElement>(BUTTONS)?.focus();
  }, [main]);
  useEffect(
    () => () => {
      // Gone: to the search field, if the keys were here.
      if (held.current) inputRef.current?.focus();
    },
    [inputRef],
  );

  const { state, title, detail, progress } = job;
  return (
    <div
      ref={ref}
      data-job={job.id}
      onFocus={() => {
        held.current = true;
      }}
      onBlur={(event) => {
        // Not when its button is taken away: there is nowhere it went.
        if (event.relatedTarget) {
          held.current = event.currentTarget.contains(event.relatedTarget);
        }
      }}
      className="relative overflow-hidden rounded-launcher-card-css squircle border border-launcher-line bg-launcher-active px-3 py-2"
    >
      <div className="flex items-center gap-3">
        {state === 'running' ? (
          <LoaderCircle
            size={18}
            className="shrink-0 animate-spin text-launcher-soft motion-reduce:animate-none"
          />
        ) : state === 'done' ? (
          <Check size={18} className="shrink-0 text-launcher-done" />
        ) : (
          <CircleAlert size={18} className="shrink-0 text-launcher-error" />
        )}
        <div className="min-w-0 flex-1" title={detail}>
          {job.opens ? (
            // ↵ on it opens the run in History.
            <button
              type="button"
              data-title
              aria-label={`${title}: ${quickJobTitles.session}`}
              onClick={(event) => {
                if (event.detail <= 1) onAction('session');
              }}
              onKeyDown={(event) => {
                if (event.key === 'Enter' && event.repeat) {
                  event.preventDefault();
                }
              }}
              className="block max-w-full truncate rounded-launcher-code-css squircle text-left text-launcher-body font-medium text-launcher-ink outline-none focus-visible:underline"
            >
              {title}
            </button>
          ) : (
            <p className="truncate text-launcher-body font-medium text-launcher-ink">
              {title}
            </p>
          )}
          {/* Two lines, so a note on where it was saved is read whole. A
          long name with no spaces breaks too, so its end is cut with "…" as
          before, rather than clipped where the card ends. */}
          <p
            className={`line-clamp-2 break-words text-launcher-small ${state === 'failed' ? 'text-launcher-error-soft' : 'text-launcher-soft'}`}
          >
            {detail}
          </p>
        </div>
        <div className="flex shrink-0 gap-1.5">
          {actions.map((action) => (
            <button
              key={action}
              type="button"
              onClick={(event) => {
                // A double click, or ↵ held down, isn't meant for what its
                // buttons have become.
                if (event.detail <= 1) onAction(action);
              }}
              onKeyDown={(event) => {
                if (event.key === 'Enter' && event.repeat) {
                  event.preventDefault();
                }
              }}
              className={`h-launcher-card-button rounded-launcher-card-button-css squircle border border-launcher-line px-2.5 text-launcher-small font-medium text-launcher-ink outline-none hover:bg-launcher-line focus-visible:border-launcher-focus-strong focus-visible:bg-launcher-line ${action === main ? 'bg-launcher-bar' : ''}`}
            >
              {quickJobTitles[action]}
            </button>
          ))}
        </div>
      </div>
      {state === 'running' && (
        <div
          role="progressbar"
          aria-label={title}
          aria-valuemin={0}
          aria-valuemax={100}
          aria-valuenow={progress ?? undefined}
          className="mt-2 h-1 overflow-hidden rounded-launcher-pill-css squircle bg-launcher-line"
        >
          <svg
            aria-hidden
            viewBox="0 0 100 1"
            preserveAspectRatio="none"
            className={`h-full w-full text-launcher-ink ${progress === null ? 'animate-pulse motion-reduce:animate-none' : ''}`}
          >
            <rect width={progress ?? 12} height="1" fill="currentColor" />
          </svg>
        </div>
      )}
    </div>
  );
}
