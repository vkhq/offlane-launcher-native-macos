import { useId } from 'react';

import type { AppIcon } from '../components/icons';
import { badges, type RowArt, type TileName, type Tone } from './rowArt';

/**
 * Each tile's colours: its gradient, and (as the text colour) what is cut
 * out of the picture on it. Whole class names, so Tailwind finds them.
 */
const tiles: Record<TileName, string> = {
  brand: 'bg-linear-to-b from-[#f5674f] to-brand text-brand',
  video: 'bg-linear-to-b from-pink-400 to-pink-600 text-pink-600',
  audio: 'bg-linear-to-b from-amber-400 to-orange-500 text-orange-600',
  images: 'bg-linear-to-b from-emerald-400 to-emerald-600 text-emerald-600',
  pdf: 'bg-linear-to-b from-red-400 to-red-600 text-red-600',
  text: 'bg-linear-to-b from-sky-400 to-blue-600 text-blue-600',
  files: 'bg-linear-to-b from-violet-400 to-violet-600 text-violet-600',
  system: 'bg-linear-to-b from-zinc-400 to-zinc-600 text-zinc-600',
  clipboard: 'bg-linear-to-b from-orange-400 to-orange-600 text-orange-600',
  link: 'bg-linear-to-b from-indigo-400 to-indigo-600 text-indigo-600',
  timer: 'bg-linear-to-b from-amber-400 to-amber-600 text-amber-700',
  folder: 'bg-linear-to-b from-sky-400 to-sky-600 text-sky-600',
  ink: 'bg-linear-to-b from-slate-500 to-slate-700 text-slate-700',
  web: 'bg-linear-to-b from-blue-400 to-blue-600 text-blue-600',
  // The panel's own line colour, so the tile shows on any colour scheme.
  quiet: 'bg-launcher-line text-neutral-600',
  none: 'text-zinc-400',
};

const toneClasses: Record<Exclude<Tone, 'white'>, string> = {
  soft: 'text-white/55',
  cut: '',
  dark: 'text-neutral-900',
  red: 'text-red-500',
  green: 'text-green-600',
  blue: 'text-sky-500',
};

const tileClass = (tile: TileName) =>
  `flex size-launcher-tile shrink-0 items-center justify-center rounded-launcher-tile-css squircle ${tiles[tile]} ${
    // Lit from above, as an app's icon is.
    tile === 'none' ? '' : 'shadow-launcher-tile'
  }`;

/** A row's icon: its picture on its tile. */
export function RowIcon({ art }: { art: RowArt }) {
  const shade = useId();
  return (
    <span className={tileClass(art.tile)}>
      <svg
        aria-hidden
        viewBox="0 0 22 22"
        strokeLinecap="round"
        strokeLinejoin="round"
        className="size-full"
      >
        <linearGradient
          id={shade}
          gradientUnits="userSpaceOnUse"
          x1="0"
          y1="3"
          x2="0"
          y2="19"
        >
          <stop stopColor="#fff" />
          <stop offset="1" stopColor="#dedee3" />
        </linearGradient>
        {art.marks.map(([tone, path, line], place) => {
          const paint = tone === 'white' ? `url(#${shade})` : 'currentColor';
          return (
            <path
              key={place}
              d={path}
              className={tone === 'white' ? undefined : toneClasses[tone]}
              fill={line === undefined ? paint : 'none'}
              stroke={line === undefined ? 'none' : paint}
              strokeWidth={line}
            />
          );
        })}
        {art.badge && (
          <g transform="translate(16.5 16.5)">
            <circle r="4.9" className="fill-neutral-950" />
            <path
              d={badges[art.badge]}
              fill="none"
              stroke="#fff"
              strokeWidth="1.3"
            />
          </g>
        )}
      </svg>
    </span>
  );
}

/** A line icon the person chose, or a tool's that has no picture, on a
 *  tile. */
export function LineIcon({ Icon, tile }: { Icon: AppIcon; tile: TileName }) {
  return (
    <span className={tileClass(tile)}>
      <Icon size={16} strokeWidth={2.4} className="text-launcher-ink" />
    </span>
  );
}
