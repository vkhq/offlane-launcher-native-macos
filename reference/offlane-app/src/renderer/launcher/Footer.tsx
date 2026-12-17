import { Fragment } from 'react';

import { secondaryOf } from 'offlane-core/shared/launcher/commands';
import { holdsFile } from '../../shared/launcher/escape';
import { rowActionTitle } from '../../shared/launcher/rowAction';
import { heldToolOf } from 'offlane-core/shared/launcher/held';
import type {
  ActionId,
  LauncherItem,
} from 'offlane-core/shared/launcher/types';
import type { GridKey } from 'offlane-core/shared/launcher/views';
import { toolLaunches } from './providers/tools';

/** What an action is called in the footer: a held row that runs says its
 *  tool's word ("Compress ↵  Adjust ⌘↵"), one that opens says so. */
function footerTitle(action: ActionId, item: LauncherItem): string {
  if (item.source === 'held' && action === 'do' && item.does === 'run') {
    return toolLaunches.get(heldToolOf(item.id) ?? '')?.action ?? 'Run';
  }
  return rowActionTitle(action, item);
}

type FooterProps = {
  /** The selected row's item, if any. */
  item: LauncherItem | undefined;
  /** A note of what an action did. */
  toast: string | null;
  /** The app it was opened over: what is pasted goes there. */
  frontApp?: string | null;
  /** How many file rows are chosen together, to hold with ⇥. */
  ticked?: number;
  /** What is known of what is held: "1:42 · 248 MB", said when there is
   *  no note to say. */
  details?: string;
  /** For a tool picked first: what ↵ does with a file ("Compress"). */
  forTool?: string;
  /** What ⌘R does with what is held: "Repeat: Compress Video". */
  repeat?: string;
  /** What ↵ does instead of the row's first action (Settings ›
   *  Launcher's Return on a File). */
  enterTitle?: string;
  /** The terminal command the selected row stands for: shown at the left
   *  when there is nothing else to say there. */
  command?: string;
};

/** What is said at the left, over the list's end: on the bar's own ground,
 *  so the rows under it don't show through. With nothing to say, the
 *  terminal command the row stands for, as plain text that is never run;
 *  it is no news, so it isn't announced as the notes are. */
function Said({
  text,
  command,
}: {
  text: string | undefined;
  command?: string;
}) {
  return (
    <span className="min-w-0 text-launcher-small text-launcher-soft">
      <span role="status">
        {text && (
          <span className="flex h-launcher-bar items-center rounded-launcher-pill-css squircle border border-launcher-line bg-launcher-menu px-3.5">
            <span className="truncate">{text}</span>
          </span>
        )}
      </span>
      {!text && command && (
        <span
          title={command}
          className="flex h-launcher-bar items-center rounded-launcher-pill-css squircle border border-launcher-line bg-launcher-menu px-3.5"
        >
          <span className="sr-only">Terminal command: </span>
          <code className="truncate font-mono text-launcher-ink">
            {command}
          </code>
        </span>
      )}
    </span>
  );
}

/** The bar over the end of a list: a note of what an action did, at the
 *  left; what ↵ and ⌘↵ do with the selected item, and the ⌘K panel, at the
 *  right. */
export function Footer({
  item,
  toast,
  frontApp,
  ticked = 0,
  details,
  forTool,
  repeat,
  enterTitle,
  command,
}: FooterProps) {
  // Said at the left, after what is known of what is held.
  const said =
    toast ??
    ([details, repeat && `⌘R ${repeat}`].filter(Boolean).join(' · ') ||
      undefined);
  const action = item?.actions[0];
  // What ⌘↵ does, when the row has it.
  const second = item ? secondaryOf(item) : null;
  // A dial's row: ← and → move it.
  const dial = (item?.dial?.stops.length ?? 0) > 0;
  if (!action && !said) return null;
  if (ticked > 1) {
    // Several chosen: ↵ and ⌘K are for one, so only ⇥ is offered.
    return (
      <div className="absolute inset-x-0 bottom-0 flex items-center justify-between gap-3 px-2 pb-2">
        <Said text={said} />
        <div className="flex h-launcher-bar shrink-0 items-center gap-1 rounded-launcher-pill-css squircle border border-launcher-line bg-launcher-menu pr-2.5 pl-3.5 text-launcher-small font-medium text-launcher-ink">
          <span className="mr-1">{ticked} files</span>
          {forTool ? (
            <>
              <span className="mr-1 text-launcher-soft">· {forTool}</span>
              <Kbd>↵</Kbd>
            </>
          ) : (
            <>
              <span className="mr-1 text-launcher-soft">· Hold</span>
              <Kbd>⇥</Kbd>
            </>
          )}
        </div>
      </div>
    );
  }
  return (
    <div className="absolute inset-x-0 bottom-0 flex items-center justify-between gap-3 px-2 pb-2">
      <Said text={said} command={command} />
      {item && action && forTool && holdsFile(item) ? (
        // A file for a tool picked first: ↵ does the tool, ⌘↵ adjusts.
        <div className="flex h-launcher-bar shrink-0 items-center gap-1 rounded-launcher-pill-css squircle border border-launcher-line bg-launcher-menu pr-2.5 pl-3.5 text-launcher-small font-medium text-launcher-ink">
          <span className="mr-1 max-w-60 truncate">{forTool}</span>
          <Kbd>↵</Kbd>
          <span className="mr-1 ml-3 text-launcher-soft">Adjust</span>
          <Kbd>⌘</Kbd>
          <Kbd>↵</Kbd>
          <span className="mr-1 ml-3 text-launcher-soft">Actions</span>
          <Kbd>⌘</Kbd>
          <Kbd>K</Kbd>
        </div>
      ) : (
        item &&
        action && (
          <div className="flex h-launcher-bar shrink-0 items-center gap-1 rounded-launcher-pill-css squircle border border-launcher-line bg-launcher-menu pr-2.5 pl-3.5 text-launcher-small font-medium text-launcher-ink">
            <span className="mr-1 max-w-60 truncate">
              {action === 'paste-clip' && frontApp
                ? `Paste into ${frontApp}`
                : (enterTitle ?? footerTitle(action, item))}
            </span>
            <Kbd>↵</Kbd>
            {second && (
              <>
                <span className="mr-1 ml-3 max-w-44 truncate text-launcher-soft">
                  {footerTitle(second, item)}
                </span>
                <Kbd>⌘</Kbd>
                <Kbd>↵</Kbd>
              </>
            )}
            {dial && (
              <>
                <span className="mr-1 ml-3 text-launcher-soft">Adjust</span>
                <Kbd>←</Kbd>
                <Kbd>→</Kbd>
              </>
            )}
            {holdsFile(item) && !item.folder && (
              <>
                <span className="mr-1 ml-3 text-launcher-soft">Hold</span>
                <Kbd>⇥</Kbd>
              </>
            )}
            <span className="mr-1 ml-3 text-launcher-soft">Actions</span>
            <Kbd>⌘</Kbd>
            <Kbd>K</Kbd>
          </div>
        )
      )}
    </div>
  );
}

/**
 * The bar under a grid: a note of what an action did, or else the terminal
 * command the selected cell stands for, or its name, at the left; what the
 * cell's keys do to it, in the order they are given, and the ⌘K panel, at
 * the right.
 */
export function GridFooter({
  cell,
  keys,
  toast,
  command,
}: {
  /** The selected cell's name, if a cell is selected. */
  cell: string | undefined;
  keys: readonly GridKey[];
  toast: string | null;
  /** The terminal command the selected cell stands for: said in place of
   *  its name. */
  command?: string;
}) {
  const said = toast ?? (command ? undefined : cell);
  if (!said && !cell) return null;
  return (
    <div className="absolute inset-x-0 bottom-0 flex items-center justify-between gap-3 px-2 pb-2">
      <Said text={said} command={command} />
      {cell && (
        <div className="flex h-launcher-bar shrink-0 items-center gap-1 rounded-launcher-pill-css squircle border border-launcher-line bg-launcher-menu pr-2.5 pl-3.5 text-launcher-small font-medium text-launcher-ink">
          {keys.map(({ keys: symbols, label }, at) => (
            <Fragment key={symbols.join('')}>
              <span
                className={`mr-1 max-w-44 truncate ${at > 0 ? 'ml-3 text-launcher-soft' : ''}`}
              >
                {label}
              </span>
              {symbols.map((symbol) => (
                <Kbd key={symbol}>{symbol}</Kbd>
              ))}
            </Fragment>
          ))}
          <span
            className={`mr-1 text-launcher-soft ${keys.length > 0 ? 'ml-3' : ''}`}
          >
            Actions
          </span>
          <Kbd>⌘</Kbd>
          <Kbd>K</Kbd>
        </div>
      )}
    </div>
  );
}

/** A key, as the footer shows it. */
export function Kbd({ children }: { children: string }) {
  return (
    <kbd className="flex size-launcher-keycap items-center justify-center rounded-launcher-keycap-css squircle border border-launcher-line font-sans text-launcher-caption text-launcher-soft">
      {children}
    </kbd>
  );
}
