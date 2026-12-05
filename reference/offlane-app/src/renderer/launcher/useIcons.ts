import { useEffect, useMemo, useState } from 'react';

import type { LauncherItem } from 'offlane-core/shared/launcher/types';

/** The most keys one `launcher:icons` call may carry. */
const BATCH = 30;

/** Icons fetched this session, by key: the page lives as long as the app,
 *  so a row's icon is asked for once. */
const icons = new Map<string, string>();
/** Keys asked for and not answered yet, so a re-render doesn't ask again. */
const asked = new Set<string>();
/** Keys main had no icon for: not asked again this session. */
const none = new Set<string>();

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
          (key) => !icons.has(key) && !asked.has(key) && !none.has(key),
        ),
      ),
    ];
    if (missing.length === 0) return;
    for (let start = 0; start < missing.length; start += BATCH) {
      const batch = missing.slice(start, start + BATCH);
      for (const key of batch) asked.add(key);
      window.launcher
        .icons(batch)
        .then((found) => {
          for (const key of batch) {
            const url = found[key];
            if (url) icons.set(key, url);
            else none.add(key);
          }
          setVersion((version) => version + 1);
        })
        // A failed call is asked again when the rows next change.
        .catch((error) => console.error('[launcher] icons failed:', error))
        .finally(() => batch.forEach((key) => asked.delete(key)));
    }
  }, [keys]);

  return icons;
}
