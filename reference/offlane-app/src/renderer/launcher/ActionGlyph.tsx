import type { ActionId } from 'offlane-core/shared/launcher/types';

/**
 * The ⌘K panel's own glyphs: 16 pixels on a 16-unit grid, so that every line
 * is 1.5 pixels, with round ends and joins, in the colour of the text beside
 * them.
 */

const circle = (cx: number, cy: number, r: number) =>
  `M${cx - r} ${cy}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0Z`;

const rect = (x: number, y: number, w: number, h: number, r: number) =>
  `M${x + r} ${y}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}` +
  `a${r} ${r} 0 0 1 ${-r} ${r}h${2 * r - w}a${r} ${r} 0 0 1 ${-r} ${-r}` +
  `v${2 * r - h}a${r} ${r} 0 0 1 ${r} ${-r}Z`;

const frame = rect(1.75, 2.75, 12.5, 10.5, 2.25);

const folder =
  'M1.75 4.5A1.75 1.75 0 0 1 3.5 2.75h2.4a1.5 1.5 0 0 1 1.1.48l.9.97a1.5 1.5 0 0 0 1.1.48h3.5a1.75 1.75 0 0 1 1.75 1.75v5.07a1.75 1.75 0 0 1-1.75 1.75h-9a1.75 1.75 0 0 1-1.75-1.75Z';

const open =
  'M6.5 2.75H5A2.25 2.25 0 0 0 2.75 5v6A2.25 2.25 0 0 0 5 13.25h6A2.25 2.25 0 0 0 13.25 11V9.5M9.5 2h4.5v4.5M13.75 2.25 7.75 8.25';

const background = `${frame}M1.75 6.25h12.5M7 3v3.25`;

const play =
  'M4.25 3.3v9.4a.75.75 0 0 0 1.14.64l7.7-4.7a.75.75 0 0 0 0-1.28l-7.7-4.7a.75.75 0 0 0-1.14.64Z';

const go = 'M2.5 8h11M9 3.5 13.5 8 9 12.5';

const copy = `${rect(1.75, 5.25, 9, 9, 2.25)}M5.25 2.4A2.25 2.25 0 0 1 7 1.75h5A2.25 2.25 0 0 1 14.25 4v5a2.25 2.25 0 0 1-.65 1.75`;

const paste = `M5.25 3H4.5a1.75 1.75 0 0 0-1.75 1.75v7.75a1.75 1.75 0 0 0 1.75 1.75h7a1.75 1.75 0 0 0 1.75-1.75V4.75A1.75 1.75 0 0 0 11.5 3h-.75${rect(5.25, 1.75, 5.5, 2.5, 1)}`;

const link =
  'M6.5 9.5a2.75 2.75 0 0 0 3.9 0l2.55-2.55a2.76 2.76 0 0 0-3.9-3.9l-.8.8M9.5 6.5a2.75 2.75 0 0 0-3.9 0L3.05 9.05a2.76 2.76 0 0 0 3.9 3.9l.8-.8';

const pencil =
  'M2.25 13.75 3 10.6l7.9-7.9a1.6 1.6 0 0 1 2.26 0l.14.14a1.6 1.6 0 0 1 0 2.26L5.4 13ZM9.25 4.35l2.4 2.4';

const trash =
  'M2.25 4h11.5M5.75 4V3A1.25 1.25 0 0 1 7 1.75h2A1.25 1.25 0 0 1 10.25 3v1M3.75 4l.55 8.4a2 2 0 0 0 2 1.85h3.4a2 2 0 0 0 2-1.85l.55-8.4M6.5 7.25v3.5M9.5 7.25v3.5';

const again = 'M13.25 2.5v3.25H10M13 5.5A5.75 5.75 0 1 0 13.6 9.5';

const sliders = `M1.75 5h5.5M11.25 5h3M1.75 11h3M8.75 11h5.5${circle(9.25, 5, 2)}${circle(6.75, 11, 2)}`;

const cross = 'm3.75 3.75 8.5 8.5m0-8.5-8.5 8.5';

const globe = `${circle(8, 8, 6.25)}M1.75 8h12.5M8 1.75c-3.4 3.6-3.4 8.9 0 12.5M8 1.75c3.4 3.6 3.4 8.9 0 12.5`;

const swap = 'M2.5 5.25h11M10.5 2.25l3 3-3 3M13.5 10.75h-11M5.5 7.75l-3 3 3 3';

const tick = 'M2.75 8.5 6.25 12l7-8';

/** A tag: a name or words given to something. */
const tag =
  'M8.1 1.75H3.25a1.5 1.5 0 0 0-1.5 1.5V8.1a1.5 1.5 0 0 0 .44 1.06l4.65 4.65a1.5 1.5 0 0 0 2.12 0l4.85-4.85a1.5 1.5 0 0 0 0-2.12L9.16 2.19A1.5 1.5 0 0 0 8.1 1.75ZM5.25 5.25h.01';

/** A disc with one half lined, for a skin tone chosen. */
const tone = `${circle(8, 8, 6.25)}M8 1.75v12.5M8 4.5h3.75M8 8h6M8 11.5h3.75`;

/** A clock turned back: what was used lately. */
const lately = 'M2.75 2.5v3.25H6M3 5.5A5.75 5.75 0 1 1 2.4 9.5M8 5.25V8l2 1.25';

const bookmark =
  'M4.25 2.75h7.5a1 1 0 0 1 1 1v9.5L8 10.25l-4.75 3v-9.5a1 1 0 0 1 1-1Z';

/** An eye shut: what is hidden. */
const hidden =
  'M2.25 2.25l11.5 11.5M6.2 3.55A6 6 0 0 1 8 3.25c4.25 0 6.5 4.75 6.5 4.75a11 11 0 0 1-1.6 2.3M4.2 4.7A10.5 10.5 0 0 0 1.5 8S3.75 12.75 8 12.75c1.3 0 2.4-.4 3.35-1M6.6 6.6a2 2 0 0 0 2.8 2.8';

/** A window: its frame and the bar along its top. */
const windowFrame = `${frame}M1.75 6h12.5`;

/** A display on its stand. */
const display = `${rect(1.75, 2.25, 12.5, 9, 2)}M5.5 14h5M8 11.25V14`;

const info = `${circle(8, 8, 6.25)}M8 7.25v4M8 4.9h.01`;

/** The sign for turning something off: what quits an app. */
const power = 'M8 1.75v5.5M4.4 3.9a5.75 5.75 0 1 0 7.2 0';

/** A place on a map. */
const place = `M8 14.25S3.25 10.25 3.25 6.75a4.75 4.75 0 0 1 9.5 0c0 3.5-4.75 7.5-4.75 7.5Z${circle(8, 6.75, 1.75)}`;

/** A page of writing: its sheet and lines of text. */
const page = `${rect(2.75, 1.75, 10.5, 12.5, 2.25)}M5.5 5.25h5M5.5 8h5M5.5 10.75h3`;

/** An arrow down into a tray: what is saved as a file. */
const download =
  'M8 2v8.25M4.75 7 8 10.25 11.25 7M2.25 11v.75a2 2 0 0 0 2 2h7.5a2 2 0 0 0 2-2V11';

/** A QR code: its three corner squares and a few dots of its pattern. */
const qr = `${rect(2, 2, 4.5, 4.5, 1)}${rect(9.5, 2, 4.5, 4.5, 1)}${rect(2, 9.5, 4.5, 4.5, 1)}M9.75 9.75h.01M13.75 9.75h.01M11.75 11.75h.01M9.75 13.75h.01M13.75 13.75h.01`;

/** A speaker with sound coming from it. */
const speaker =
  'M2.25 6.5v3a.75.75 0 0 0 .75.75h2l3.1 2.6a.5.5 0 0 0 .85-.4V3.55a.5.5 0 0 0-.85-.4L5 5.75H3a.75.75 0 0 0-.75.75ZM11 6a2.75 2.75 0 0 1 0 4M12.9 4a5.5 5.5 0 0 1 0 8';

/** A cup of something hot: the Mac kept awake. */
const cup =
  'M2.75 6.25h8.5v3.5a3.5 3.5 0 0 1-3.5 3.5h-1.5a3.5 3.5 0 0 1-3.5-3.5ZM11.25 7.25h.75a1.75 1.75 0 0 1 0 3.5h-.75M5.5 2v2M8.5 2v2';

/** A crescent: the Mac let sleep. */
const crescent = 'M13.5 9.6A5.75 5.75 0 1 1 6.4 2.5a4.6 4.6 0 0 0 7.1 7.1Z';

/** A video camera: a call joined. */
const camera = `${rect(1.5, 4, 8.5, 8, 2)}M10 7.25l3.6-2.2a.5.5 0 0 1 .9.4v5.1a.5.5 0 0 1-.9.4L10 8.75`;

/** A ring round a dot: what is recorded, or kept to. */
const ringed = `${circle(8, 8, 6.25)}${circle(8, 8, 2.5)}`;

/** A shield with a tick: something allowed in macOS. */
const allow =
  'M8 1.75 13.25 3.5v4c0 3.2-2.2 5.6-5.25 6.75C4.95 13.1 2.75 10.7 2.75 7.5v-4ZM5.6 7.9l1.75 1.75L10.5 6.3';

/** Each action's lines. */
const glyphs: Record<ActionId, string> = {
  open,
  'open-background': background,
  run: play,
  reveal: folder,
  'copy-file': copy,
  'copy-path': link,
  'copy-name': 'M3 4.75V3h10v1.75M8 3v10M6 13h4',
  'quick-look': `M1.5 8S3.75 3.25 8 3.25 14.5 8 14.5 8 12.25 12.75 8 12.75 1.5 8 1.5 8Z${circle(8, 8, 2)}`,
  'open-in-tool': open,
  'quick-run': play,
  trash,
  'copy-result': copy,
  // A colour, copied in each way of writing it.
  'copy-hex': copy,
  'copy-rgb': copy,
  'copy-hsl': copy,
  'copy-oklch': copy,
  'copy-swiftui': copy,
  'copy-expression': `${rect(2.75, 1.75, 10.5, 12.5, 2.25)}M5.75 5h4.5M5.75 8.25h.01M8 8.25h.01M10.25 8.25h.01M5.75 11h.01M8 11h.01M10.25 11h.01`,
  fill: `${rect(1.75, 4.25, 12.5, 7.5, 2)}M4.75 6.75v2.5`,
  edit: pencil,
  delete: trash,
  add: 'M8 2.75v10.5M2.75 8h10.5',
  'start-timer': `${circle(8, 8, 6.25)}M8 4.75V8l2.25 1.5`,
  'cancel-timer': `${circle(8, 8, 6.25)}M6 6l4 4m0-4-4 4`,
  'set-alias': tag,
  'set-hotkey':
    'M6 4v8a2 2 0 1 1-2-2h8a2 2 0 1 1-2 2V4a2 2 0 1 1 2 2H4a2 2 0 1 1 2-2Z',
  'copy-deep-link': link,
  'reset-ranking': 'M2.75 2.5v3.25H6M3 5.5A5.75 5.75 0 1 1 2.4 9.5',
  'paste-clip': paste,
  'copy-clip': copy,
  'open-link': globe,
  'download-video': download,
  pin: 'M5.25 1.75h5.5M6 1.75v4.4L3.75 9v1h8.5V9L10 6.15v-4.4M8 10v4.25',
  unpin:
    'M6.25 1.75h4.5M10 1.75v4.4L12.25 9M5.75 6.5 3.75 9v1H9.75M8 10v4.25M2 2l12 12',
  'hide-item': hidden,
  'save-elsewhere': `${folder}M8 7v3.75M6.25 9.25 8 11l1.75-1.75`,
  'delete-clip': trash,
  'delete-all-clips': trash,
  // Copies picked to be pasted one after another, or all at once.
  'pick-clip': 'M2.75 4h6.5M2.75 8h6.5M2.75 12h4M12 9.5v5M9.5 12h5',
  'paste-in-order':
    'M2.75 3.5h7M2.75 7h7M2.75 10.5h4.5M12.5 3v10M10.25 10.75 12.5 13l2.25-2.25',
  'paste-together': `${frame}M4.75 6h6.5M4.75 8h6.5M4.75 10h4`,
  // Copied text in capitals, sorted, encoded or any other shape: an A and
  // an a.
  'reshape-clip': `M1.75 12.25 4.75 3.75l3 8.5M2.85 9.25h3.8${circle(11.25, 10, 2.25)}M13.5 7.75v4.5`,
  'paste-reshaped': paste,
  'copy-reshaped': copy,
  'insert-snippet': paste,
  'copy-snippet': copy,
  'edit-snippet': pencil,
  'delete-snippet': trash,
  'run-script': `${frame}M4.75 6l2 2-2 2M8.5 10.25h2.75`,
  do: go,
  adjust: sliders,
  hold: 'M1.75 9.25 3.6 3.9a1.75 1.75 0 0 1 1.65-1.15h5.5A1.75 1.75 0 0 1 12.4 3.9l1.85 5.35v2.25a1.75 1.75 0 0 1-1.75 1.75h-9a1.75 1.75 0 0 1-1.75-1.75ZM1.75 9.25h3.1l1 1.75h4.3l1-1.75h3.1',
  dismiss: cross,
  'try-again': again,
  'change-settings': sliders,
  undo: 'M5.25 2.5 2 5.75 5.25 9M2.25 5.75h7.5a4 4 0 0 1 0 8H6',
  repeat: again,
  // A translation: put where the text came from, pasted or copied.
  'replace-selection': `M1.75 4V2.75h2.5M11.75 2.75h2.5V4M14.25 12v1.25h-2.5M4.25 13.25h-2.5V12M5 8h6M8.5 5.5 11 8l-2.5 2.5`,
  'paste-translation': paste,
  'copy-translation': copy,
  'swap-languages': swap,
  'choose-source': globe,
  'use-language': tick,
  'save-pair': bookmark,
  'delete-pair': trash,
  // A character of Character Finder's: pasted, copied, given a skin tone or
  // words of the person's own to be found by.
  'paste-character': paste,
  'copy-character': copy,
  'set-skin-tone': tone,
  'use-skin-tone': tick,
  'set-character-words': tag,
  'clear-recent-characters': lately,
  // An app: said what it is, hidden, quit (by force where it is stuck),
  // quit and opened again, or removed with what it left.
  'show-info': info,
  'hide-app': hidden,
  'quit-app': power,
  'restart-app': again,
  'force-quit-app': `${circle(8, 8, 6.25)}M8 4.75v3.75M8 11.1h.01`,
  'remove-app': trash,
  'delete-window-set': trash,
  // A menu item of the app in front, used; the menus read again.
  'press-menu-item': 'M1.75 2.75h12.5M4.25 6.5h7.5M4.25 9.75h7.5M4.25 13h4.5',
  'allow-accessibility': `${circle(8, 8, 6.25)}${circle(8, 5.1, 0.85)}M5 7.25h6M8 7.25v2.5l-1.75 2.75M8 9.75l1.75 2.75`,
  'read-menus-again': again,
  // A window: switched to, closed, minimised, moved or laid out.
  'switch-to-window': `${windowFrame}M5.75 9.5h4.5M8.75 8l1.5 1.5-1.5 1.5`,
  'close-window': `${windowFrame}M6.25 8.25l3.5 3.5m0-3.5-3.5 3.5`,
  'minimise-window': `${windowFrame}M5.5 10h5`,
  'move-window-to-display': display,
  'lay-out-window': `${frame}M8 2.75v10.5`,
  'allow-screen-recording': ringed,
  'move-window-here': `${display}M5.5 6.75l1.75 1.75 3.25-3.25`,
  'use-window-layout': tick,
  // A journey: how long it takes, copied, or opened in Maps.
  'show-travel-time': `${circle(8, 8, 6.25)}M8 4.75V8l2.25 1.5`,
  'copy-travel-time': copy,
  'open-in-maps': place,
  // A Pad page: opened in Pad, its text copied, or put in the bin.
  'open-pad-page': page,
  'copy-pad-page': copy,
  'delete-pad-page': trash,
  // What Copy Text from Screen found, copied.
  'copy-screen-text': copy,
  // A QR code: shown, its picture copied or saved, or its text copied.
  'show-qr-code': qr,
  'copy-qr-code': copy,
  'save-qr-code': download,
  'copy-qr-text': copy,
  'read-aloud': speaker,
  // The Mac kept awake, with its screen or letting the screen turn off, or
  // let sleep again.
  'stay-awake': cup,
  'stay-awake-screen-off': `${display}M7.25 5.5a1.9 1.9 0 1 0 2.25 2.25 1.5 1.5 0 0 1-2.25-2.25Z`,
  'let-sleep': crescent,
  // A process, or a server on a port: ended, by force, or what started it;
  // opened, copied, waited for, or its app brought to the front.
  'end-process': power,
  'force-end-process': `${circle(8, 8, 6.25)}M8 4.75v3.75M8 11.1h.01`,
  'end-parent': `${circle(8, 3.75, 2)}${circle(8, 12.25, 2)}M8 5.75v4.5M11.75 2l3 3m0-3-3 3`,
  'open-local': globe,
  'copy-address': link,
  'copy-free-port': copy,
  'copy-pid': copy,
  'stay-awake-until': cup,
  'switch-to-app': open,
  'open-airplay-setting': sliders,
  'open-activity-board': 'M2 8.5h2.75L6.5 3.5l3 9 1.75-4H14',
  // What was said in a recording: played from there, its recording left out
  // of the search, or the next page of what was found.
  'open-moment': play,
  // An event's call and its recording; and a reminder's own.
  'join-call': camera,
  'record-meeting': ringed,
  'allow-calendar': allow,
  'allow-reminders': allow,
  'tick-off': tick,
  'move-to-tomorrow': go,
  'focus-on-this': ringed,
  'leave-out': hidden,
  'show-more': 'M3.25 6 8 10.75 12.75 6',
};

export function ActionGlyph({ id }: { id: ActionId }) {
  return (
    <svg
      aria-hidden
      width={16}
      height={16}
      viewBox="0 0 16 16"
      fill="none"
      stroke="currentColor"
      strokeWidth={1.5}
      strokeLinecap="round"
      strokeLinejoin="round"
      className="shrink-0"
    >
      <path d={glyphs[id]} />
    </svg>
  );
}
