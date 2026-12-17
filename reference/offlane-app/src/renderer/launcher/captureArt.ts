// The pictures of the launcher’s rows for recording the screen. Data alone,
// kept apart from rowArt.ts, whose table takes them.
import type { CommandId } from 'offlane-core/shared/launcher/commands';
import type { Mark, RowArt } from './rowArt';

const circle = (cx: number, cy: number, r: number) =>
  `M${cx - r} ${cy}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0Z`;

const rect = (x: number, y: number, w: number, h: number, r: number) =>
  `M${x + r} ${y}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}` +
  `a${r} ${r} 0 0 1 ${-r} ${r}h${2 * r - w}a${r} ${r} 0 0 1 ${-r} ${-r}` +
  `v${2 * r - h}a${r} ${r} 0 0 1 ${r} ${-r}Z`;

/** The corners of what is picked on the screen. */
const corners: Mark = [
  'white',
  'M3.5 7V5A1.5 1.5 0 0 1 5 3.5h2M15 3.5h2A1.5 1.5 0 0 1 18.5 5v2M18.5 15v2a1.5 1.5 0 0 1-1.5 1.5h-2M7 18.5H5A1.5 1.5 0 0 1 3.5 17v-2',
  1.8,
];

/** A window of an app's, its title bar cut across it. */
const appWindow: readonly Mark[] = [
  ['white', rect(3, 4.5, 16, 13, 2.75)],
  ['cut', 'M3.5 8.25h15', 1.3],
];

/** A display on its stand. */
const display: readonly Mark[] = [
  ['white', rect(3, 4, 16, 11, 2.25)],
  ['white', 'M11 15v3M7.75 18.25h6.5', 1.7],
];

/** What is being recorded, marked as recording: a dot in a ring. */
const recordDot = (cx: number, cy: number, r: number): Mark[] => [
  ['cut', circle(cx, cy, r)],
  ['white', circle(cx, cy, r * 0.5)],
];

/** Recording on its own: a ring with the dot in it. */
const recording: readonly Mark[] = [
  ['white', circle(11, 11, 7)],
  ['cut', circle(11, 11, 3.25)],
];

/** Each command's, by its id. */
export const captureArt = {
  'command:record-area': {
    tile: 'video',
    marks: [
      corners,
      ['white', circle(11, 11, 4.25)],
      ...recordDot(11, 11, 2.5),
    ],
  },
  'command:record-window': {
    tile: 'video',
    marks: [...appWindow, ...recordDot(11, 12.75, 2.5)],
  },
  'command:record-screen': {
    tile: 'video',
    marks: [...display, ...recordDot(11, 9.5, 2.5)],
  },
  'command:pause-recording': {
    tile: 'video',
    marks: recording,
    badge: 'pause',
  },
  'command:stop-recording': {
    tile: 'video',
    marks: [
      ['white', circle(11, 11, 7)],
      ['cut', rect(8.25, 8.25, 5.5, 5.5, 1.1)],
    ],
  },
} satisfies Partial<Record<CommandId, RowArt>>;

/** The list of captures kept: its command, a recording's row (which has
 *  no picture of its own), and the row that deletes every capture. */
export const keptArt = {
  list: { tile: 'images', marks: [corners], badge: 'list' },
  recording: { tile: 'video', marks: recording },
  deleteAll: { tile: 'images', marks: [corners], badge: 'cross' },
} satisfies Record<string, RowArt>;
