import { type RefObject, useEffect, useId, useRef, useState } from 'react';

import { acceleratorFromKey } from 'offlane-core/shared/launcher/hotkey';
import type {
  Walkthrough,
  WalkTryRow,
} from 'offlane-core/shared/launcher/walkthrough';
import { cardKeyStep, pageKeyStep } from '../../shared/launcher/walkthrough';
import { Check } from '../components/icons';
import { Kbd } from './Footer';
import { boxClass } from './views/form/parts';

export const WALK_CARD_ID = 'launcher-walkthrough';

/** Moves the keys to the card's main button, if the card is there. */
export function focusWalkCard(): boolean {
  const button = document.querySelector<HTMLElement>(
    `#${WALK_CARD_ID} button[data-main]`,
  );
  button?.focus();
  return button !== null;
}

/** Which step this is of how many, as it is written and said. */
const stepOf = ({ number, count }: Walkthrough) => `Step ${number} of ${count}`;

/** A button of the bar at a step's foot, as a form's is drawn. */
const barButton =
  'flex h-launcher-bar shrink-0 items-center gap-1 rounded-launcher-pill-css squircle border border-launcher-line bg-launcher-menu/90 px-3.5 text-launcher-body font-medium outline-none backdrop-blur-launcher-glass hover:bg-launcher-menu focus-visible:border-launcher-focus-strong';

/** A button of the card, as a run's card has them. */
const cardButton =
  'h-launcher-card-button rounded-launcher-card-button-css squircle border border-launcher-line px-2.5 text-launcher-small font-medium text-launcher-ink outline-none hover:bg-launcher-line focus-visible:border-launcher-focus-strong focus-visible:bg-launcher-line';

type StepProps = {
  walkthrough: Walkthrough;
  /** The step's own button: on to the next step, or done. */
  onNext: () => void;
  /** Ends it at once. */
  onSkip: () => void;
};

type WalkPageProps = StepProps & {
  /** Something to say: what went wrong, or that the core is away. */
  note: string | null;
  /** Tries a new hotkey for the launcher; what is wrong with it, if it
   *  couldn't be set. */
  onHotkey: (accelerator: string) => Promise<string | null>;
  /** Asks macOS for Accessibility. */
  onAllow: () => void;
  /** Asks again how the step stands: macOS may have been told meanwhile. */
  onRefresh: () => void;
};

/**
 * A step of the first-run walkthrough that has the whole panel: choosing
 * the hotkey, and allowing Accessibility. ↵ moves on, Esc hides the
 * launcher, and the step is there again when it next shows.
 */
export function WalkPage({
  walkthrough,
  note,
  onNext,
  onSkip,
  onHotkey,
  onAllow,
  onRefresh,
}: WalkPageProps) {
  const titleId = useId();
  const nextRef = useRef<HTMLButtonElement>(null);
  /** A new hotkey is being waited for. */
  const [recording, setRecording] = useState(false);
  const { step } = walkthrough;

  // Each step starts with the keys on its own button, so ↵ moves on.
  useEffect(() => nextRef.current?.focus(), [step]);

  // Back from System Settings: what macOS allows now is asked again.
  useEffect(() => {
    if (step !== 'accessibility') return;
    window.addEventListener('focus', onRefresh);
    return () => window.removeEventListener('focus', onRefresh);
  }, [step, onRefresh]);

  return (
    <section
      aria-labelledby={titleId}
      className="flex min-h-0 flex-1 flex-col"
      // A click beside the buttons leaves the keys where they are, so ↵
      // and Esc go on working.
      onMouseDown={(event) => {
        if (!(event.target as HTMLElement).closest('button')) {
          event.preventDefault();
        }
      }}
      onKeyDown={(event) => {
        if (event.nativeEvent.isComposing) return;
        const { metaKey, ctrlKey, altKey, shiftKey } = event;
        const action = pageKeyStep({
          key: event.key,
          plain: !metaKey && !ctrlKey && !altKey && !shiftKey,
          repeat: event.repeat,
          recording,
          onButton: event.target instanceof HTMLButtonElement,
        });
        if (!action) return;
        event.preventDefault();
        // The hotkey's own button stops its wait itself.
        if (action === 'next') onNext();
        else if (action === 'hide') void window.launcher.hide();
      }}
    >
      <p className="flex h-launcher-header shrink-0 items-center px-5 text-launcher-small font-medium text-launcher-soft">
        {stepOf(walkthrough)}
      </p>
      <div className="min-h-0 flex-1 overflow-y-auto overscroll-none px-5 pb-14">
        <h1
          id={titleId}
          className="text-launcher-large font-semibold text-launcher-ink"
        >
          {walkthrough.title}
        </h1>
        <p className="mt-1.5 max-w-launcher-walk-text text-launcher-body leading-relaxed text-launcher-soft">
          {walkthrough.detail}
        </p>
        {walkthrough.hotkey && (
          <HotkeyStep
            hotkey={walkthrough.hotkey}
            recording={recording}
            onRecording={setRecording}
            onHotkey={onHotkey}
          />
        )}
        {walkthrough.accessibility && (
          <div className="mt-5 flex h-launcher-field items-center">
            {walkthrough.accessibility === 'granted' ? (
              <p className="flex items-center gap-2 text-launcher-body font-medium text-launcher-ink">
                <Check size={16} className="shrink-0 text-launcher-done" />
                Allowed
              </p>
            ) : (
              <button
                type="button"
                onClick={onAllow}
                className={`${cardButton} bg-launcher-bar`}
              >
                Open System Settings
              </button>
            )}
          </div>
        )}
      </div>
      {/* Said to VoiceOver as each step comes. */}
      <p aria-live="polite" className="sr-only">
        {`${stepOf(walkthrough)}: ${walkthrough.title}`}
      </p>
      <div className="absolute inset-x-0 bottom-0 flex items-center justify-between gap-3 px-2 pb-2">
        <button
          type="button"
          onClick={onSkip}
          className={`${barButton} text-launcher-soft`}
        >
          {walkthrough.skip}
        </button>
        <span
          role="status"
          className="min-w-0 truncate text-launcher-small text-launcher-soft"
        >
          {note}
        </span>
        <button
          ref={nextRef}
          type="button"
          aria-keyshortcuts="Enter"
          onClick={(event) => {
            // ↵ held down isn't meant for the step that comes next.
            if (event.detail <= 1) onNext();
          }}
          onKeyDown={(event) => {
            if (event.key === 'Enter' && event.repeat) event.preventDefault();
          }}
          className={`${barButton} pr-2.5 text-launcher-ink`}
        >
          <span className="mr-1">{walkthrough.next}</span>
          <Kbd>↵</Kbd>
        </button>
      </div>
    </section>
  );
}

/** The hotkey as it is, changed by pressing another, and how ⌘Space is
 *  freed for it. */
function HotkeyStep({
  hotkey,
  recording,
  onRecording,
  onHotkey,
}: {
  hotkey: NonNullable<Walkthrough['hotkey']>;
  recording: boolean;
  onRecording: (recording: boolean) => void;
  onHotkey: (accelerator: string) => Promise<string | null>;
}) {
  const id = useId();
  /** Why the hotkey pressed last couldn't be set. */
  const [problem, setProblem] = useState<string | null>(null);
  /** The same as `recording`, as it is now, for what is heard late. */
  const waiting = useRef(false);

  // No hotkey fires while a new one is pressed: not the launcher's either,
  // which would hide this.
  const record = (on: boolean) => {
    if (waiting.current === on) return;
    waiting.current = on;
    window.launcher.recordHotkey(on);
    onRecording(on);
  };
  // Gone in the middle of pressing one: they fire again.
  useEffect(
    () => () => {
      if (waiting.current) window.launcher.recordHotkey(false);
    },
    [],
  );

  return (
    <>
      <div className="mt-5 flex items-center gap-3">
        <span
          id={`${id}-label`}
          className="text-launcher-small font-medium text-launcher-soft"
        >
          Hotkey
        </span>
        <button
          id={id}
          type="button"
          // Its name, then the hotkey it has, or that it waits for one.
          aria-labelledby={`${id}-label ${id}`}
          aria-describedby={`${id}-note`}
          aria-invalid={problem !== null}
          onClick={() => {
            setProblem(null);
            record(!recording);
          }}
          onBlur={() => record(false)}
          onKeyDown={(event) => {
            if (!recording) return;
            const { metaKey, ctrlKey, altKey, shiftKey } = event;
            const plain = !metaKey && !ctrlKey && !altKey && !shiftKey;
            if (plain && event.key === 'Escape') {
              // Esc stops the wait, and goes no further.
              event.preventDefault();
              event.stopPropagation();
              record(false);
              return;
            }
            // Every other key is the hotkey's, never the step's.
            event.preventDefault();
            event.stopPropagation();
            const accelerator = acceleratorFromKey(event);
            if (!accelerator) return; // still holding modifiers
            record(false);
            onHotkey(accelerator).then(setProblem, (error) =>
              setProblem(
                error instanceof Error ? error.message : String(error),
              ),
            );
          }}
          className={`${boxClass(problem !== null)} h-launcher-field min-w-launcher-walk-hotkey px-3 text-left text-launcher-body font-medium text-launcher-ink outline-none focus-visible:border-launcher-focus-edge focus-visible:ring-1 focus-visible:ring-launcher-focus`}
        >
          {recording ? (
            <span className="text-launcher-faint">Press keys…</span>
          ) : (
            hotkey.shown
          )}
        </button>
      </div>
      <p
        id={`${id}-note`}
        role={problem ? 'alert' : undefined}
        className={`pt-2 text-launcher-small leading-launcher-note font-medium ${problem ? 'text-launcher-error' : 'text-launcher-soft'}`}
      >
        {problem ??
          (recording
            ? 'Press the new hotkey, with ⌘, ⌃ or ⌥. Esc cancels.'
            : 'Click to record another.')}
      </p>
      <h2 className="mt-5 text-launcher-heading font-semibold text-launcher-ink">
        {hotkey.freeing.title}
      </h2>
      <ol className="mt-1.5 max-w-launcher-walk-text list-decimal pl-5 text-launcher-body leading-relaxed text-launcher-soft">
        {hotkey.freeing.steps.map((line) => (
          <li key={line}>{line}</li>
        ))}
      </ol>
    </>
  );
}

type WalkCardProps = StepProps & {
  inputRef: RefObject<HTMLInputElement | null>;
  /** ↑ from the card: to what is above it, if anything takes the keys. */
  onAbove: () => boolean;
};

/**
 * The walkthrough's last step, above the results as a run's card is: three
 * things to try in main search, each ticked once it was done. The keys stay
 * in the search field; ↑ from the first row comes here, ← and → go between
 * its buttons, and ↓, Esc or typing go back.
 */
export function WalkCard({
  walkthrough,
  inputRef,
  onNext,
  onSkip,
  onAbove,
}: WalkCardProps) {
  const titleId = useId();
  const tries = walkthrough.tries ?? [];
  const done = tries.filter((one) => one.done);
  return (
    <section
      id={WALK_CARD_ID}
      aria-labelledby={titleId}
      className="shrink-0 px-2 pb-1.5"
      onKeyDown={(event) => {
        const action = cardKeyStep(event);
        if (!action) return;
        const buttons = [
          ...event.currentTarget.querySelectorAll<HTMLElement>('button'),
        ];
        const here = buttons.indexOf(document.activeElement as HTMLElement);
        const toInput = () => inputRef.current?.focus();
        if (action === 'type') {
          // The key lands where the cursor now is.
          toInput();
          return;
        }
        event.preventDefault();
        if (action === 'left') buttons[here - 1]?.focus();
        else if (action === 'right') buttons[here + 1]?.focus();
        else if (action === 'to-field' || !onAbove()) toInput();
      }}
    >
      <div className="rounded-launcher-card-css squircle border border-launcher-line bg-launcher-active px-3 py-2">
        <div className="flex items-center gap-3">
          <div className="min-w-0 flex-1">
            <h2
              id={titleId}
              className="truncate text-launcher-body font-medium text-launcher-ink"
            >
              {walkthrough.title}
            </h2>
            <p className="truncate text-launcher-small text-launcher-soft">
              {stepOf(walkthrough)} · {walkthrough.detail}
            </p>
          </div>
          <div className="flex shrink-0 gap-1.5">
            <button
              type="button"
              tabIndex={-1}
              onClick={onSkip}
              className={cardButton}
            >
              {walkthrough.skip}
            </button>
            <button
              type="button"
              tabIndex={-1}
              data-main
              onClick={(event) => {
                if (event.detail <= 1) onNext();
              }}
              onKeyDown={(event) => {
                if (event.key === 'Enter' && event.repeat) {
                  event.preventDefault();
                }
              }}
              className={`${cardButton} bg-launcher-bar`}
            >
              {walkthrough.next}
            </button>
          </div>
        </div>
        <ul className="mt-2 flex flex-col gap-1.5">
          {tries.map((one) => (
            <TryRow key={one.id} row={one} />
          ))}
        </ul>
      </div>
      {/* Said to VoiceOver as each is ticked. */}
      <p aria-live="polite" className="sr-only">
        {done.length > 0
          ? `${done.at(-1)?.title}: done. ${done.length} of ${tries.length}.`
          : ''}
      </p>
    </section>
  );
}

/** One thing to try: ticked once done, an empty box until then. */
function TryRow({ row }: { row: WalkTryRow }) {
  return (
    <li className="flex items-center gap-2.5">
      {row.done ? (
        <Check size={16} className="shrink-0 text-launcher-done" />
      ) : (
        <span className="m-px size-launcher-walk-tick shrink-0 rounded-launcher-pill-css squircle border border-launcher-line" />
      )}
      <span className="sr-only">{row.done ? 'Done:' : 'To do:'}</span>
      <span
        className={`shrink-0 text-launcher-small font-medium ${row.done ? 'text-launcher-soft' : 'text-launcher-ink'}`}
      >
        {row.title}
      </span>
      <span className="truncate text-launcher-small text-launcher-soft">
        {row.detail}
      </span>
    </li>
  );
}
