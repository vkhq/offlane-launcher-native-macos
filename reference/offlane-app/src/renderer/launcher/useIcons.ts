import { useEffect, useMemo, useState } from 'react';

import type { LauncherItem } from 'offlane-core/shared/launcher/types';

import { forThisShow, sortAnswer } from '../../shared/launcher/pictures';

/** The most keys one `launcher:icons` call may carry. */
const BATCH = 30;

/** Icons fetched this session, by key: the page lives as long as the app,
 *  so a row's icon is asked for once. A window's thumbnail is kept only
 *  until the views go (see forgetShowPictures). */
const icons = new Map<string, string>();
/** Keys asked for and not answered yet, so a re-render doesn't ask again. */
const asked = new Set<string>();
/** Keys main had no icon for: not asked again this session. */
const none = new Set<string>();
/** Thumbnails main had no picture for: not asked again until the views go. */
const noneThisShow = new Set<string>();
/** Counts the times the views went, so that thumbnails asked for before
 *  are dropped when they come. */
let show = 0;

/**
 * The views went, and with them what main made for them: the windows'
 * thumbnails are let go, so that none is kept while the panel is hidden or
 * shown again in place of what the window shows by then.
 */
export function forgetShowPictures(): void {
  show += 1;
  for (const key of icons.keys()) {
    if (forThisShow(key)) icons.delete(key);
  }
  for (const key of asked) {
    if (forThisShow(key)) asked.delete(key);
  }
  noneThisShow.clear();
}

/** Asks main for a batch, and again for thumbnails it left out; `drawn` is
 *  called once pictures have come. */
function ask(batch: string[], drawn: () => void): void {
  const asking = show;
  for (const key of batch) asked.add(key);
  // Each key leaves `asked` once it is answered, unless it is asked again;
  // a thumbnail only while its show lasts, as forgetShowPictures has let
  // go of those of the shows before.
  const settle = (keys: readonly string[]) => {
    for (const key of keys) {
      if (!forThisShow(key) || asking === show) asked.delete(key);
    }
  };
  window.launcher
    .icons(batch)
    .then((answer) => {
      const stale = (key: string) => forThisShow(key) && asking !== show;
      const { found, again, none: missing } = sortAnswer(batch, answer);
      for (const key of found) {
        if (!stale(key)) icons.set(key, answer[key]);
      }
      for (const key of missing) {
        if (!forThisShow(key)) none.add(key);
        else if (!stale(key)) noneThisShow.add(key);
      }
      settle([...found, ...missing]);
      drawn();
      // Left out of an answer that was full: asked for again at once,
      // while the views they are for are still there.
      if (again.length > 0 && asking === show) ask(again, drawn);
    })
    // A failed call is asked again when the rows next change.
    .catch((error) => {
      console.error('[launcher] icons failed:', error);
      settle(batch);
    });
}

/** The data: URL of each shown row's cached icon, by key: see useIconKeys. */
export function useIcons(items: LauncherItem[]): ReadonlyMap<string, string> {
  const keys = useMemo(
    () => items.flatMap(({ icon }) => (icon ? [icon.key] : [])),
    [items],
  );
  return useIconKeys(keys);
}

/**
 * The data: URL of each icon, by key. They are asked for as they show, in
 * one call per 30; until one comes, there is a plain tile in its place.
 */
export function useIconKeys(
  keys: readonly string[],
): ReadonlyMap<string, string> {
  // Bumped when icons arrive, to draw them.
  const [, setVersion] = useState(0);

  useEffect(() => {
    const missing = [
      ...new Set(
        keys.filter(
          (key) =>
            !icons.has(key) &&
            !asked.has(key) &&
            !none.has(key) &&
            !noneThisShow.has(key),
        ),
      ),
    ];
    if (missing.length === 0) return;
    const drawn = () => setVersion((version) => version + 1);
    for (let start = 0; start < missing.length; start += BATCH) {
      ask(missing.slice(start, start + BATCH), drawn);
    }
  }, [keys]);

  return icons;
}
