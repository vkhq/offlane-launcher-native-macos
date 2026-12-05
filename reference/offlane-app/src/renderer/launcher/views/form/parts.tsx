import type { ReactNode } from 'react';

import {
  QUICKLINK_ICONS,
  type QuicklinkIcon,
} from 'offlane-core/shared/launcher/quicklinkIcons';
import {
  type AppIcon,
  ArrowDownToLine,
  Calendar,
  Camera,
  Clock,
  File,
  Film,
  Folder,
  Gauge,
  Globe,
  Hash,
  House,
  Image,
  Languages,
  LayoutGrid,
  Link2,
  Lock,
  MapPin,
  MessageSquareText,
  Mic,
  Music,
  Play,
  Search,
  Sparkles,
  Tag,
} from '../../../components/icons';

/** A field's box; its border is red with something wrong. It has the focus
 *  ring either way, so the field with the keys can always be seen. */
export const boxClass = (invalid: boolean) =>
  `rounded-launcher-field-css squircle border bg-launcher-field ${
    invalid
      ? 'border-launcher-error focus-within:ring-1 focus-within:ring-launcher-focus'
      : 'border-launcher-line focus-within:border-launcher-focus-edge focus-within:ring-1 focus-within:ring-launcher-focus'
  }`;

export const inputClass =
  'bg-transparent text-launcher-body text-launcher-ink caret-launcher-ink outline-none placeholder:text-launcher-faint';

/** How each icon a quicklink can have is drawn. */
export const quicklinkIcons: Record<QuicklinkIcon, AppIcon> = {
  link: Link2,
  globe: Globe,
  folder: Folder,
  file: File,
  search: Search,
  house: House,
  play: Play,
  film: Film,
  music: Music,
  image: Image,
  camera: Camera,
  mic: Mic,
  message: MessageSquareText,
  languages: Languages,
  'map-pin': MapPin,
  calendar: Calendar,
  clock: Clock,
  tag: Tag,
  hash: Hash,
  lock: Lock,
  download: ArrowDownToLine,
  gauge: Gauge,
  grid: LayoutGrid,
  sparkles: Sparkles,
};

/** One of them on its tile, as in a row. */
export function IconTile({ icon }: { icon: string }) {
  const known = QUICKLINK_ICONS.find(({ id }) => id === icon)?.id ?? 'link';
  const Icon = quicklinkIcons[known];
  return (
    <span className="flex size-launcher-icon-tile shrink-0 items-center justify-center rounded-launcher-icon-tile-css squircle bg-launcher-icon-tile">
      <Icon size={12} className="text-launcher-ink" />
    </span>
  );
}

/** An app's icon, or the space for one until it comes. */
export function AppPicture({ url, plain }: { url?: string; plain?: boolean }) {
  return (
    <span className="flex size-4.5 shrink-0 items-center justify-center">
      {url ? (
        <img src={url} alt="" draggable={false} className="size-full" />
      ) : (
        plain && <LayoutGrid size={14} className="text-launcher-soft" />
      )}
    </span>
  );
}

/** A small button inside a field's box. */
export function BoxButton({
  label,
  onClick,
  children,
}: {
  label: string;
  onClick: (button: HTMLButtonElement) => void;
  children: ReactNode;
}) {
  return (
    <button
      type="button"
      tabIndex={-1}
      aria-label={label}
      title={label}
      // The field keeps its place for what is put in.
      onMouseDown={(event) => event.preventDefault()}
      onClick={(event) => onClick(event.currentTarget)}
      className="flex size-launcher-field-button items-center justify-center rounded-launcher-button-css squircle text-launcher-soft hover:bg-launcher-active hover:text-launcher-ink"
    >
      {children}
    </button>
  );
}
