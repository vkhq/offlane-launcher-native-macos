import { type KeyboardEvent, useId, useRef } from 'react';

type ConfirmDialogProps = {
  /** What is asked: "Delete this capture? It can’t be undone." */
  question: string;
  /** The button that does it: "Delete". */
  confirm: string;
  onConfirm: () => void;
  onCancel: () => void;
};

/** Each button: as the launcher's other buttons are. */
const BUTTON =
  'h-launcher-card-button rounded-launcher-card-button-css squircle border border-launcher-line bg-launcher-bar px-2.5 text-launcher-small font-medium outline-none hover:bg-launcher-line focus-visible:border-launcher-focus-strong focus-visible:bg-launcher-line';

/**
 * A question asked once before something that can't be undone, over the
 * panel: what is asked, Cancel and the button that does it. Cancel has the
 * keys as it opens, so ↵ pressed out of habit does nothing; Esc cancels,
 * and Tab moves between the two buttons only. VoiceOver reads it as an
 * alert, the question with it.
 */
export function ConfirmDialog({
  question,
  confirm,
  onConfirm,
  onCancel,
}: ConfirmDialogProps) {
  const questionId = useId();
  const cancelRef = useRef<HTMLButtonElement>(null);
  const confirmRef = useRef<HTMLButtonElement>(null);

  const onKeyDown = (event: KeyboardEvent) => {
    // Kept here: not the view's Esc, which would go back from it.
    event.stopPropagation();
    if (event.key === 'Escape') {
      event.preventDefault();
      onCancel();
    } else if (event.key === 'Tab') {
      event.preventDefault();
      const other =
        document.activeElement === cancelRef.current ? confirmRef : cancelRef;
      other.current?.focus();
    }
  };

  return (
    <div
      className="absolute inset-0 z-20 flex items-center justify-center rounded-launcher-panel-css squircle bg-launcher-tint"
      // A press outside it is no answer, and keeps the keys in it.
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) event.preventDefault();
      }}
    >
      <div
        role="alertdialog"
        aria-modal="true"
        aria-labelledby={questionId}
        onKeyDown={onKeyDown}
        className="flex w-launcher-menu flex-col gap-3 rounded-launcher-menu-css squircle border border-launcher-line bg-launcher-menu p-4 shadow-launcher-menu motion-safe:animate-fade-in"
      >
        <p
          id={questionId}
          className="text-launcher-body font-medium text-launcher-ink"
        >
          {question}
        </p>
        <div className="flex justify-end gap-2">
          <button
            ref={cancelRef}
            type="button"
            autoFocus
            onClick={onCancel}
            className={`${BUTTON} text-launcher-ink`}
          >
            Cancel
          </button>
          <button
            ref={confirmRef}
            type="button"
            onClick={onConfirm}
            className={`${BUTTON} text-launcher-danger`}
          >
            {confirm}
          </button>
        </div>
      </div>
    </div>
  );
}
