import { type GridCell, cellAt } from 'offlane-core/shared/windows/grid';
import {
  type PointerEvent as ReactPointerEvent,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';

import {
  LOCK_UNLOCK_ID,
  type OverlayContent,
  type OverlayView as Overlay,
  gridCoverLabel,
  gridKeyOf,
  isPickList,
  listRowLabel,
  lockLeft,
  lockLeftLabel,
} from '../../../shared/launcher/overlay';
import { Check, CircleAlert, Lock } from '../../components/icons';
import { RowIcon } from '../RowIcon';
import { otherArt } from '../rowArt';
import { forgetShowPictures, useIconKeys } from '../useIcons';

type Hud = Extract<OverlayContent, { kind: 'hud' }>;
type List = Extract<OverlayContent, { kind: 'list' }>;
type Windows = Extract<OverlayContent, { kind: 'windows' }>;
type Grid = Extract<OverlayContent, { kind: 'grid' }>;
type LockContent = Extract<OverlayContent, { kind: 'lock' }>;

/** A note: what happened, with how far along it is under it. Said once,
 *  as it shows, for VoiceOver. */
function HudContent({ title, detail, tone, progress }: Hud) {
  return (
    <div
      role="status"
      aria-live="polite"
      className="flex h-full items-center motion-safe:animate-fade-in"
    >
      <div className="relative w-full overflow-hidden px-3 py-2">
        <div className="flex items-center gap-3">
          {tone === 'done' ? (
            <Check size={18} className="shrink-0 text-launcher-done" />
          ) : tone === 'warning' ? (
            <CircleAlert size={18} className="shrink-0 text-launcher-error" />
          ) : null}
          <div className="min-w-0 flex-1">
            <p className="truncate text-launcher-body font-medium text-launcher-ink">
              {title}
            </p>
            {detail !== undefined && (
              <p className="truncate text-launcher-small text-launcher-soft">
                {detail}
              </p>
            )}
          </div>
        </div>
        {progress !== undefined && (
          <div
            role="progressbar"
            aria-label={title}
            aria-valuemin={0}
            aria-valuemax={100}
            aria-valuenow={progress}
            className="mt-1.5 h-1 overflow-hidden rounded-launcher-pill-css squircle bg-launcher-line"
          >
            <svg
              aria-hidden
              viewBox="0 0 100 1"
              preserveAspectRatio="none"
              className="h-full w-full text-launcher-ink"
            >
              <rect width={progress} height="1" fill="currentColor" />
            </svg>
          </div>
        )}
      </div>
    </div>
  );
}

/**
 * Rows to pick from, the selected one kept in sight. Where it takes clicks,
 * one on a row says which. A list in a frame of its own is the characters
 * a typed name finds, under the caret: shorter rows, each its character
 * and then its name. The list never has the keys, as the app being typed
 * in keeps them, so the row selected is also said, for VoiceOver, as the
 * selection moves.
 */
function ListContent({
  content: { items, selectedId },
  pick,
  press,
}: {
  content: List;
  pick: boolean;
  press: ((itemId: string) => void) | null;
}) {
  const selected = useRef<HTMLDivElement>(null);
  useEffect(() => {
    selected.current?.scrollIntoView({ block: 'nearest' });
  }, [selectedId]);
  const chosen = items.find(({ id }) => id === selectedId);
  return (
    <>
      <div
        role="listbox"
        aria-activedescendant={
          selectedId === undefined ? undefined : `overlay-${selectedId}`
        }
        className={`h-full overflow-y-auto motion-safe:animate-fade-in ${pick ? 'p-launcher-pick-pad' : 'p-2'}`}
      >
        {items.map(({ id, title, detail }) => (
          <div
            key={id}
            id={`overlay-${id}`}
            ref={id === selectedId ? selected : undefined}
            role="option"
            aria-selected={id === selectedId}
            aria-label={listRowLabel({ id, title, detail })}
            onClick={
              press
                ? (event) => {
                    event.stopPropagation();
                    press(id);
                  }
                : undefined
            }
            className={
              pick
                ? `flex h-launcher-pick-row items-center gap-2 rounded-launcher-pick-row-css squircle px-2 ${id === selectedId ? 'bg-launcher-active' : ''}`
                : `flex h-launcher-row items-center gap-3 rounded-launcher-row-css squircle px-3 ${id === selectedId ? 'bg-launcher-active' : ''}`
            }
          >
            {pick ? (
              <>
                <p
                  aria-hidden
                  className="w-launcher-pick-glyph shrink-0 text-center text-launcher-large text-launcher-ink"
                >
                  {title}
                </p>
                {detail !== undefined && (
                  <p
                    aria-hidden
                    className="min-w-0 flex-1 truncate text-launcher-body text-launcher-ink"
                  >
                    {detail}
                  </p>
                )}
              </>
            ) : (
              <>
                <p
                  aria-hidden
                  className="min-w-0 flex-1 truncate text-launcher-body text-launcher-ink"
                >
                  {title}
                </p>
                {detail !== undefined && (
                  <p
                    aria-hidden
                    className="shrink-0 truncate text-launcher-small text-launcher-soft"
                  >
                    {detail}
                  </p>
                )}
              </>
            )}
          </div>
        ))}
      </div>
      <p role="status" aria-live="polite" className="sr-only">
        {chosen === undefined ? '' : listRowLabel(chosen)}
      </p>
    </>
  );
}

/**
 * Windows side by side, in rows, the selected one kept in sight: each with
 * a picture of it, or its app's icon, and its name and what is said under
 * it. Until a picture comes, or where there is none, Window List's row
 * picture stands in its place. A click on one says which.
 */
function WindowsContent({
  content: { items, selectedId, pictures },
  press,
}: {
  content: Windows;
  press: ((itemId: string) => void) | null;
}) {
  const selected = useRef<HTMLDivElement>(null);
  useEffect(() => {
    selected.current?.scrollIntoView({ block: 'nearest' });
  }, [selectedId]);
  const keys = useMemo(
    () => items.flatMap(({ image }) => (image ? [image] : [])),
    [items],
  );
  const icons = useIconKeys(keys);
  return (
    <div
      role="listbox"
      aria-label="Windows"
      aria-orientation="horizontal"
      aria-activedescendant={`overlay-${selectedId}`}
      className="flex h-full flex-wrap content-start overflow-y-auto p-2 motion-safe:animate-fade-in"
    >
      {items.map(({ id, title, detail, image }) => {
        const url = image === undefined ? undefined : icons.get(image);
        return (
          <div
            key={id}
            id={`overlay-${id}`}
            ref={id === selectedId ? selected : undefined}
            role="option"
            aria-selected={id === selectedId}
            aria-label={detail === undefined ? title : `${title}, ${detail}`}
            onClick={
              press
                ? (event) => {
                    event.stopPropagation();
                    press(id);
                  }
                : undefined
            }
            className={`flex h-launcher-window-tall w-launcher-window shrink-0 flex-col items-center gap-1 rounded-launcher-cell-css squircle p-2 ${id === selectedId ? 'bg-launcher-active' : ''}`}
          >
            <div
              aria-hidden
              className="flex h-launcher-window-picture w-full shrink-0 items-center justify-center"
            >
              {url !== undefined ? (
                <img
                  src={url}
                  alt=""
                  draggable={false}
                  className={
                    pictures
                      ? 'max-h-full max-w-full rounded-launcher-cell-image-css squircle object-contain'
                      : 'size-launcher-window-icon object-contain'
                  }
                />
              ) : (
                <RowIcon art={otherArt.window} />
              )}
            </div>
            <p className="w-full truncate text-center text-launcher-small font-medium text-launcher-ink">
              {title}
            </p>
            {detail !== undefined && (
              <p className="w-full truncate text-center text-launcher-caption text-launcher-soft">
                {detail}
              </p>
            )}
          </div>
        );
      })}
    </div>
  );
}

// Whole class names, each written out, so the styles are built for every
// size of grid there may be (2 to 12 each way); index by the count.
const COLUMNS = [
  '',
  '',
  'grid-cols-2',
  'grid-cols-3',
  'grid-cols-4',
  'grid-cols-5',
  'grid-cols-6',
  'grid-cols-7',
  'grid-cols-8',
  'grid-cols-9',
  'grid-cols-10',
  'grid-cols-11',
  'grid-cols-12',
];
const ROWS = [
  '',
  '',
  'grid-rows-2',
  'grid-rows-3',
  'grid-rows-4',
  'grid-rows-5',
  'grid-rows-6',
  'grid-rows-7',
  'grid-rows-8',
  'grid-rows-9',
  'grid-rows-10',
  'grid-rows-11',
  'grid-rows-12',
];
// Where the covered cells start (from the first, 1) and how many they span.
const COLUMN_START = [
  '',
  'col-start-1',
  'col-start-2',
  'col-start-3',
  'col-start-4',
  'col-start-5',
  'col-start-6',
  'col-start-7',
  'col-start-8',
  'col-start-9',
  'col-start-10',
  'col-start-11',
  'col-start-12',
];
const COLUMN_SPAN = [
  '',
  'col-span-1',
  'col-span-2',
  'col-span-3',
  'col-span-4',
  'col-span-5',
  'col-span-6',
  'col-span-7',
  'col-span-8',
  'col-span-9',
  'col-span-10',
  'col-span-11',
  'col-span-12',
];
const ROW_START = [
  '',
  'row-start-1',
  'row-start-2',
  'row-start-3',
  'row-start-4',
  'row-start-5',
  'row-start-6',
  'row-start-7',
  'row-start-8',
  'row-start-9',
  'row-start-10',
  'row-start-11',
  'row-start-12',
];
const ROW_SPAN = [
  '',
  'row-span-1',
  'row-span-2',
  'row-span-3',
  'row-span-4',
  'row-span-5',
  'row-span-6',
  'row-span-7',
  'row-span-8',
  'row-span-9',
  'row-span-10',
  'row-span-11',
  'row-span-12',
];

/**
 * A grid over a display: its cells, those covered drawn as one, and what it
 * takes, said in the middle. It has the keys: an arrow, with ⇧ or without,
 * ↵ and Esc are each told to main. A drag is told as it starts, as it
 * reaches another cell, and as it ends, at its point on the grid; main
 * puts that on the screen, and the service draws the grid again.
 */
function GridContent({ content }: { content: Grid }) {
  const { columns, rows, selected, title } = content;
  /** The cell a drag last reached, so a move within it isn't told again. */
  const reached = useRef<GridCell | null>(null);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      const input = gridKeyOf(event.key, event.shiftKey);
      if (!input) return;
      event.preventDefault();
      window.launcher.overlayInput(input);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  const drag = (
    stage: 'start' | 'move' | 'end',
    event: ReactPointerEvent<HTMLDivElement>,
  ) => {
    const { clientX: x, clientY: y, currentTarget } = event;
    const cell = cellAt(
      {
        x: 0,
        y: 0,
        width: currentTarget.clientWidth,
        height: currentTarget.clientHeight,
      },
      { columns, rows },
      { x, y },
    );
    if (stage === 'move') {
      const last = reached.current;
      if (!last) return;
      if (last.column === cell.column && last.row === cell.row) return;
    }
    reached.current = stage === 'end' ? null : cell;
    window.launcher.overlayInput({ drag: stage, x, y });
  };

  return (
    <div
      role="dialog"
      aria-label={title}
      className="relative h-full touch-none select-none motion-safe:animate-fade-in"
      onPointerDown={(event) => {
        if (event.button !== 0) return;
        event.currentTarget.setPointerCapture(event.pointerId);
        drag('start', event);
      }}
      onPointerMove={(event) => drag('move', event)}
      // Told even without a start: a press made before the grid showed
      // ends here, and the service starts it where it comes up.
      onPointerUp={(event) => {
        if (event.button === 0) drag('end', event);
      }}
      // Taken away by the system: what it reached is kept as it was.
      onPointerCancel={() => {
        reached.current = null;
      }}
    >
      <div
        aria-hidden
        className={`grid h-full p-1 ${COLUMNS[columns]} ${ROWS[rows]}`}
      >
        {Array.from({ length: columns * rows }, (_, index) => (
          <div
            key={index}
            className="m-1 rounded-launcher-cell-css squircle border border-launcher-line bg-launcher-field"
          />
        ))}
      </div>
      {/* The cells covered, on a grid of their own laid over the first, as
          one placed by its row and column would push the others aside. */}
      <div
        aria-hidden
        className={`absolute inset-0 grid p-1 ${COLUMNS[columns]} ${ROWS[rows]}`}
      >
        <div
          className={`m-1 rounded-launcher-cell-css squircle border-2 border-launcher-focus bg-launcher-active ${COLUMN_START[selected.column + 1]} ${COLUMN_SPAN[selected.columns]} ${ROW_START[selected.row + 1]} ${ROW_SPAN[selected.rows]}`}
        />
      </div>
      <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
        <div className="flex flex-col items-center gap-1 rounded-launcher-card-css squircle bg-launcher-tint px-4 py-3">
          <p className="text-launcher-body font-medium text-launcher-ink">
            {title}
          </p>
          <p
            role="status"
            aria-live="polite"
            className="text-launcher-small text-launcher-soft"
          >
            {gridCoverLabel(content)}
          </p>
        </div>
      </div>
    </div>
  );
}

/**
 * A display covered while the keyboard is locked: what is going on, what is
 * left of the lock, counted down each second, and an Unlock button, which
 * is all that can end it early, as the keys are kept from everything. A
 * press on it is told to main; anywhere else, nothing.
 */
function LockScreen({ title, detail, until }: LockContent) {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    setNow(Date.now());
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [until]);
  return (
    <div
      role="alertdialog"
      aria-modal="true"
      aria-labelledby="overlay-lock-title"
      aria-describedby={
        detail === undefined ? undefined : 'overlay-lock-detail'
      }
      className="flex h-full flex-col items-center justify-center gap-3 px-6 text-center motion-safe:animate-fade-in"
    >
      <Lock size={28} aria-hidden className="text-launcher-ink" />
      <h1
        id="overlay-lock-title"
        className="text-launcher-large font-semibold text-launcher-ink"
      >
        {title}
      </h1>
      {detail !== undefined && (
        <p
          id="overlay-lock-detail"
          className="max-w-launcher-walk-text text-launcher-body text-launcher-soft"
        >
          {detail}
        </p>
      )}
      <p
        role="timer"
        aria-label={lockLeftLabel(until, now)}
        className="text-launcher-answer font-medium text-launcher-ink tabular-nums"
      >
        {lockLeft(until, now)}
      </p>
      <button
        type="button"
        onClick={() => window.launcher.overlayPress(LOCK_UNLOCK_ID)}
        className="h-launcher-card-button rounded-launcher-card-button-css squircle border border-launcher-line bg-launcher-bar px-2.5 text-launcher-small font-medium text-launcher-ink outline-none hover:bg-launcher-line focus-visible:border-launcher-focus-strong focus-visible:bg-launcher-line"
      >
        Unlock
      </button>
    </div>
  );
}

/**
 * An overlay, in a window of its own away from the panel: a note, the
 * outline of its frame, a short list, a strip of windows, a grid over a
 * display, or a lock over every display. Only a grid has the keys; where
 * another takes clicks, a press is told to main, which decides what it
 * means.
 */
export function OverlayView() {
  const [view, setView] = useState<Overlay | null>(null);
  useEffect(() => window.launcher.onOverlay(setView), []);
  // The pictures of windows are what they showed as the strip opened: let
  // go of once it has gone, so none is kept, or shown the next time.
  useEffect(() => {
    if (!view) forgetShowPictures();
  }, [view]);
  if (!view) return null;
  const { content, clickThrough } = view;
  // A grid says what was done on it as input, never as a press, and a lock
  // is pressed only on its button.
  const press =
    clickThrough || content.kind === 'grid' || content.kind === 'lock'
      ? null
      : window.launcher.overlayPress;
  return (
    <div className="h-full" onClick={press ? () => press(null) : undefined}>
      {content.kind === 'hud' ? (
        <HudContent {...content} />
      ) : content.kind === 'list' ? (
        <ListContent content={content} pick={isPickList(view)} press={press} />
      ) : content.kind === 'windows' ? (
        <WindowsContent content={content} press={press} />
      ) : content.kind === 'grid' ? (
        <GridContent content={content} />
      ) : content.kind === 'lock' ? (
        <LockScreen {...content} />
      ) : (
        // Only an outline, of where a window dragged to a screen's edge
        // will go: nothing to read, as the window itself says what it is.
        // It fades in as it first shows, and moves at once from one place
        // to the next, keeping up with the pointer.
        <div
          aria-hidden
          className="h-full rounded-launcher-snap-css squircle snap-preview motion-safe:animate-fade-in"
        />
      )}
    </div>
  );
}
