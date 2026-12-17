// The pictures of the launcher's rows: a solid white shape on a coloured
// tile, with details cut out of it in the tile's own colour. Data alone, so
// the unit tests load it.
import type { FileKind } from 'offlane-core/shared/fileKinds';
import type { CommandId } from 'offlane-core/shared/launcher/commands';
import type { HeldFileAction } from 'offlane-core/shared/launcher/held';
import {
  layoutOf,
  WINDOW_COMMANDS,
  type WindowCommandId,
} from 'offlane-core/shared/windows/commands';
import { layoutFrame } from 'offlane-core/shared/windows/layout';
import { phraseRowOf } from 'offlane-core/shared/launcher/systemPhrases';
import { captureArt } from './captureArt';

/** white (shaded), soft (see-through white), cut (the tile's colour), dark,
 *  and three for what a colour says. */
export type Tone = 'white' | 'soft' | 'cut' | 'dark' | 'red' | 'green' | 'blue';

/** One shape on the 22-unit grid: filled, or a line of this width. */
export type Mark = readonly [tone: Tone, path: string, line?: number];

export type TileName =
  | 'brand'
  | 'video'
  | 'audio'
  | 'images'
  | 'pdf'
  | 'text'
  | 'files'
  | 'system'
  | 'clipboard'
  | 'link'
  | 'timer'
  | 'folder'
  | 'ink'
  | 'web'
  | 'quiet'
  /** No tile: the picture is the whole icon. */
  | 'none';

/** A small black disc at the bottom right, with what it does on it. */
export type Badge = keyof typeof badges;

export interface RowArt {
  tile: TileName;
  marks: readonly Mark[];
  badge?: Badge;
}

const circle = (cx: number, cy: number, r: number) =>
  `M${cx - r} ${cy}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0Z`;

const rect = (x: number, y: number, w: number, h: number, r: number) =>
  `M${x + r} ${y}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}` +
  `a${r} ${r} 0 0 1 ${-r} ${r}h${2 * r - w}a${r} ${r} 0 0 1 ${-r} ${-r}` +
  `v${2 * r - h}a${r} ${r} 0 0 1 ${r} ${-r}Z`;

/** A page with a folded corner, its top left at x, y. */
const pageAt = (x: number, y: number, w: number, h: number) =>
  `M${x + 2} ${y}h${w - 6}l4 4v${h - 6}a2 2 0 0 1-2 2h${4 - w}a2 2 0 0 1-2-2v${4 - h}a2 2 0 0 1 2-2Z`;

/** What each badge has on it, in lines, on an 8-unit grid about 0, 0. */
export const badges = {
  plus: 'M0-2.1v4.2M-2.1 0h4.2',
  minus: 'M-2.1 0h4.2',
  cross: 'M-1.6-1.6l3.2 3.2m0-3.2l-3.2 3.2',
  down: 'M0-2.2v4.2M-1.8.3 0 2.1 1.8.3',
  out: 'M-1.7 1.7 1.6-1.6M-1-1.8h2.8v2.8',
  search: 'M1.9 1.9.9.9M1.2-.5a1.7 1.7 0 1 1-3.4 0a1.7 1.7 0 1 1 3.4 0Z',
  play: 'M-.9-1.6v3.2L1.6 0Z',
  pause: 'M-1.1-1.7v3.4M1.1-1.7v3.4',
  clock: 'M0-1.9V.2h1.5',
  list: 'M-2-1.6h4M-2 0h4M-2 1.6h4',
  pencil: 'M-1.9 1.9l.4-1.5L1-2.1 2.1-1-.4 1.5Z',
  swap: 'M-2.1-1.1h4L.7-2.3M2.1 1.1h-4L-.7 2.3',
  cycle:
    'M2-.7A2.1 2.1 0 0 0-1.9-.8M-2 .7A2.1 2.1 0 0 0 1.9.8M2-2.2v1.5H.6M-2 2.2V.7h1.4',
} as const;

// Shapes several share.

const gear = (() => {
  let spokes = '';
  for (let step = 0; step < 8; step += 1) {
    const angle = (step * Math.PI) / 4;
    const at = (r: number) =>
      `${(11 + r * Math.cos(angle)).toFixed(2)} ${(11 + r * Math.sin(angle)).toFixed(2)}`;
    spokes += `M${at(4)}L${at(6.6)}`;
  }
  return [
    ['white', spokes, 2.3],
    ['white', circle(11, 11, 5.1)],
    ['cut', circle(11, 11, 2.2)],
  ] as const satisfies Mark[];
})();

const speaker =
  'M3.75 9.25A1.25 1.25 0 0 1 5 8h2.1l3.4-3a.8.8 0 0 1 1.35.6v10.8a.8.8 0 0 1-1.35.6l-3.4-3H5a1.25 1.25 0 0 1-1.25-1.25Z';

const waves = 'M14.25 8.5a3.75 3.75 0 0 1 0 5M16.5 6.25a7 7 0 0 1 0 9.5';

const folderMarks: readonly Mark[] = [
  ['soft', 'M3.5 6.5a2 2 0 0 1 2-2h3l2 2h6a2 2 0 0 1 2 2v5h-15Z'],
  ['white', rect(3.5, 8.5, 15, 9, 2)],
];

// The Offlane folder: a folder with Offlane's own mark cut out of its front,
// drawn small from Open Offlane's.
const offlaneFolderMarks: readonly Mark[] = [
  ...folderMarks,
  ['cut', 'M12.12 11.2h-1.84a2.04 2.04 0 1 0 2.06 2', 1.1],
  ['cut', circle(13.3, 11.2, 0.5)],
];

// A folder with a small gear cut out of its front, for its settings.
const folderSettingsMarks: readonly Mark[] = (() => {
  let spokes = '';
  for (let step = 0; step < 8; step += 1) {
    const angle = (step * Math.PI) / 4;
    const at = (r: number) =>
      `${(11 + r * Math.cos(angle)).toFixed(2)} ${(13 + r * Math.sin(angle)).toFixed(2)}`;
    spokes += `M${at(1.9)}L${at(3.1)}`;
  }
  return [
    ...folderMarks,
    ['cut', spokes, 1.1],
    ['cut', circle(11, 13, 2.2)],
    ['white', circle(11, 13, 0.9)],
  ];
})();

const clockMarks: readonly Mark[] = [
  ['white', circle(11, 11, 7)],
  ['cut', 'M11 7v4.25l2.75 1.75', 1.6],
];

const stopwatch: readonly Mark[] = [
  ['white', circle(11, 12, 6.5)],
  ['white', 'M9.25 3.5h3.5M16 6.25l1 1', 1.8],
  ['cut', 'M11 8.5V12l2 1.5', 1.6],
];

const linkMarks: readonly Mark[] = [
  [
    'white',
    'M9.25 12.75a3.4 3.4 0 0 0 4.8 0l2.4-2.4a3.4 3.4 0 0 0-4.8-4.8l-.9.9M12.75 9.25a3.4 3.4 0 0 0-4.8 0l-2.4 2.4a3.4 3.4 0 0 0 4.8 4.8l.9-.9',
    2.1,
  ],
];

const sheet: readonly Mark[] = [
  ['white', rect(4.25, 4.25, 13.5, 13.5, 2.5)],
  ['cut', 'M7 8h2.5M12 8h3M7 11h5M7 14h3', 1.5],
];

const clipboard: readonly Mark[] = [
  ['white', rect(5, 4.5, 12, 14, 2.25)],
  ['cut', rect(8, 3, 6, 3.25, 1.2)],
  ['cut', 'M8 9.5h6M8 12.25h6M8 15h3.5', 1.4],
];

const calculator: readonly Mark[] = [
  ['white', rect(5, 3.5, 12, 15, 2.5)],
  ['cut', rect(7, 5.5, 8, 3, 0.9)],
  [
    'cut',
    'M8 11.5h.01M11 11.5h.01M14 11.5h.01M8 15h.01M11 15h.01M14 15h.01',
    1.9,
  ],
];

const moon = 'M17.25 13.1A6.9 6.9 0 1 1 9.6 4.2a5.6 5.6 0 0 0 7.65 8.9Z';

const bin: readonly Mark[] = [
  [
    'white',
    'M5.75 8h10.5l-.75 8.4a2.1 2.1 0 0 1-2.1 1.9H8.6a2.1 2.1 0 0 1-2.1-1.9Z',
  ],
  ['white', 'M4.75 5.9h12.5M9.25 4h3.5', 1.8],
  ['cut', 'M9.5 10.75v4.5M12.5 10.75v4.5', 1.4],
];

const padlock = (shackle: string): readonly Mark[] => [
  ['white', shackle, 2],
  ['white', rect(4.75, 9.5, 12.5, 9, 2.4)],
  ['cut', 'M11 12.9v2.2', 1.9],
];

const eye: readonly Mark[] = [
  [
    'white',
    'M2.75 11S5.75 5.5 11 5.5 19.25 11 19.25 11 16.25 16.5 11 16.5 2.75 11 2.75 11Z',
  ],
  ['cut', circle(11, 11, 3.1)],
  ['white', circle(12, 10, 1)],
];

const screen = rect(3, 5, 16, 12, 2.5);

/** A window of an app's, with what is done to it cut or drawn on it. */
const appWindow = rect(3, 4.5, 16, 13, 2.75);

/** A small crescent, for what is drawn on a screen. */
const smallMoon =
  'M14.13 12.05A3.45 3.45 0 1 1 10.3 7.6a2.8 2.8 0 0 0 3.83 4.45Z';

/** A cup of something hot, for keeping the Mac awake. */
const cup: readonly Mark[] = [
  ['white', 'M5 8.5h10v4.5a4 4 0 0 1-4 4H9a4 4 0 0 1-4-4Z'],
  ['white', 'M15 9.75h1a2 2 0 0 1 0 4h-1', 1.7],
  ['white', 'M8 3.5V6M12 3.5V6', 1.6],
];

/** A screen with a line of readings on it: what the Mac is doing. */
const readings: readonly Mark[] = [
  ['white', screen],
  ['cut', 'M6 13.5l2.75-3.25 2.5 2 4.75-5', 1.6],
];

/** A gauge with its needle: how fast the connection is. */
const speedGauge: readonly Mark[] = [
  ['white', 'M4.25 15.5a6.75 6.75 0 1 1 13.5 0', 2.2],
  ['white', 'M11 15.5l3.5-4.25', 2],
  ['white', circle(11, 15.5, 1.7)],
];

/** A disk drive, with its light. */
const drive: readonly Mark[] = [
  ['white', rect(3.5, 6.5, 15, 9, 2.5)],
  ['cut', 'M6.75 11h.01', 2.2],
  ['cut', 'M10.25 11h5', 1.5],
];

/** A plug: a server listening on a port. */
const plug: readonly Mark[] = [
  ['white', 'M8.25 3.5v4M13.75 3.5v4M11 15.5v3.25', 2],
  ['white', 'M5.75 7.5h10.5v2.75a5.25 5.25 0 0 1-10.5 0Z'],
];

const slash: Mark = ['dark', 'M4.5 4.5l13 13', 2];
const playCut: Mark = ['cut', 'M9.5 8.6v4.8L13.4 11Z', 1.3];

const picture = (x: number, y: number, w: number, h: number): Mark[] => [
  ['white', rect(x, y, w, h, 2.5)],
  ['cut', circle(x + w * 0.3, y + h * 0.32, 1.4)],
  [
    'cut',
    `M${x + 1.75} ${y + h - 2} ${x + w * 0.36} ${y + h * 0.58}l${w * 0.14} ${h * 0.14}L${x + w * 0.67} ${y + h * 0.46} ${x + w - 1.75} ${y + h * 0.78}V${y + h - 2}Z`,
  ],
];

const note: readonly Mark[] = [
  ['white', circle(7.4, 15.4, 2.6) + circle(14.9, 13.9, 2.6)],
  ['white', 'M9.1 15.4V6.1l7.5-1.6v9.4', 1.8],
  ['white', 'M9.1 5.6l7.5-1.6v2.6L9.1 8.2Z'],
];

const mic: readonly Mark[] = [
  ['white', rect(8, 3, 6, 10, 3)],
  ['white', 'M5 10.5a6 6 0 0 0 12 0M11 16.5V19', 1.8],
];

const page = pageAt(5, 3, 12, 16);
const pageFold: Mark = ['cut', 'M13 3.4V6a1 1 0 0 0 1 1h2.6', 1.2];
const pageMarks: readonly Mark[] = [['white', page], pageFold];

/** A page with its words on it, for what is found inside files. */
const wordsMarks: readonly Mark[] = [
  ...pageMarks,
  ['cut', 'M8 10.5h6M8 13.5h4', 1.4],
];

/** A tag, for the details a file keeps about itself. */
const tagMarks: readonly Mark[] = [
  [
    'white',
    'M4 5.75A1.75 1.75 0 0 1 5.75 4h5a2 2 0 0 1 1.4.6l5.5 5.5a1.75 1.75 0 0 1 0 2.5l-5.05 5.05a1.75 1.75 0 0 1-2.5 0l-5.5-5.5a2 2 0 0 1-.6-1.4Z',
  ],
  ['cut', circle(8, 8, 1.5)],
];

const arrowsIn = 'M12.6 9.4l3.4-3.4M12.4 6.6v3h3M9.4 12.6 6 16M9.6 15.4v-3h-3';
const arrowsOut =
  'M12.3 9.7 15.6 6.4M12.9 6.3h2.8v2.8M9.7 12.3 6.4 15.6M9.1 15.7H6.3v-2.8';
const cycle =
  'M16.9 9.2A6.2 6.2 0 0 0 5.4 8.6M5.1 12.8a6.2 6.2 0 0 0 11.5.6M5.1 5.1v3.5h3.5M16.9 16.9v-3.5h-3.5';
const turn = 'M16.4 7.7A6.3 6.3 0 1 0 17.3 11M16.8 4.2v3.6h-3.6';

const spark = (cx: number, cy: number, r: number) => {
  const k = r * 0.22;
  return (
    `M${cx} ${cy - r}Q${cx + k} ${cy - k} ${cx + r} ${cy}Q${cx + k} ${cy + k} ${cx} ${cy + r}` +
    `Q${cx - k} ${cy + k} ${cx - r} ${cy}Q${cx - k} ${cy - k} ${cx} ${cy - r}Z`
  );
};

const bars = 'M4.5 9.5v3M7.75 6.5v9M11 4.5v13M14.25 7.5v7M17.5 9.5v3';

const globe: readonly Mark[] = [
  ['white', circle(11, 11, 7.25)],
  ['cut', 'M4 11h14M11 4c-3.9 4-3.9 10 0 14M11 4c3.9 4 3.9 10 0 14', 1.3],
];

const lens: readonly Mark[] = [
  ['white', 'M13.4 13.4l4.1 4.1', 2.6],
  ['white', circle(9.6, 9.6, 4.9), 2.2],
];

const pin: readonly Mark[] = [
  [
    'white',
    'M7.25 3.5h7.5a.9.9 0 0 1 .4 1.7l-1.15.6v3.1l2.2 2.3a1.1 1.1 0 0 1-.8 1.85H6.6a1.1 1.1 0 0 1-.8-1.85L8 8.9V5.8l-1.15-.6a.9.9 0 0 1 .4-1.7Z',
  ],
  ['white', 'M11 13v5.5', 1.8],
];

const info: readonly Mark[] = [
  ['white', circle(11, 11, 7.25)],
  ['cut', 'M11 10.5v4', 1.9],
  ['cut', 'M11 7.4h.01', 2.1],
];

const copies: readonly Mark[] = [
  ['soft', rect(7.5, 3.5, 11, 11, 2.5)],
  ['white', rect(3.5, 7.5, 11, 11, 2.5)],
];

const terminal: readonly Mark[] = [
  ['white', rect(3, 4.5, 16, 13, 2.75)],
  ['cut', 'M6.5 8.25 9 10.75l-2.5 2.5M11 13.75h4', 1.6],
];

/** One page of words over another in another language. */
const translateMarks: readonly Mark[] = [
  ['white', rect(3, 3, 11, 11, 2.5)],
  ['cut', 'M6 11l2.5-6L11 11M6.8 9.2h3.4', 1.4],
  ['dark', rect(9.5, 9.5, 9.5, 9.5, 2.5)],
  [
    'white',
    'M11.75 12.4h5M14.25 11.2v1.2M16 12.4c-.5 2-1.9 3.4-4 4.3M12.6 13.9c.8 1.4 2 2.3 3.9 2.9',
    1.1,
  ],
];

/** A box with its lid on: what is packed away, with `cut` on its front. */
const box = (cut: string): readonly Mark[] => [
  ['white', rect(3, 4, 16, 4.25, 1.5)],
  ['white', 'M4.5 9.5h13v6.75a2 2 0 0 1-2 2h-9a2 2 0 0 1-2-2Z'],
  ['cut', cut, 1.5],
];

/** A box kept as a backup: a handle on its front. */
const backupBox = box('M9 12.5h4');

/** A smiling face, for the characters there are to paste. */
const smiley: readonly Mark[] = [
  ['white', circle(11, 11, 7.25)],
  ['cut', 'M8.6 9.25h.01M13.4 9.25h.01', 2.1],
  ['cut', 'M8 12.75a3.6 3.6 0 0 0 6 0', 1.6],
];

/** A picture inside the corners of what was taken of the screen. */
/** The corners of what is taken, as a capture's picker draws them. */
const captureCorners: Mark = [
  'white',
  'M3.5 7V5A1.5 1.5 0 0 1 5 3.5h2M15 3.5h2A1.5 1.5 0 0 1 18.5 5v2M18.5 15v2a1.5 1.5 0 0 1-1.5 1.5h-2M7 18.5H5A1.5 1.5 0 0 1 3.5 17v-2',
  1.8,
];

const captureMarks: readonly Mark[] = [
  captureCorners,
  ...picture(6.25, 6.75, 9.5, 8.5),
];

/** A window inside the corners of what is taken. */
const captureWindowMarks: readonly Mark[] = [
  captureCorners,
  ['white', rect(6.5, 7, 9, 8, 1.5)],
  ['cut', 'M6.5 9.25h9', 1.2],
];

/** A display, seen faintly, with where a window goes on it in white. */
const onScreen = (place: string): readonly Mark[] => [
  ['soft', screen],
  ['white', place],
];

/** The part of the screen picture windows are laid out in, and the size of
 *  the display the layouts are worked out on, in points. */
const AREA = { x: 4, y: 6, width: 14, height: 10 };
const DISPLAY = { x: 0, y: 0, width: 1300, height: 900 };

/** A window in the middle of the display, as most windows start. */
const MIDDLE = { x: 350, y: 250, width: 600, height: 400 };

/** A window's frame on the display, drawn in the screen picture. */
const placed = (frame: typeof DISPLAY) => {
  const x = AREA.x + (frame.x / DISPLAY.width) * AREA.width;
  const y = AREA.y + (frame.y / DISPLAY.height) * AREA.height;
  const w = (frame.width / DISPLAY.width) * AREA.width;
  const h = (frame.height / DISPLAY.height) * AREA.height;
  const round = (n: number) => Math.round(n * 100) / 100;
  return rect(
    round(x),
    round(y),
    round(w),
    round(h),
    round(Math.min(1.2, w / 2, h / 2)),
  );
};

/** Two displays side by side, the one a window goes to in white, and an
 *  arrow under them that way. */
const twoScreens = (toRight: boolean): readonly Mark[] => [
  ['soft', toRight ? rect(2, 5, 8.5, 7, 1.8) : rect(11.5, 5, 8.5, 7, 1.8)],
  ['white', toRight ? rect(11.5, 5, 8.5, 7, 1.8) : rect(2, 5, 8.5, 7, 1.8)],
  [
    'white',
    toRight
      ? 'M7 16h8M12.75 13.75 15 16l-2.25 2.25'
      : 'M15 16H7M9.25 13.75 7 16l2.25 2.25',
    1.8,
  ],
];

/**
 * Each Window Layouts command's: where it puts a window, worked out by the
 * same sums that move one, so a picture never says other than the command
 * does. Those that go by the window as it is start from one in the middle;
 * those that make it smaller or larger say so on a badge; those that move
 * it to another display show two.
 */
const windowCommandArt = Object.fromEntries(
  WINDOW_COMMANDS.map(({ id }): [WindowCommandId, RowArt] => {
    const layout = layoutOf(id);
    const done = layoutFrame(layout, { frame: MIDDLE, resizable: true }, [
      { id: 1, frame: DISPLAY, visible: DISPLAY },
    ]);
    if (!('frame' in done)) {
      return [
        id,
        { tile: 'system', marks: twoScreens(layout === 'next-display') },
      ];
    }
    const badge =
      layout === 'smaller' ? 'minus' : layout === 'larger' ? 'plus' : undefined;
    return [
      id,
      {
        tile: 'system',
        marks: onScreen(placed(done.frame)),
        ...(badge && { badge }),
      },
    ];
  }),
) as Record<WindowCommandId, RowArt>;

/** A window in the middle of its display. */
const middleWindow = onScreen(placed(MIDDLE));

/** A menu bar with a menu open under it, its items cut out. */
const menuMarks: readonly Mark[] = [
  ['white', rect(3, 3.5, 16, 3, 1.2)],
  ['white', rect(6, 7.75, 11, 10.75, 2)],
  ['cut', 'M8.5 10.75h6M8.5 13.25h6M8.5 15.75h3.5', 1.4],
];

/** One window behind another, for the windows that are open. */
const windowsMarks: readonly Mark[] = [
  ['soft', rect(7, 3.5, 12, 10, 2.25)],
  ['white', rect(3, 8, 12, 10, 2.25)],
  ['cut', 'M3 11h12', 1.3],
];

/** Two displays beside each other, as they are arranged. */
const displaysMarks: readonly Mark[] = [
  ['white', rect(2, 5.5, 9, 7, 1.8) + rect(12.5, 4, 7.5, 6, 1.6)],
  ['white', 'M5 16h3M6.5 12.5V16M14.75 14h3M16.25 10v4', 1.6],
];

/** A dropper that takes a colour from the screen. */
const dropper: readonly Mark[] = [
  [
    'white',
    'M14.6 3.9a2.3 2.3 0 0 1 3.25 3.25l-1.9 1.9 1.1 1.1-1.6 1.6-5.25-5.25 1.6-1.6 1.1 1.1Z',
  ],
  ['white', 'M11.4 8.6 5.5 14.5l-.9 2.9 2.9-.9 5.9-5.9', 1.7],
];

/** A notification over another, for those on screen. */
const notesMarks: readonly Mark[] = [
  ['soft', rect(5, 4, 12, 5, 2)],
  ['white', rect(3, 7.5, 16, 9, 2.5)],
  ['cut', circle(7, 12, 1.6)],
  ['cut', 'M10.25 10.75h5.5M10.25 13.25h3.5', 1.4],
];

/** A browser's window with its tab, for the page open in it. */
const tabMarks: readonly Mark[] = [
  [
    'white',
    'M3 7.25A2.25 2.25 0 0 1 5.25 5h4.3a1.5 1.5 0 0 1 1.3.75l.7 1.25h5.2A2.25 2.25 0 0 1 19 9.25v6.5A2.25 2.25 0 0 1 16.75 18H5.25A2.25 2.25 0 0 1 3 15.75Z',
  ],
  ['cut', 'M6.5 11h9M6.5 14h6', 1.4],
];

/** A target, for what a work session is aimed at. */
const targetMarks: readonly Mark[] = [
  ['white', circle(11, 11, 7.5)],
  ['cut', circle(11, 11, 4.25), 1.6],
  ['cut', circle(11, 11, 1.5)],
];

/** A display with the sun on it, for how bright it is. */
const brightnessMarks: readonly Mark[] = (() => {
  let rays = '';
  for (let step = 0; step < 8; step += 1) {
    const angle = (step * Math.PI) / 4;
    const at = (r: number) =>
      `${(11 + r * Math.cos(angle)).toFixed(2)} ${(11 + r * Math.sin(angle)).toFixed(2)}`;
    rays += `M${at(3.4)}L${at(4.4)}`;
  }
  return [
    ['white', screen],
    ['cut', circle(11, 11, 2)],
    ['cut', rays, 1.3],
  ] as const satisfies Mark[];
})();

/** A list with a dot before each line, for the apps and sites a work
 *  session keeps away. */
const listMarks: readonly Mark[] = [
  ['white', rect(4.25, 4.25, 13.5, 13.5, 2.5)],
  ['cut', 'M7.5 8h.01M7.5 11h.01M7.5 14h.01', 1.9],
  ['cut', 'M10 8h4.75M10 11h4.75M10 14h3', 1.4],
];

/** A writing pad: its sheet, the binding across its top and lines of text. */
const padMarks: readonly Mark[] = [
  ['white', rect(5, 3.5, 12, 15, 2.25)],
  ['cut', 'M5 7h12', 1.3],
  ['cut', 'M8 10.25h6M8 13h6M8 15.75h3.5', 1.4],
];

/** A card of steps joined in order, for a recipe: its tools, run as one. */
const recipeMarks: readonly Mark[] = [
  ['white', rect(4, 3.5, 14, 15, 2.5)],
  ['cut', 'M8 7.5v7', 1.2],
  ['cut', circle(8, 7.5, 1.6) + circle(8, 11, 1.6) + circle(8, 14.5, 1.6)],
  ['cut', 'M11.25 7.5h3.75M11.25 11h3.75M11.25 14.5h2.5', 1.4],
];

/** Two windows put away on a shelf, for the session shelved. */
const shelfMarks: readonly Mark[] = [
  ['white', rect(4, 4.5, 6.5, 9, 1.6) + rect(12, 7, 6, 6.5, 1.6)],
  ['white', 'M3 16.25h16', 2],
  ['soft', 'M5.5 16.25v2.25M16.5 16.25v2.25', 1.6],
];

/** A display with its notch, and the tray that opens under it. */
const edgeTrayMarks: readonly Mark[] = [
  ['soft', screen],
  ['white', 'M9 6.25h4', 1.5],
  ['white', rect(6, 8.5, 10, 6.5, 1.8)],
  ['cut', 'M8.5 11.75h5', 1.4],
];

/** A keyboard with a sparkle over it: wiped clean while it is locked. */
const wipeMarks: readonly Mark[] = [
  ['white', rect(2.5, 8, 17, 10, 2.2)],
  ['cut', 'M5.5 11h.01M8.25 11h.01M11 11h.01M13.75 11h.01M16.5 11h.01', 1.7],
  ['cut', 'M7 14.75h8', 1.6],
  ['white', spark(16.75, 4.25, 2.6)],
];

/** A shield with a tick cut out of it: what macOS has allowed, checked. */
const permissionMarks: readonly Mark[] = [
  [
    'white',
    'M11 3.5l6.25 2.5v4.75c0 4-2.7 6.9-6.25 8.25-3.55-1.35-6.25-4.25-6.25-8.25V6Z',
  ],
  ['cut', 'M8 11.25l2.1 2.1 4-4.1', 1.8],
];

/** A clipboard with numbered lines: copies pasted one after another. */
const inOrderMarks: readonly Mark[] = [
  ['white', rect(5, 4.5, 12, 14, 2.25)],
  ['cut', rect(8, 3, 6, 3.25, 1.2)],
  ['cut', 'M8 9.5h.01M8 12.25h.01M8 15h.01', 1.7],
  ['cut', 'M10.25 9.5h4M10.25 12.25h4M10.25 15h2.75', 1.4],
];

/** An A and an a: text given another shape. */
const reshapeMarks: readonly Mark[] = [
  ['white', 'M3.5 16.5 7.75 5.5 12 16.5M5.1 12.75h5.3', 2],
  ['white', circle(15.6, 13.6, 2.6), 1.9],
  ['white', 'M18.2 10.5v6', 1.9],
];

/** The corners of an area of the screen, with a letter in it. */
const screenTextMarks: readonly Mark[] = [
  [
    'white',
    'M3.5 7V5A1.5 1.5 0 0 1 5 3.5h2M15 3.5h2A1.5 1.5 0 0 1 18.5 5v2M18.5 15v2a1.5 1.5 0 0 1-1.5 1.5h-2M7 18.5H5A1.5 1.5 0 0 1 3.5 17v-2',
    1.8,
  ],
  ['white', 'M7.5 7.75h7M11 7.75v7', 2.2],
];

/** A square with a smaller one cut in it: a QR code's corner. */
const qrCorner = (x: number, y: number): Mark[] => [
  ['white', rect(x, y, 6.5, 6.5, 1.6)],
  ['cut', rect(x + 2, y + 2, 2.5, 2.5, 0.6)],
];

/** A QR code: its three corners and a few squares of its pattern. */
const qrMarks: readonly Mark[] = [
  ...qrCorner(3.5, 3.5),
  ...qrCorner(12, 3.5),
  ...qrCorner(3.5, 12),
  [
    'white',
    rect(12, 12, 2.75, 2.75, 0.6) +
      rect(15.75, 15.75, 2.75, 2.75, 0.6) +
      rect(15.75, 12, 2.75, 2.75, 0.6),
  ],
];

/** A network's waves, for a code that joins one. */
const wifiMarks: readonly Mark[] = [
  [
    'white',
    'M3.75 9.25a10.25 10.25 0 0 1 14.5 0M6.6 12.4a6.2 6.2 0 0 1 8.8 0',
    2,
  ],
  ['white', circle(11, 15.75, 1.75)],
];

/** Lines of text with sound coming from them: text read aloud. */
const readAloudMarks: readonly Mark[] = [
  ['white', 'M3.75 6.5h7.5M3.75 10.5h7.5M3.75 14.5h4.5', 2],
  ['white', 'M14.25 8.5a3.75 3.75 0 0 1 0 5M16.5 6.25a7 7 0 0 1 0 9.5', 1.8],
];

/** A ticked line over two more: things to remember. */
const quickAddMarks: readonly Mark[] = [
  ['white', 'M3.75 6.25 5.5 8l3-3.75', 2],
  ['white', 'M11.5 6.25h6.75M4.25 11.5h14M4.25 16h8', 2],
];

/** A month's page with its two rings and a day marked: an event. */
const calendarMarks: readonly Mark[] = [
  ['white', rect(4, 5, 14, 13, 2.5)],
  ['white', 'M7.75 3.25v3M14.25 3.25v3', 2],
  ['cut', 'M4 9.25h14', 1.5],
  ['cut', rect(11.75, 11.75, 3.5, 3.5, 0.9)],
];

/** The sun coming up over a line: the day ahead. */
const todayMarks: readonly Mark[] = [
  ['white', 'M6.25 14.25a4.75 4.75 0 0 1 9.5 0Z'],
  [
    'white',
    'M3.25 17.5h15.5M11 4.25v2.5M4.9 7.4l1.5 1.5M17.1 7.4l-1.5 1.5',
    1.9,
  ],
];

/** Sheets one behind another: a piece of work's apps, files and links. */
const projectMarks: readonly Mark[] = [
  ['soft', rect(6.5, 3.5, 9, 6, 1.6)],
  ['soft', rect(5, 5.75, 12, 6, 1.8)],
  ['white', rect(3.5, 8.25, 15, 10, 2.25)],
  ['cut', 'M7 12h8M7 14.75h4.5', 1.5],
];

/** A project's own row, and one for a reminder due today. */
export const projectArt: RowArt = { tile: 'files', marks: projectMarks };
export const reminderArt: RowArt = { tile: 'timer', marks: quickAddMarks };

/** Each command's. */
export const commandArt: Record<CommandId, RowArt> = {
  ...captureArt,
  'command:open-offlane': {
    tile: 'brand',
    marks: [
      ['white', 'M14.2 6.05H9.6a5.1 5.1 0 1 0 5.15 5', 1.7],
      ['white', circle(17.15, 6.05, 1.2)],
    ],
  },
  'command:history': { tile: 'system', marks: clockMarks },
  'command:settings': { tile: 'system', marks: gear },
  'command:account': {
    tile: 'system',
    marks: [
      ['white', circle(11, 7.25, 3.5)],
      ['white', 'M4.25 18a6.75 5.25 0 0 1 13.5 0Z'],
    ],
  },
  'command:show-save-folder': {
    tile: 'folder',
    marks: [...folderMarks, ['cut', 'M11 10.25v4.5M9 13l2 2 2-2', 1.5]],
  },
  'command:show-offlane-folder': { tile: 'folder', marks: offlaneFolderMarks },
  'command:offlane-folder-settings': {
    tile: 'folder',
    marks: folderSettingsMarks,
  },
  'command:save-offlane-folder': {
    tile: 'folder',
    marks: offlaneFolderMarks,
    badge: 'down',
  },
  'command:pause-downloads': {
    tile: 'video',
    marks: [
      [
        'white',
        'M11 3.75v8M7.5 8.75l3.5 3.5 3.5-3.5M4.5 15v.5a2 2 0 0 0 2 2h4',
        2.1,
      ],
    ],
    badge: 'pause',
  },
  'command:resume-downloads': {
    tile: 'video',
    marks: [
      [
        'white',
        'M11 3.75v8M7.5 8.75l3.5 3.5 3.5-3.5M4.5 15v.5a2 2 0 0 0 2 2h4',
        2.1,
      ],
    ],
    badge: 'play',
  },
  'command:calc-history': { tile: 'timer', marks: calculator, badge: 'clock' },
  'command:create-quicklink': { tile: 'link', marks: linkMarks, badge: 'plus' },
  'command:edit-quicklinks': {
    tile: 'link',
    marks: linkMarks,
    badge: 'pencil',
  },
  'command:quicklink-library': {
    tile: 'link',
    marks: linkMarks,
    badge: 'search',
  },
  'command:export-quicklinks': { tile: 'link', marks: linkMarks, badge: 'out' },
  'command:import-quicklinks': {
    tile: 'link',
    marks: linkMarks,
    badge: 'down',
  },
  'command:start-timer': { tile: 'timer', marks: stopwatch, badge: 'play' },
  'command:pomodoro': {
    tile: 'pdf',
    marks: [
      [
        'white',
        'M11 6.5c4.2-1.6 7.25 1.2 7.25 5.2 0 4-3 6.8-7.25 6.8s-7.25-2.8-7.25-6.8c0-4 3.05-6.8 7.25-5.2Z',
      ],
      ['white', 'M11 6.2c0-1.4.7-2.4 1.9-2.9', 1.7],
      ['cut', 'M11 9v3.25h2.5', 1.6],
    ],
  },
  'command:timers': { tile: 'timer', marks: stopwatch, badge: 'list' },
  'command:clipboard-history': { tile: 'clipboard', marks: clipboard },
  'command:paste-plain-text': {
    tile: 'clipboard',
    marks: [
      ['white', rect(5, 4.5, 12, 14, 2.25)],
      ['cut', rect(8, 3, 6, 3.25, 1.2)],
      ['cut', 'M8 10h6M11 10v6', 1.5],
    ],
  },
  'command:search-snippets': { tile: 'text', marks: sheet, badge: 'search' },
  'command:create-snippet': { tile: 'text', marks: sheet, badge: 'plus' },
  'command:import-snippets': { tile: 'text', marks: sheet, badge: 'down' },
  'command:export-snippets': { tile: 'text', marks: sheet, badge: 'out' },
  'command:translate': { tile: 'text', marks: translateMarks },
  'command:export-everything': {
    tile: 'system',
    marks: backupBox,
    badge: 'out',
  },
  'command:import-backup': { tile: 'system', marks: backupBox, badge: 'down' },
  'command:restore-backup': {
    tile: 'system',
    marks: backupBox,
    badge: 'cycle',
  },
  'command:automatic-backups': {
    tile: 'system',
    marks: backupBox,
    badge: 'clock',
  },
  'command:new-script': { tile: 'ink', marks: terminal, badge: 'plus' },
  'command:character-finder': { tile: 'text', marks: smiley },
  'command:screenshot-finder': {
    tile: 'images',
    marks: captureMarks,
    badge: 'search',
  },
  'command:clear-out-screenshots': {
    tile: 'images',
    marks: captureMarks,
    badge: 'cross',
  },
  'command:capture-area': { tile: 'images', marks: captureMarks },
  'command:capture-window': { tile: 'images', marks: captureWindowMarks },
  'command:capture-screen': { tile: 'images', marks: [['white', screen]] },
  'command:capture-last-area': {
    tile: 'images',
    marks: captureMarks,
    badge: 'cycle',
  },
  'command:capture-scrolling-area': {
    tile: 'images',
    marks: captureMarks,
    badge: 'down',
  },
  'command:search-file-contents': {
    tile: 'files',
    marks: wordsMarks,
    badge: 'search',
  },
  'command:more-file-contents': {
    tile: 'files',
    marks: wordsMarks,
    badge: 'plus',
  },
  'command:choose-file': { tile: 'folder', marks: folderMarks, badge: 'plus' },
  'command:keep-open': { tile: 'system', marks: pin },
  'command:about-launcher': { tile: 'system', marks: info },
  'command:launcher-settings': { tile: 'system', marks: gear },
  'command:system-sleep': {
    tile: 'system',
    marks: [
      ['white', moon],
      ['white', 'M14 4.25h3.5L14 8h3.5', 1.5],
    ],
  },
  'command:system-lock': {
    tile: 'system',
    marks: padlock('M7.25 10V7.5a3.75 3.75 0 0 1 7.5 0V10'),
  },
  'command:system-empty-trash': { tile: 'system', marks: bin },
  'command:system-eject': {
    tile: 'system',
    marks: [
      [
        'white',
        'M10.1 4.5a1.2 1.2 0 0 1 1.8 0l5 5.9a1.2 1.2 0 0 1-.9 2H6a1.2 1.2 0 0 1-.9-2Z',
      ],
      ['white', 'M5.5 16.4h11', 2.2],
    ],
  },
  'command:system-volume-up': {
    tile: 'system',
    marks: [
      ['white', speaker],
      ['white', waves, 1.8],
    ],
    badge: 'plus',
  },
  'command:system-volume-down': {
    tile: 'system',
    marks: [
      ['white', speaker],
      ['white', 'M14.25 8.5a3.75 3.75 0 0 1 0 5', 1.8],
    ],
    badge: 'minus',
  },
  'command:system-mute': {
    tile: 'system',
    marks: [['white', speaker], ['white', waves, 1.8], slash],
  },
  'command:system-dark-mode': {
    tile: 'system',
    marks: [
      ['white', circle(11, 11, 6.5), 1.9],
      ['white', 'M11 4.5a6.5 6.5 0 0 1 0 13Z'],
    ],
  },
  'command:system-hidden-files': {
    tile: 'system',
    marks: [...eye, slash],
  },
  'command:system-restart': {
    tile: 'system',
    marks: [
      ['white', circle(11, 11, 7.5)],
      ['green', 'M14.6 9.2A4 4 0 1 0 15 11.6M14.9 6.9v2.5h-2.5', 1.7],
    ],
  },
  'command:system-shut-down': {
    tile: 'system',
    marks: [
      ['white', circle(11, 11, 7.5)],
      ['red', 'M11 6.6v4M8.4 8.2a4 4 0 1 0 5.2 0', 1.7],
    ],
  },
  'command:system-log-out': {
    tile: 'system',
    marks: [
      [
        'white',
        'M9.5 4H6.5A2 2 0 0 0 4.5 6v10a2 2 0 0 0 2 2h3M8.75 11h9M14.25 7.5l3.5 3.5-3.5 3.5',
        2.1,
      ],
    ],
  },
  'command:system-quit-all': {
    tile: 'system',
    marks: [
      ['white', appWindow],
      ['red', 'M8.5 8.5l5 5m0-5l-5 5', 1.7],
    ],
  },
  'command:system-quit-all-keep': {
    tile: 'system',
    marks: [
      ['white', appWindow],
      ['cut', 'M7.75 11.25 10 13.5l4.25-4.5', 1.7],
    ],
    badge: 'list',
  },
  'command:system-hide-all': {
    tile: 'system',
    marks: [
      ['soft', appWindow],
      ['white', 'M6.5 14h9', 2.2],
    ],
  },
  'command:system-show-desktop': {
    tile: 'system',
    marks: [
      ['white', screen],
      ['cut', arrowsOut, 1.5],
    ],
  },
  'command:system-screen-saver': {
    tile: 'system',
    marks: [
      ['white', screen],
      ['cut', spark(11, 11, 4)],
    ],
  },
  'command:system-sleep-displays': {
    tile: 'system',
    marks: [
      ['white', screen],
      ['cut', smallMoon],
    ],
  },
  'command:system-desktop-icons': {
    tile: 'system',
    marks: [
      ['white', screen],
      ['cut', 'M7 9h.01M11 9h.01M15 9h.01M7 13h.01M11 13h.01', 2.4],
    ],
  },
  'command:system-wifi': {
    tile: 'system',
    marks: [
      [
        'white',
        'M3.75 9.25a10.5 10.5 0 0 1 14.5 0M6.5 12.25a6.5 6.5 0 0 1 9 0',
        2,
      ],
      ['white', circle(11, 15.6, 1.5)],
    ],
  },
  'command:system-stay-awake': { tile: 'system', marks: cup },
  'command:system-stay-awake-15m': {
    tile: 'system',
    marks: cup,
    badge: 'clock',
  },
  'command:system-stay-awake-1h': {
    tile: 'system',
    marks: cup,
    badge: 'clock',
  },
  'command:system-stay-awake-3h': {
    tile: 'system',
    marks: cup,
    badge: 'clock',
  },
  'command:system-stay-awake-app': {
    tile: 'system',
    marks: cup,
    badge: 'play',
  },
  'command:system-stay-awake-stop': {
    tile: 'system',
    marks: cup,
    badge: 'cross',
  },
  'command:system-activity-board': { tile: 'system', marks: readings },
  'command:system-disk-tidy': { tile: 'system', marks: drive, badge: 'minus' },
  'command:system-speed-test': { tile: 'system', marks: speedGauge },
  'command:system-dnd-on': { tile: 'system', marks: [['white', moon]] },
  'command:system-dnd-off': {
    tile: 'system',
    marks: [['white', moon], slash],
  },
  'command:system-auto-dark': {
    tile: 'system',
    marks: [
      ['white', circle(11, 11, 6.5), 1.9],
      ['white', 'M11 4.5a6.5 6.5 0 0 1 0 13Z'],
    ],
    badge: 'clock',
  },
  'command:create-quicklink-from-tab': {
    tile: 'link',
    marks: tabMarks,
    badge: 'plus',
  },
  'command:save-display-arrangement': {
    tile: 'system',
    marks: displaysMarks,
    badge: 'down',
  },
  'command:forget-display-arrangement': {
    tile: 'system',
    marks: displaysMarks,
    badge: 'cross',
  },
  'command:search-menus': { tile: 'system', marks: menuMarks, badge: 'search' },
  'command:pick-colour': { tile: 'images', marks: dropper },
  'command:recent-colours': {
    tile: 'images',
    marks: [
      ['white', rect(3, 5, 16, 12, 2.5)],
      ['red', circle(7.25, 11, 2.1)],
      ['green', circle(11, 11, 2.1)],
      ['blue', circle(14.75, 11, 2.1)],
    ],
    badge: 'clock',
  },
  'command:idle-app-closer': {
    tile: 'system',
    marks: [
      ['white', appWindow],
      ['cut', smallMoon],
    ],
    badge: 'clock',
  },
  'command:next-output': {
    tile: 'system',
    marks: [
      ['white', speaker],
      ['white', waves, 1.8],
    ],
    badge: 'cycle',
  },
  'command:sound-outputs': {
    tile: 'system',
    marks: [
      ['white', speaker],
      ['white', waves, 1.8],
    ],
    badge: 'list',
  },
  'command:search-recordings': {
    tile: 'audio',
    marks: mic,
    badge: 'search',
  },
  'command:quick-add': { tile: 'timer', marks: quickAddMarks, badge: 'plus' },
  'command:agenda': { tile: 'web', marks: calendarMarks },
  'command:today': { tile: 'timer', marks: todayMarks },
  'command:new-project': { tile: 'files', marks: projectMarks, badge: 'plus' },
  'command:save-as-project': {
    tile: 'files',
    marks: projectMarks,
    badge: 'down',
  },
  'command:close-project': {
    tile: 'files',
    marks: projectMarks,
    badge: 'cross',
  },
  'command:projects': { tile: 'files', marks: projectMarks, badge: 'list' },
  'command:mute-microphones': { tile: 'system', marks: [...mic, slash] },
  'command:unmute-microphones': { tile: 'system', marks: mic },
  'command:search-windows': {
    tile: 'system',
    marks: windowsMarks,
    badge: 'search',
  },
  'command:dismiss-notifications': {
    tile: 'system',
    marks: notesMarks,
    badge: 'cross',
  },
  // Work Sessions: started, looked at, paused for a break and back, ended,
  // a list of what is kept away made, and the sessions kept forgotten.
  'command:start-work-session': {
    tile: 'timer',
    marks: targetMarks,
    badge: 'play',
  },
  'command:work-session': { tile: 'timer', marks: targetMarks },
  'command:work-session-break': {
    tile: 'timer',
    marks: targetMarks,
    badge: 'pause',
  },
  'command:work-session-resume': {
    tile: 'timer',
    marks: targetMarks,
    badge: 'play',
  },
  'command:end-work-session': {
    tile: 'timer',
    marks: targetMarks,
    badge: 'cross',
  },
  'command:new-work-list': { tile: 'timer', marks: listMarks, badge: 'plus' },
  'command:clear-work-history': {
    tile: 'timer',
    marks: clockMarks,
    badge: 'cross',
  },
  // Everything open shelved, looked at, brought back and forgotten.
  'command:shelve-everything': {
    tile: 'system',
    marks: shelfMarks,
    badge: 'down',
  },
  'command:shelf': { tile: 'system', marks: shelfMarks },
  'command:restore-shelf': {
    tile: 'system',
    marks: shelfMarks,
    badge: 'cycle',
  },
  'command:forget-shelf': {
    tile: 'system',
    marks: shelfMarks,
    badge: 'cross',
  },
  // The Top-Edge Tray, and emptied.
  'command:edge-tray': { tile: 'files', marks: edgeTrayMarks },
  'command:clear-edge-tray': {
    tile: 'files',
    marks: edgeTrayMarks,
    badge: 'cross',
  },
  'command:wipe-down-lock': { tile: 'system', marks: wipeMarks },
  // Asking for each permission, and the list of what it found.
  'command:permission-check': { tile: 'system', marks: permissionMarks },
  'command:permission-check-results': {
    tile: 'system',
    marks: permissionMarks,
    badge: 'list',
  },
  // An external display made brighter or dimmer.
  'command:brighter-display': {
    tile: 'system',
    marks: brightnessMarks,
    badge: 'plus',
  },
  'command:dimmer-display': {
    tile: 'system',
    marks: brightnessMarks,
    badge: 'minus',
  },
  ...windowCommandArt,
  'command:window-restore': {
    tile: 'system',
    marks: middleWindow,
    badge: 'cycle',
  },
  'command:window-exact-size': {
    tile: 'system',
    marks: [
      ['soft', screen],
      ['white', 'M5.5 11h11M7.5 9l-2 2 2 2M14.5 9l2 2-2 2', 1.6],
    ],
  },
  'command:window-grid': {
    tile: 'system',
    marks: [
      ['soft', screen],
      ['white', placed({ x: 0, y: 0, width: 650, height: 450 })],
      ['cut', 'M7.5 5v12M11 5v12M14.5 5v12M3 11h16', 0.9],
    ],
  },
  'command:window-save-layout': {
    tile: 'system',
    marks: [
      ['soft', screen],
      [
        'white',
        placed({ x: 0, y: 0, width: 620, height: 900 }) +
          placed({ x: 680, y: 0, width: 620, height: 900 }),
      ],
    ],
    badge: 'down',
  },
  'command:window-new-command': {
    tile: 'system',
    marks: middleWindow,
    badge: 'plus',
  },
  // Copies pasted one after another: the next, collecting them as they are
  // copied, and stopping.
  'command:paste-next-in-order': {
    tile: 'clipboard',
    marks: inOrderMarks,
    badge: 'play',
  },
  'command:collect-copies': {
    tile: 'clipboard',
    marks: inOrderMarks,
    badge: 'plus',
  },
  'command:stop-paste-in-order': {
    tile: 'clipboard',
    marks: inOrderMarks,
    badge: 'cross',
  },
  'command:reshape-text': { tile: 'text', marks: reshapeMarks },
  'command:copy-screen-text': { tile: 'text', marks: screenTextMarks },
  'command:show-qr-code': { tile: 'link', marks: qrMarks },
  'command:wifi-qr-code': { tile: 'link', marks: wifiMarks },
  // Read Aloud, and what is done while it reads.
  'command:read-aloud': { tile: 'audio', marks: readAloudMarks },
  'command:pause-reading': {
    tile: 'audio',
    marks: readAloudMarks,
    badge: 'pause',
  },
  'command:stop-reading': {
    tile: 'audio',
    marks: readAloudMarks,
    badge: 'cross',
  },
  'command:read-faster': {
    tile: 'audio',
    marks: readAloudMarks,
    badge: 'plus',
  },
  'command:read-slower': {
    tile: 'audio',
    marks: readAloudMarks,
    badge: 'minus',
  },
};

/** Each tool's, by its id. */
export const toolArt: Record<string, RowArt> = {
  // Video
  'download-video': {
    tile: 'video',
    marks: [
      [
        'white',
        'M11 3.75v9M7 9.5l4 4 4-4M4.25 14.5v1.25a2 2 0 0 0 2 2h9.5a2 2 0 0 0 2-2V14.5',
        2.2,
      ],
    ],
  },
  'trim-video': {
    tile: 'video',
    marks: [
      ['white', circle(6.5, 6.75, 2.2) + circle(6.5, 15.25, 2.2), 1.9],
      ['white', 'M8.4 8.2 18 15.75M8.4 13.8 18 6.25', 1.9],
    ],
  },
  'convert-video': { tile: 'video', marks: [['white', cycle, 2.1]] },
  // A waveform whose quiet middle is closed up: the sound either side,
  // and two marks pushing it together.
  'cut-silences': {
    tile: 'video',
    marks: [
      ['white', 'M3.75 9.5v3M6.5 6.5v9M15.5 6.5v9M18.25 9.5v3', 1.9],
      ['white', 'M8.6 8.9 10.3 11l-1.7 2.1M13.4 8.9 11.7 11l1.7 2.1', 1.6],
    ],
  },
  // Lines of a transcript, one word in the middle struck out.
  'cut-by-words': {
    tile: 'video',
    marks: [
      ['white', 'M4 6.5h14M4 15.5h9M4 11h3.5M16.5 11h1.5', 1.9],
      ['soft', 'M9.5 11h5', 1.9],
      ['white', 'M9 13.5 15 8.5', 1.4],
    ],
  },
  'merge-videos': {
    tile: 'video',
    marks: [
      ['soft', rect(6.5, 3.75, 12.5, 9.5, 2.25)],
      ['white', rect(3, 7.75, 12.5, 10, 2.25)],
      ['cut', 'M7.9 10.5v4.5l3.6-2.25Z', 1.2],
    ],
  },
  'compress-video': {
    tile: 'video',
    marks: [
      ['white', rect(3.25, 3.25, 15.5, 15.5, 3.25)],
      ['cut', arrowsIn, 1.6],
    ],
  },
  'burn-in-subtitles': {
    tile: 'video',
    marks: [
      ['white', screen],
      ['cut', 'M6 11.25h3M11.75 11.25H16M6 14h6.5M15.25 14H16', 1.5],
    ],
  },
  'change-aspect-ratio': {
    tile: 'video',
    marks: [
      ['soft', rect(3, 6.5, 16, 9, 2.25)],
      ['white', rect(7, 3.25, 8, 15.5, 2.25)],
    ],
  },
  'video-to-gif': {
    tile: 'video',
    marks: [
      ['white', screen],
      [
        'cut',
        'M8.6 9.4a2.1 2.1 0 1 0 .3 2.4V11h-1M11.3 8.75v4.5M13.6 13.25v-4.5h2.4M13.6 11h1.9',
        1.3,
      ],
    ],
  },
  'crop-video': {
    tile: 'video',
    marks: [
      ['white', 'M7 3.5v9.5a2 2 0 0 0 2 2h9.5M3.5 7H13a2 2 0 0 1 2 2v9.5', 2.1],
    ],
  },
  // A pointer, with a ring where it clicked.
  'easier-to-follow': {
    tile: 'video',
    marks: [
      ['soft', rect(3.5, 3.5, 9.5, 9.5, 4.75)],
      [
        'white',
        'M8.6 7.6 18 11.1a.6.6 0 0 1 0 1.1l-3.6 1.5a1 1 0 0 0-.6.6L12.3 18a.6.6 0 0 1-1.1 0L7.6 8.6a.8.8 0 0 1 1-1Z',
      ],
    ],
  },
  'change-speed': {
    tile: 'video',
    marks: [
      [
        'white',
        'M3.25 13.25a7.75 7.75 0 0 1 15.5 0c0 1.2-.28 2.3-.75 3.3a1.3 1.3 0 0 1-1.2.7H5.2a1.3 1.3 0 0 1-1.2-.7 7.6 7.6 0 0 1-.75-3.3Z',
      ],
      ['cut', 'M11 13.5l3.5-4', 1.8],
      ['cut', 'M6.25 12.75h.01M8.1 9.1h.01', 1.6],
    ],
  },
  'mute-video': {
    tile: 'video',
    marks: [
      ['white', speaker],
      ['white', 'M14.5 8.75l4.5 4.5m0-4.5-4.5 4.5', 1.9],
    ],
  },
  'rotate-video': {
    tile: 'video',
    marks: [
      ['white', turn, 2.1],
      ['white', 'M9.6 8.4v5.2l4.1-2.6Z', 0.8],
    ],
  },
  'resize-video': {
    tile: 'video',
    marks: [
      ['white', rect(3.25, 3.25, 15.5, 15.5, 3.25)],
      ['cut', arrowsOut, 1.6],
    ],
  },
  'replace-audio': { tile: 'video', marks: note, badge: 'swap' },
  // Audio
  'extract-audio': { tile: 'audio', marks: [['white', bars, 2]], badge: 'out' },
  'clean-up-audio': {
    tile: 'audio',
    marks: [
      [
        'white',
        spark(9.25, 12, 6.5) + spark(16.5, 5.75, 3) + spark(16.75, 16.25, 2),
      ],
    ],
  },
  'trim-audio': {
    tile: 'audio',
    marks: [
      [
        'white',
        'M5.75 4.5H5a1.5 1.5 0 0 0-1.5 1.5v10A1.5 1.5 0 0 0 5 17.5h.75M16.25 4.5H17A1.5 1.5 0 0 1 18.5 6v10a1.5 1.5 0 0 1-1.5 1.5h-.75',
        1.9,
      ],
      ['white', 'M7.9 9.75v2.5M11 6.75v8.5M14.1 8.75v4.5', 1.9],
    ],
  },
  'convert-audio': { tile: 'audio', marks: note },
  'record-audio': { tile: 'audio', marks: mic },
  // Images
  'convert-images': {
    tile: 'images',
    marks: picture(3.25, 4.25, 15.5, 13.5),
    badge: 'cycle',
  },
  'compress-images': {
    tile: 'images',
    marks: [
      ['white', rect(3.25, 3.25, 15.5, 15.5, 3.25)],
      ['cut', arrowsIn, 1.6],
    ],
  },
  'resize-images': {
    tile: 'images',
    marks: [
      ['white', rect(3.25, 3.25, 15.5, 15.5, 3.25)],
      ['cut', arrowsOut, 1.6],
    ],
  },
  'rotate-images': {
    tile: 'images',
    marks: [
      ['white', turn, 2.1],
      ['white', circle(11, 11, 2)],
    ],
  },
  'remove-background': {
    tile: 'images',
    marks: [
      [
        'soft',
        'M4 7V6a2 2 0 0 1 2-2h1M15 4h1a2 2 0 0 1 2 2v1M18 15v1a2 2 0 0 1-2 2h-1M7 18H6a2 2 0 0 1-2-2v-1',
        1.8,
      ],
      ['white', circle(11, 8.25, 2.9)],
      [
        'white',
        'M11 12.25c3 0 5 1.6 5 3.6 0 .8-.6 1.4-1.4 1.4H7.4c-.8 0-1.4-.6-1.4-1.4 0-2 2-3.6 5-3.6Z',
      ],
    ],
  },
  'remove-metadata': { tile: 'images', marks: tagMarks, badge: 'cross' },
  // A picture with an arrow drawn on it.
  'mark-up-image': {
    tile: 'images',
    marks: [
      ['white', rect(3.25, 3.25, 15.5, 15.5, 3.25)],
      ['cut', 'M7.25 14.75 14.25 7.75M10 7.25h4.75V12', 1.8],
    ],
  },
  // A picture on a wider backdrop round it.
  'add-backdrop': {
    tile: 'images',
    marks: [
      ['soft', rect(2.5, 2.5, 17, 17, 4)],
      ['white', rect(6, 6, 10, 10, 2)],
    ],
  },
  // PDF
  'split-pdf': {
    tile: 'pdf',
    marks: [
      [
        'white',
        'M5.5 4h3.75v14H5.5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2ZM12.75 4h3.75a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-3.75Z',
      ],
      ['soft', 'M11 3.5v2.25M11 8.5v1.75M11 13v1.75M11 17.25v1.25', 1.2],
    ],
  },
  'organize-pdf': {
    tile: 'pdf',
    marks: [
      ['white', rect(4, 3.5, 6.25, 7, 1.6) + rect(11.75, 11.5, 6.25, 7, 1.6)],
      ['soft', rect(11.75, 3.5, 6.25, 7, 1.6) + rect(4, 11.5, 6.25, 7, 1.6)],
    ],
  },
  'extract-pages': { tile: 'pdf', marks: pageMarks, badge: 'out' },
  'sign-pdf': {
    tile: 'pdf',
    marks: [
      [
        'white',
        'M4.25 14.6l.5-2.3a1.6 1.6 0 0 1 .45-.8l7.3-7.3a1.9 1.9 0 0 1 2.7 0l.85.85a1.9 1.9 0 0 1 0 2.7l-7.3 7.3a1.6 1.6 0 0 1-.8.45l-2.3.5a1.2 1.2 0 0 1-1.4-1.4Z',
      ],
      ['cut', 'M10.75 6.25 14.5 10', 1.3],
      ['white', 'M9.5 18.25h8.25', 1.9],
    ],
  },
  'pdf-to-images': {
    tile: 'pdf',
    marks: [['soft', pageAt(3.5, 2.75, 11, 14)], ...picture(7, 8.25, 12, 10.5)],
  },
  'images-to-pdf': {
    tile: 'pdf',
    marks: [
      ['soft', rect(2.75, 3.25, 12, 10.5, 2.5)],
      ['white', pageAt(8, 5.5, 10.5, 13.5)],
      ['cut', 'M10.75 12.5h5M10.75 15.5h3', 1.4],
    ],
  },
  'remove-password': {
    tile: 'pdf',
    marks: padlock('M7.25 10V7.25a3.75 3.75 0 0 1 7.2-1.5'),
  },
  'add-password': {
    tile: 'pdf',
    marks: padlock('M7.25 10V7.5a3.75 3.75 0 0 1 7.5 0V10'),
  },
  'compress-pdf': {
    tile: 'pdf',
    marks: [
      ['white', rect(5, 3, 12, 16, 2.25)],
      [
        'cut',
        'M11 5v3.75M9.25 7.25 11 9l1.75-1.75M11 17v-3.75M9.25 14.75 11 13l1.75 1.75M7.5 11h7',
        1.4,
      ],
    ],
  },
  'delete-pages': { tile: 'pdf', marks: pageMarks, badge: 'minus' },
  'remove-pdf-metadata': { tile: 'pdf', marks: tagMarks, badge: 'cross' },
  'add-page-numbers': {
    tile: 'pdf',
    marks: [
      ['white', rect(5, 3, 12, 16, 2.25)],
      ['cut', 'M8 7h6M8 10h6M8 13h4', 1.3],
      ['cut', 'M10 16.25h2', 1.6],
    ],
  },
  'add-watermark': {
    tile: 'pdf',
    marks: [
      ['white', rect(5, 3, 12, 16, 2.25)],
      ['cut', 'M7.75 15.75 14.25 6.25', 2.2],
    ],
  },
  'redact-pdf': {
    tile: 'pdf',
    marks: [
      ['white', rect(5, 3, 12, 16, 2.25)],
      ['cut', 'M8 7h6M8 15h6', 1.3],
      ['dark', rect(7.25, 9.75, 7.5, 2.5, 0.5)],
    ],
  },
  'crop-pdf': {
    tile: 'pdf',
    marks: [
      ['soft', rect(6.5, 6.5, 9, 9, 1)],
      ['white', 'M6.5 2.75v12.75h12.75M2.75 6.5h12.75v12.75', 2],
    ],
  },
  'merge-pdfs': {
    tile: 'pdf',
    marks: [
      ['soft', pageAt(8, 2.75, 10.5, 13)],
      ['white', pageAt(3.5, 6.25, 10.5, 13)],
    ],
  },
  // Documents
  // A page of writing, as a document's own row has it, made into a PDF: on
  // the PDF tools' tile, with the converting tools' badge.
  'convert-to-pdf': {
    tile: 'pdf',
    marks: [
      ['white', pageAt(5.5, 2.75, 11, 15)],
      ['cut', 'M8.25 9h5.5M8.25 11.5h5.5M8.25 14h3.5', 1.25],
    ],
    badge: 'cycle',
  },
  // A sheet's grid, with the converting tools' badge: on the text tools'
  // tile, the blue a document's own row has.
  'convert-spreadsheet': {
    tile: 'text',
    marks: [
      ['white', rect(4.25, 4.25, 13.5, 13.5, 2.5)],
      [
        'cut',
        'M4.25 8.25h13.5M4.25 11.5h13.5M4.25 14.75h13.5M9 8.25v9.5',
        1.25,
      ],
    ],
    badge: 'cycle',
  },
  // A table with lines around its cells, as a PDF made into a spreadsheet
  // or a document has it: on the PDF tools' tile, with the converting
  // tools' badge.
  'convert-pdf': {
    tile: 'pdf',
    marks: [
      ['white', pageAt(5.5, 2.75, 11, 15)],
      ['cut', 'M7.75 8.25h6.5v6.5h-6.5ZM7.75 11.5h6.5M11 8.25v6.5', 1.1],
    ],
    badge: 'cycle',
  },
  // Text
  translate: { tile: 'text', marks: translateMarks },
  summarize: {
    tile: 'text',
    marks: [
      ['white', 'M4 5.5h14M4 9.25h14M4 13h9M4 16.75h5.5', 2],
      ['white', spark(16, 15.25, 3.2)],
    ],
  },
  'extract-text': {
    tile: 'text',
    marks: [
      [
        'white',
        'M4 7.5V6a2 2 0 0 1 2-2h1.5M14.5 4H16a2 2 0 0 1 2 2v1.5M18 14.5V16a2 2 0 0 1-2 2h-1.5M7.5 18H6a2 2 0 0 1-2-2v-1.5',
        1.9,
      ],
      ['white', 'M7.75 9V7.75h6.5V9M11 7.75v6.75M9.75 14.5h2.5', 1.8],
    ],
  },
  transcribe: {
    tile: 'text',
    marks: [
      [
        'white',
        'M3.5 6.5a2.75 2.75 0 0 1 2.75-2.75h9.5A2.75 2.75 0 0 1 18.5 6.5v6a2.75 2.75 0 0 1-2.75 2.75H11l-3.6 2.9a.8.8 0 0 1-1.3-.6v-2.3A2.75 2.75 0 0 1 3.5 12.5Z',
      ],
      ['cut', 'M7 8.75v1.5M9.65 7v5M12.3 8v3M15 8.75v1.5', 1.5],
    ],
  },
  // Files
  'batch-rename': {
    tile: 'files',
    marks: [
      ['white', rect(3, 6.25, 16, 9.5, 2.5)],
      ['cut', 'M6 13l1.9-4.5L9.8 13M6.6 11.6h2.6M13.75 8.5v5', 1.4],
      ['white', 'M12.25 4h3M13.75 4v14M12.25 18h3', 1.4],
      ['cut', 'M13.75 7v8', 1.4],
    ],
  },
  // A box zipped shut, and one whose files come out of it.
  'create-archive': {
    tile: 'files',
    marks: box('M11 11v.01M11 13.25v.01M11 15.5v.01'),
  },
  'extract-archive': { tile: 'files', marks: backupBox, badge: 'out' },
};

/** A file's own picture, with no tile: a page, marked with its kind. */
const filePage = (mark: Mark): RowArt => ({
  tile: 'none',
  marks: [
    [
      'white',
      'M5.5 1.5h7.6l5.4 5.4v11.6a2 2 0 0 1-2 2h-11a2 2 0 0 1-2-2v-15a2 2 0 0 1 2-2Z',
    ],
    ['cut', 'M13.1 1.5l5.4 5.4h-3.9a1.5 1.5 0 0 1-1.5-1.5Z'],
    mark,
  ],
});

export const fileArt: Record<FileKind, RowArt> = {
  video: filePage([
    'blue',
    'M8.5 10.1v6.6a.5.5 0 0 0 .77.42l5.1-3.3a.5.5 0 0 0 0-.84l-5.1-3.3a.5.5 0 0 0-.77.42Z',
  ]),
  audio: filePage([
    'red',
    'M9.75 16.25a1.4 1.4 0 1 1-1.4-1.4 1.4 1.4 0 0 1 1.4 1.4ZV10.5l3.9-.9v5.4a1.4 1.4 0 1 1-1.4-1.4',
    1.4,
  ]),
  image: filePage(['green', 'M6 17l3-4.25 1.75 2.25L13 11.5 16 17Z', 0.8]),
  pdf: filePage(['red', 'M7 11h8M7 14h8M7 17h4.5', 1.5]),
  // Writing: a paragraph of four lines, in blue, apart from a PDF's three
  // red ones by more than its colour.
  document: filePage(['blue', 'M7 10.5h8M7 13h8M7 15.5h8M7 18h5', 1.25]),
  file: filePage(['cut', 'M7 11h8M7 14h8M7 17h4.5', 1.5]),
};

/** A folder's, with no tile. */
export const folderArt: RowArt = {
  tile: 'none',
  marks: [
    [
      'blue',
      'M1.5 5.5a2 2 0 0 1 2-2h4.2a2 2 0 0 1 1.4.6l1.3 1.4h8.1a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-15a2 2 0 0 1-2-2Z',
    ],
    ['soft', rect(1.5, 8, 19, 10.5, 2)],
  ],
};

/** Those of the rows that do something to held files. */
export const heldFileArt: Record<HeldFileAction, RowArt> = {
  open: {
    tile: 'system',
    marks: [
      [
        'white',
        'M9 5H7a2.5 2.5 0 0 0-2.5 2.5V15A2.5 2.5 0 0 0 7 17.5h7.5A2.5 2.5 0 0 0 17 15v-2M12.5 4.25h5.25V9.5M17.25 4.75 10.5 11.5',
        2,
      ],
    ],
  },
  reveal: { tile: 'folder', marks: folderMarks },
  'quick-look': { tile: 'system', marks: eye },
  'copy-file': { tile: 'system', marks: copies },
  'copy-path': { tile: 'system', marks: linkMarks },
  privacy: {
    tile: 'system',
    marks: padlock('M7.25 10V7.5a3.75 3.75 0 0 1 7.5 0V10'),
  },
  'open-link': { tile: 'web', marks: globe },
  'copy-link': { tile: 'system', marks: linkMarks },
};

/** Those for what was typed, by item id. */
export const fallbackArt: Record<string, RowArt> = {
  'fallback:files': { tile: 'folder', marks: folderMarks, badge: 'search' },
  'fallback:google': { tile: 'web', marks: lens },
  'fallback:define': {
    tile: 'timer',
    marks: [
      [
        'white',
        'M3 6a1.5 1.5 0 0 1 1.5-1.5H8A2.5 2.5 0 0 1 10.25 6v12A3 3 0 0 0 8 16.75H4.5A1.5 1.5 0 0 1 3 15.25ZM19 6a1.5 1.5 0 0 0-1.5-1.5H14A2.5 2.5 0 0 0 11.75 6v12A3 3 0 0 1 14 16.75h3.5a1.5 1.5 0 0 0 1.5-1.5Z',
      ],
    ],
  },
  'fallback:duckduckgo': { tile: 'clipboard', marks: lens },
  'fallback:youtube': { tile: 'pdf', marks: [['white', screen], playCut] },
  'fallback:wikipedia': { tile: 'system', marks: globe },
  'fallback:maps': {
    tile: 'images',
    marks: [
      [
        'white',
        'M11 18.75S4.75 13.5 4.75 9a6.25 6.25 0 0 1 12.5 0c0 4.5-6.25 9.75-6.25 9.75Z',
      ],
      ['cut', circle(11, 9, 2.4)],
    ],
  },
};

/** The other rows'. */
export const otherArt = {
  calc: { tile: 'timer', marks: calculator },
  timer: { tile: 'timer', marks: stopwatch },
  newTimer: { tile: 'timer', marks: stopwatch, badge: 'play' },
  quicklink: { tile: 'link', marks: linkMarks },
  library: { tile: 'link', marks: linkMarks, badge: 'plus' },
  snippet: { tile: 'text', marks: sheet },
  script: { tile: 'ink', marks: terminal },
  translation: { tile: 'text', marks: translateMarks },
  character: { tile: 'text', marks: smiley },
  capture: { tile: 'images', marks: captureMarks },
  menu: { tile: 'system', marks: menuMarks },
  window: { tile: 'system', marks: windowsMarks },
  windowLayout: { tile: 'system', marks: middleWindow },
  pad: { tile: 'text', marks: padMarks },
  phrase: { tile: 'system', marks: terminal },
  recipe: { tile: 'brand', marks: recipeMarks },
  travel: {
    tile: 'images',
    marks: [
      ['white', 'M6.5 16.25c0-3.5 9-2.5 9-6.25', 1.8],
      ['white', circle(6.5, 16.25, 2.1)],
      [
        'white',
        'M15.5 11.75s-3.5-2.9-3.5-5.4a3.5 3.5 0 0 1 7 0c0 2.5-3.5 5.4-3.5 5.4Z',
      ],
      ['cut', circle(15.5, 6.35, 1.3)],
    ],
  },
  text: {
    tile: 'clipboard',
    marks: [['white', 'M5.5 8V5.25h11V8M11 5.25v12M8.75 17.25h4.5', 2.2]],
  },
  link: { tile: 'clipboard', marks: linkMarks },
  image: { tile: 'clipboard', marks: picture(3.25, 4.25, 15.5, 13.5) },
  paste: { tile: 'clipboard', marks: clipboard, badge: 'down' },
  setting: { tile: 'system', marks: gear },
  folder: { tile: 'folder', marks: folderMarks },
  web: { tile: 'web', marks: globe },
  again: { tile: 'system', marks: [['white', cycle, 2.1]] },
  hint: { tile: 'quiet', marks: info },
  done: {
    tile: 'images',
    marks: [['white', 'M5.5 11.5l3.75 3.75 7.25-8', 2.6]],
  },
  failed: {
    tile: 'pdf',
    marks: [
      ['white', 'M11 5v7', 2.6],
      ['white', 'M11 16.25h.01', 2.9],
    ],
  },
} as const satisfies Record<string, RowArt>;

/** The rows offered for a phrase that names one of the Mac's commands, by
 *  the command's card: Don't Sleep's cup, Top's readings, a port's plug. */
export const phraseArt: Readonly<Record<string, RowArt>> = {
  'dont-sleep': { tile: 'system', marks: cup },
  'awake-why': { tile: 'system', marks: cup, badge: 'search' },
  top: { tile: 'system', marks: readings },
  ports: { tile: 'system', marks: plug },
  port: { tile: 'system', marks: plug },
  'free-port': { tile: 'system', marks: plug, badge: 'cross' },
  kill: { tile: 'system', marks: terminal, badge: 'cross' },
};

/** A phrase row's picture, by its card; a card drawn nowhere yet has the
 *  terminal's, as it stands for a command typed there. */
export function phraseArtOf(itemId: string): RowArt {
  const card = phraseRowOf(itemId)?.card;
  return card !== undefined && Object.hasOwn(phraseArt, card)
    ? phraseArt[card]
    : otherArt.phrase;
}
