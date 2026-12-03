import { type HeldState, shortLabel } from '../../shared/launcher/held';
import { Link2, Plus, X } from '../components/icons';
import { fileIcons } from './ResultList';

type HeldChipProps = {
  held: HeldState;
  /** Quick Look on the first file, or closes it. */
  onPreview: () => void;
  /** Lets go of everything held. */
  onRelease: () => void;
  /** Files are being searched for, to add. */
  adding: boolean;
  /** Starts or stops that. */
  onAdd: () => void;
};

/**
 * What is held, in the search field before the cursor: an image as itself,
 * anything else by its kind's icon, its name or how many, and ✕. Clicking
 * it previews it, and dragging it drags the files out. Neither button takes the keys from the search field, where
 * ⌘Y previews and ⌫ and Esc let go.
 */
export function HeldChip({
  held,
  onPreview,
  onRelease,
  adding,
  onAdd,
}: HeldChipProps) {
  const Icon = held.what === 'link' ? Link2 : fileIcons[held.kind];
  return (
    <>
      <span
        draggable={held.what === 'files' || undefined}
        onDragStart={(event) => {
          event.preventDefault();
          // What is held, which main drags out.
          if (held.what === 'files') window.launcher.dragOut(held.id);
        }}
        className="flex h-6.5 shrink-0 items-center rounded-md border border-launcher-line bg-launcher-bar text-[12px] font-medium text-white"
      >
        <button
          type="button"
          tabIndex={-1}
          aria-label={`Preview ${held.label}`}
          aria-keyshortcuts="Meta+Y"
          title={held.label}
          // The cursor stays in the search field; stopping the press itself
          // would stop a drag too.
          onFocus={(event) => {
            if (event.relatedTarget instanceof HTMLElement) {
              event.relatedTarget.focus();
            }
          }}
          onClick={(event) => {
            event.preventDefault();
            onPreview();
          }}
          className="flex h-full items-center gap-1.5 rounded-l-md pr-1.5 pl-1 hover:bg-launcher-line"
        >
          {held.thumbnail ? (
            <img
              src={held.thumbnail}
              alt=""
              draggable={false}
              className="size-4.5 shrink-0 rounded-sm object-cover"
            />
          ) : (
            <Icon size={14} className="ml-0.5 shrink-0 text-launcher-soft" />
          )}
          {shortLabel(held.label)}
        </button>
        <button
          type="button"
          tabIndex={-1}
          aria-label={`Let Go of ${held.label}`}
          aria-keyshortcuts="Escape"
          title="Let Go"
          onMouseDown={(event) => event.preventDefault()}
          onClick={(event) => {
            event.preventDefault();
            onRelease();
          }}
          className="flex h-full items-center rounded-r-md px-1 text-launcher-soft hover:bg-launcher-line hover:text-white"
        >
          <X size={12} />
        </button>
      </span>
      {held.what === 'files' && (
        <button
          type="button"
          tabIndex={-1}
          aria-label="Add Files"
          aria-keyshortcuts="Meta+Shift+O"
          aria-pressed={adding}
          title="Add Files"
          onMouseDown={(event) => event.preventDefault()}
          onClick={(event) => {
            event.preventDefault();
            onAdd();
          }}
          className={`flex size-6.5 shrink-0 items-center justify-center rounded-md border border-launcher-line hover:bg-launcher-line hover:text-white ${adding ? 'bg-launcher-line text-white' : 'bg-launcher-bar text-launcher-soft'}`}
        >
          <Plus size={14} />
        </button>
      )}
    </>
  );
}
