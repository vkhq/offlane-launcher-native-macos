// The hover tint's flag on a list of the launcher's rows or cells: set as
// `data-pointer` once the pointer has really moved over the list, and taken
// off at any key press, wherever the keys are. Rows show the tint only
// under it (`group-data-pointer/rows:hover:`), so rows that move under a
// still pointer while the person types are never tinted.
import { type MouseEvent, useCallback, useEffect, useRef } from 'react';

import { PointerTint } from '../../shared/launcher/pointerTint';

/** What the list's element takes: a ref that keeps its flag, and the
 *  pointer's moves over it. */
export interface PointerTintProps {
  ref: (element: HTMLDivElement | null) => void;
  onMouseMove: (event: MouseEvent) => void;
}

/** The hover tint's flag for one list. */
export function usePointerTint(): PointerTintProps {
  const list = useRef<HTMLElement | null>(null);
  const tint = useRef<PointerTint | null>(null);
  // The flag is set on the element itself, so the list isn't drawn again
  // as it changes.
  tint.current ??= new PointerTint((on) => {
    if (!list.current) return;
    if (on) list.current.dataset.pointer = '';
    else delete list.current.dataset.pointer;
  });

  // Any key, seen before any other handler, as the field takes most of them.
  useEffect(() => {
    const onKey = () => tint.current?.key();
    window.addEventListener('keydown', onKey, true);
    return () => window.removeEventListener('keydown', onKey, true);
  }, []);

  const ref = useCallback((element: HTMLDivElement | null) => {
    if (element === list.current) return;
    list.current = element;
    // A list drawn anew starts without the tint, as the pointer hasn't
    // moved over it yet.
    tint.current?.key();
    if (element) delete element.dataset.pointer;
  }, []);
  const onMouseMove = useCallback(
    (event: MouseEvent) => tint.current?.pointer(event.screenX, event.screenY),
    [],
  );
  return { ref, onMouseMove };
}

/** A row's or cell's classes when it isn't selected: the hover tint under
 *  the pointer, once the pointer has moved over its list. The selected one
 *  keeps its own fill. */
export const HOVER_TINT = 'group-data-pointer/rows:hover:bg-launcher-hover';
