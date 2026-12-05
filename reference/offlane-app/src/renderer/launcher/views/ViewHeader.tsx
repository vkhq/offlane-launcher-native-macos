import type { ReactNode } from 'react';

import { ChevronLeft } from '../../components/icons';

/** A view's top row, where the search row is: a way back, then its own. */
export function ViewHeader({
  onBack,
  plain = false,
  children,
}: {
  onBack: () => void;
  /** The arrow alone, with no box. */
  plain?: boolean;
  children: ReactNode;
}) {
  return (
    <div className="flex h-launcher-header shrink-0 items-center gap-3 px-4">
      <button
        type="button"
        tabIndex={-1}
        aria-label="Back"
        // The keys stay where they were.
        onMouseDown={(event) => event.preventDefault()}
        onClick={onBack}
        className={`flex size-launcher-chip shrink-0 items-center justify-center rounded-launcher-button-css squircle ${plain ? 'hover:bg-launcher-active' : 'bg-launcher-bar hover:bg-launcher-line'}`}
      >
        <ChevronLeft size={plain ? 20 : 14} className="text-launcher-ink" />
      </button>
      {children}
    </div>
  );
}
