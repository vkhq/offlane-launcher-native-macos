import {
  type RefObject,
  useCallback,
  useEffect,
  useRef,
  useState,
} from 'react';

import type { FileKind } from 'offlane-core/shared/fileKinds';
import {
  classifyDrop,
  type Dropped,
  edgeScroll,
  kindsOfDrag,
  namesOfDrag,
} from '../../shared/launcher/dropped';

/** What is being dragged over the panel. */
export interface Dragging {
  /** The kinds of files, where that can be told. */
  kinds: FileKind[] | null;
  /** Their names as their types say them (see namesOfDrag), with `kinds`. */
  names: string[] | null;
  /** The row under the pointer, by its item's id. */
  itemId: string | null;
}

interface DropOptions {
  /** Where rows are dropped on; it scrolls near its ends. */
  listRef: RefObject<HTMLDivElement | null>;
  /** A drop isn't taken: a form is open, which it would lose. */
  refuses: boolean;
  onDrop: (
    dropped: Dropped,
    files: File[],
    target: { itemId: string | null; add: boolean },
  ) => void;
}

/**
 * Files, links and text dragged onto the panel from elsewhere. Whatever is
 * dropped, the page never opens it itself.
 */
export function useDrop(options: DropOptions): {
  dragging: Dragging | null;
  /** The panel is hiding: nothing is over it any more. */
  stop: () => void;
} {
  const [dragging, setDragging] = useState<Dragging | null>(null);
  const latest = useRef(options);
  /** A drag that began in the panel: its own text, say, or its files. */
  const own = useRef(false);
  useEffect(() => {
    latest.current = options;
  });

  useEffect(() => {
    const taken = (event: DragEvent) =>
      !own.current &&
      !!event.dataTransfer &&
      // A form takes text in its fields, as ever.
      !(latest.current.refuses && !event.dataTransfer.types.includes('Files'));
    const onOver = (event: DragEvent) => {
      if (!taken(event) || !event.dataTransfer) return;
      event.preventDefault();
      if (latest.current.refuses) {
        event.dataTransfer.dropEffect = 'none';
        return;
      }
      event.dataTransfer.dropEffect = 'copy';
      const list = latest.current.listRef.current;
      if (list) {
        const { top, bottom } = list.getBoundingClientRect();
        list.scrollTop += edgeScroll(event.clientY, top, bottom);
      }
      const itemId = itemAt(event);
      const items = [...event.dataTransfer.items];
      setDragging((now) => {
        if (now && now.itemId === itemId) return now;
        // Its kinds don't change on the way.
        if (now) return { ...now, itemId };
        const kinds = kindsOfDrag(items);
        return { kinds, names: kinds && namesOfDrag(items), itemId };
      });
    };
    const onLeave = (event: DragEvent) => {
      // Out of the panel, not from one part of it to another.
      if (event.relatedTarget === null) setDragging(null);
    };
    const onDrop = (event: DragEvent) => {
      if (!taken(event) || !event.dataTransfer) return;
      event.preventDefault();
      event.stopPropagation();
      setDragging(null);
      if (latest.current.refuses) return;
      const { dataTransfer } = event;
      const files = [...dataTransfer.files];
      latest.current.onDrop(
        classifyDrop({
          files: files.length,
          found: window.launcher.filesHere(files),
          uriList: dataTransfer.getData('text/uri-list'),
          text: dataTransfer.getData('text/plain'),
        }),
        files,
        { itemId: itemAt(event), add: event.altKey },
      );
    };
    const onOwnStart = () => {
      own.current = true;
    };
    const onOwnEnd = () => {
      own.current = false;
      setDragging(null);
    };
    const events = [
      ['dragenter', onOver],
      ['dragover', onOver],
      ['dragleave', onLeave],
      ['drop', onDrop],
    ] as const;
    for (const [name, listener] of events) {
      window.addEventListener(name, listener, true);
    }
    // The pointer moves freely only when nothing is being dragged.
    const onMove = (event: MouseEvent) => {
      setDragging(null);
      // A drag of the panel's own files, which main ran, has no end here.
      if (event.buttons === 0) own.current = false;
    };
    window.addEventListener('mousemove', onMove);
    window.addEventListener('dragstart', onOwnStart);
    window.addEventListener('dragend', onOwnEnd);
    return () => {
      for (const [name, listener] of events) {
        window.removeEventListener(name, listener, true);
      }
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('dragstart', onOwnStart);
      window.removeEventListener('dragend', onOwnEnd);
    };
  }, []);

  const stop = useCallback(() => {
    own.current = false;
    setDragging(null);
  }, []);
  return { dragging, stop };
}

/** The row under the pointer, if it is over one. */
function itemAt(event: DragEvent): string | null {
  const under = document.elementFromPoint(event.clientX, event.clientY);
  return (
    under?.closest<HTMLElement>('[role=option][data-item]')?.dataset.item ??
    null
  );
}
