import { useEffect, useRef, useState } from 'react';

import { MENU_FRAME } from '../../../../shared/launcher/size';

/** The room left between a menu and the screen's edge, or what it is under. */
const GAP = 6;

/** However little room there is, a menu has at least this. */
const MIN_ROOM = 120;

/** Each is a new window, even while the one before is closing. */
let opened = 0;

/** How large the launcher is drawn now (--launcher-scale): a length of the
 *  page's, times this, is as long on screen. */
const pageScale = () =>
  Number(
    getComputedStyle(document.documentElement).getPropertyValue(
      '--launcher-scale',
    ),
  ) || 1;

interface Place {
  anchor: HTMLElement;
  /** As wide as what it opens from, or this wide and at its right. */
  width: number | null;
  /** As tall as it is now, if the screen has room. */
  height: number;
}

/**
 * A window of its own for a menu, below what it opens from and free to reach
 * past the panel's edge: nothing can be drawn outside a window. It is this
 * page's (about:blank, opened by name; main allows no other), so what is
 * drawn in it is as any other part of the page. Answers with where to draw,
 * once there is somewhere. `onClosed` is for when something else closes it.
 */
export function useMenuWindow(
  { anchor, width, height }: Place,
  onClosed: () => void,
): HTMLElement | null {
  const [body, setBody] = useState<HTMLElement | null>(null);
  const closed = useRef(onClosed);
  closed.current = onClosed;
  const place = useRef({ anchor, width, height });
  /** How far down it can reach. */
  const room = useRef(Infinity);

  useEffect(() => {
    const { anchor: from, width: fixed, height: wanted } = place.current;
    // Where it opens from is measured as drawn; a width or height given
    // is the page's own, to be drawn at the launcher's size.
    const scale = pageScale();
    const box = from.getBoundingClientRect();
    const wide = fixed === null ? box.width + GAP : fixed * scale;
    const left = fixed === null ? box.left - GAP / 2 : box.right - wide;
    const top = window.screenY + box.bottom + GAP;
    // `availTop` is everywhere but in the types.
    const { availHeight, availTop = 0 } = window.screen as Screen & {
      availTop?: number;
    };
    room.current = Math.max(MIN_ROOM, availTop + availHeight - top - GAP);
    const child = window.open(
      'about:blank',
      `${MENU_FRAME}-${(opened += 1)}`,
      [
        `left=${Math.round(window.screenX + left)}`,
        `top=${Math.round(top)}`,
        `width=${Math.round(wide)}`,
        `height=${Math.round(Math.min(wanted * scale, room.current))}`,
      ].join(','),
    );
    if (!child) {
      closed.current();
      return;
    }
    const { document: page } = child;
    page.documentElement.lang = document.documentElement.lang;
    // Drawn at the same size as the panel it belongs to.
    page.documentElement.dataset.launcherSize =
      document.documentElement.dataset.launcherSize ?? 'default';
    for (const style of document.querySelectorAll(
      'style, link[rel="stylesheet"]',
    )) {
      page.head.append(page.importNode(style, true));
    }
    let ours = false;
    const onHide = () => {
      if (!ours) closed.current();
    };
    child.addEventListener('pagehide', onHide);
    setBody(page.body);
    return () => {
      ours = true;
      child.removeEventListener('pagehide', onHide);
      child.close();
    };
  }, []);

  // Once it is drawn: main shows it, and gives it the keys.
  useEffect(() => {
    if (body) window.launcher.menuReady();
  }, [body]);

  // As tall as what is left in it.
  useEffect(() => {
    if (body) {
      window.launcher.menuHeight(
        Math.round(Math.min(height * pageScale(), room.current)),
      );
    }
  }, [body, height]);

  return body;
}
