import type { ReactNode } from 'react';

import {
  QUICKLINK_ICONS,
  type QuicklinkIcon,
} from '../../../../shared/launcher/quicklinkIcons';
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

/** A field's box; its border is red with something wrong. */
export const boxClass = (invalid: boolean) =>
  `rounded-[11px] border bg-white/[0.04] ${
    invalid
      ? 'border-red-400'
      : 'border-launcher-line focus-within:border-white/50 focus-within:ring-1 focus-within:ring-white/40'
  }`;

export const inputClass =
  'bg-transparent text-[13px] text-white caret-white outline-none placeholder:text-launcher-faint';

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
    <span className="flex size-4.5 shrink-0 items-center justify-center rounded-[5px] bg-indigo-500">
      <Icon size={12} className="text-white" />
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
      className="flex size-7 items-center justify-center rounded-md text-launcher-soft hover:bg-launcher-active hover:text-white"
    >
      {children}
    </button>
  );
}
