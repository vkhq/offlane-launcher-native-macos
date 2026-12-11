import { type RefObject, useId } from 'react';

import type {
  FileAccessChoice,
  FileAccessView,
} from 'offlane-core/shared/launcher/fileAccess';

/** A button of the view, as a card's buttons are drawn. */
const accessButton =
  'flex h-launcher-card-button shrink-0 items-center gap-1.5 rounded-launcher-card-button-css squircle border border-launcher-line px-2.5 text-launcher-small font-medium text-launcher-ink outline-none hover:bg-launcher-line focus-visible:border-launcher-focus-strong focus-visible:bg-launcher-line';

/** A key as a button says it; wide enough for a word such as Esc. */
const keyHint =
  'flex h-launcher-keycap min-w-launcher-keycap items-center justify-center rounded-launcher-keycap-css squircle border border-launcher-line px-1 font-sans text-launcher-caption text-launcher-soft';

/** How each key the core names is told to VoiceOver. */
const KEY_NAMES: Readonly<Record<string, string>> = {
  '↵': 'Enter',
  Esc: 'Escape',
};

/**
 * The view shown in place of the files view until the person says whether
 * Offlane may list their files. The core describes it, so every launcher
 * draws the same: its title, its body, its three buttons with their keys,
 * and the line under them, which says so while Full Disk Access is waited
 * for. The keys themselves are the search field's (↵ and Esc); the buttons
 * are reached with ⇥ from there.
 */
export function FileAccess({
  view,
  buttonsRef,
  onChoose,
  onLeave,
}: {
  view: FileAccessView;
  /** Where the buttons are, so ⇥ in the search field can reach them. */
  buttonsRef?: RefObject<HTMLDivElement | null>;
  onChoose: (choice: FileAccessChoice) => void;
  /** Esc on a button: as Not Now, from wherever the keys are. */
  onLeave: () => void;
}) {
  const id = useId();
  return (
    <section
      aria-labelledby={`${id}-title`}
      aria-describedby={`${id}-body`}
      className="px-5 pt-3 pb-6"
    >
      <h2
        id={`${id}-title`}
        className="text-launcher-large font-semibold text-launcher-ink"
      >
        {view.title}
      </h2>
      <p
        id={`${id}-body`}
        className="mt-1.5 max-w-launcher-walk-text text-launcher-body leading-relaxed text-launcher-soft"
      >
        {view.body}
      </p>
      <div ref={buttonsRef} className="mt-4 flex flex-wrap gap-1.5">
        {view.buttons.map(({ choice, label, keys }) => (
          <button
            key={choice}
            type="button"
            aria-keyshortcuts={
              keys?.map((key) => KEY_NAMES[key] ?? key).join(' ') || undefined
            }
            onClick={(event) => {
              // ↵ held down on a button presses it once.
              if (event.detail <= 1) onChoose(choice);
            }}
            onKeyDown={(event) => {
              if (event.key === 'Enter' && event.repeat) event.preventDefault();
              if (event.key === 'Escape') {
                event.preventDefault();
                onLeave();
              }
            }}
            className={accessButton}
          >
            <span>{label}</span>
            {keys?.map((key) => (
              <kbd key={key} className={keyHint}>
                {key}
              </kbd>
            ))}
          </button>
        ))}
      </div>
      {/* Said to VoiceOver as it changes: waiting for access, or not. */}
      <p role="status" className="mt-3 text-launcher-small text-launcher-soft">
        {view.note}
      </p>
    </section>
  );
}
