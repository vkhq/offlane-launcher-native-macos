import type { PreparingRow as Row } from '../../shared/launcher/preparing';
import { LoaderCircle } from '../components/icons';

/**
 * "Preparing Offlane…" with how many files are listed so far, first in the
 * main results while the file index looks: drawn as a row is, with the
 * launcher's spinner where a row's picture goes, but outside the list of
 * rows, so it is never chosen and the keys pass over it. VoiceOver is told
 * it as a status, and again as its count changes.
 */
export function PreparingRow({ row }: { row: Row }) {
  return (
    <div className="px-2 pt-1">
      <div
        role="status"
        className="flex h-launcher-row items-center gap-3 px-2 text-launcher-body font-medium"
      >
        <span className="flex size-launcher-tile shrink-0 items-center justify-center">
          <LoaderCircle
            size={18}
            className="animate-spin text-launcher-soft motion-reduce:animate-none"
          />
        </span>
        <span className="shrink-0 text-launcher-ink">{row.title}</span>
        <span className="min-w-0 truncate text-launcher-soft">{row.line}</span>
      </div>
    </div>
  );
}
