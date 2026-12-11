import { useEffect, useMemo, useRef, useState } from 'react';

import type { FileKind } from 'offlane-core/shared/fileKinds';
import type { FileAccessView } from 'offlane-core/shared/launcher/fileAccess';
import type { FrecencyTable } from 'offlane-core/shared/launcher/frecency';
import { normalize } from 'offlane-core/shared/launcher/normalize';
import { parseScope, type Scope } from 'offlane-core/shared/launcher/query';
import {
  appsFirst,
  byScore,
  rankScored,
  type Strictness,
  suggestScored,
} from 'offlane-core/shared/launcher/rank';
import { mixSuggestions, SUGGESTIONS } from '../../shared/launcher/suggestions';
import { launcherTrace, type TraceRun } from './trace';
import type {
  LauncherItem,
  ScoredItem,
} from 'offlane-core/shared/launcher/types';

/** What use has taught the launcher, as main sends it on each show. */
export interface Learnt {
  frecency: FrecencyTable;
  affinity: Record<string, FrecencyTable>;
  /** The short names the person gave items, by id. */
  aliases: Record<string, string>;
}

/** The most results listed; the list scrolls. */
export const MAX_RESULTS = 60;

/** The files view, or the files for a tool picked first: what the core
 *  has found so far. */
export interface FileResults {
  items: LauncherItem[];
  /** Whether more may come. */
  done: boolean;
  /** One line above them, if there is something to say: how far the index's
   *  first look is, that some folders aren't listed, or why there are none. */
  note?: string;
  /** Until the person has said whether Offlane may list their files: the
   *  view drawn in place of them. */
  access?: FileAccessView;
}

const noFiles: FileResults = { items: [], done: true };

/**
 * What main finds for `query`: the apps that match, or with nothing typed
 * the apps used most (in the launcher, and on this Mac), and the options in
 * System Settings that match; in the files view (and for a tool picked
 * first), the files that match, which follow as they are found. The main
 * results never have files. Or only one of these, for a query with a scope
 * (parseScope). Asked on every change of query, again whenever `learnt`
 * changes (on each show, and after Reset Ranking), and when `again` does
 * (the index has just started). An answer to an older request is dropped;
 * until the new one comes, the last answer for the same mode (typed or not)
 * stands, so app rows don't blink out on each keystroke. Files found for
 * the last query stay while they match the new one by name, for the same
 * reason, and so does the view that asks for access.
 */
export function useMainResults(
  query: string,
  learnt: Learnt,
  /** Whether clipboard history is on, and so `c ` a scope. */
  clipboard: boolean,
  /** Only files of these kinds, for a tool picked first. */
  kinds?: readonly FileKind[],
  /** Changed to search again for the same query. */
  again = 0,
): {
  apps: ScoredItem[];
  files: FileResults;
  outputs: LauncherItem[];
  clips: LauncherItem[];
  /** The person's scripts offered for whatever was typed. */
  fallbacks: LauncherItem[];
  /** Options in System Settings' panes that match, best first. */
  settings: LauncherItem[];
} {
  const [suggested, setSuggested] = useState<ScoredItem[]>([]);
  const [found, setFound] = useState<ScoredItem[]>([]);
  const [outputs, setOutputs] = useState<LauncherItem[]>([]);
  const [clips, setClips] = useState<LauncherItem[]>([]);
  const [fallbacks, setFallbacks] = useState<LauncherItem[]>([]);
  const [settings, setSettings] = useState<LauncherItem[]>([]);
  const [files, setFiles] = useState<FileResults & { query: string }>({
    ...noFiles,
    query: '',
  });
  // The traced query whose answer was last shown, for the frame that draws
  // it; null with the trace off.
  const [shown, setShown] = useState<TraceRun | null>(null);
  const latest = useRef(0);
  const typed = query.trim() !== '';

  /** The query the latest request was for, for files that answer it. */
  const asked = useRef('');

  useEffect(
    () =>
      window.launcher.onResults((chunk) => {
        if (chunk.requestId !== latest.current) return;
        setFiles({
          items: chunk.items.map(({ item }) => item),
          done: chunk.done,
          note: chunk.note,
          access: chunk.access,
          query: asked.current,
        });
      }),
    [],
  );

  // The same kinds, the same search: not asked again for a new array.
  const only = kinds?.join(',') ?? '';
  useEffect(() => {
    const requestId = ++latest.current;
    asked.current = `${only}|${query}`;
    const run = launcherTrace().begin(query);
    window.launcher
      .search({
        requestId,
        query,
        ...(only && { kinds: only.split(',') as FileKind[] }),
        // The core repeats it in its own line, and ignores it if it can't.
        ...(run && { traceId: run.id }),
      })
      .then((response) => {
        run?.answered();
        if (response.requestId !== latest.current) {
          run?.dropped();
          return;
        }
        (typed ? setFound : setSuggested)(response.items);
        setOutputs(response.outputs ?? []);
        setClips(response.clips ?? []);
        setFallbacks(response.fallbacks ?? []);
        setSettings(response.settings ?? []);
        // A new search starts with none: not the last one's.
        if (!typed) setFound([]);
        if (run) setShown(run);
      })
      .catch((error) => {
        run?.failed();
        console.error('[launcher] search failed:', error);
      });
  }, [query, typed, learnt, clipboard, only, again]);

  // The rows of a traced answer are drawn in the frame after the render
  // that shows them. A newer answer shown first ends this one as dropped.
  useEffect(() => {
    if (!shown) return;
    const frame = requestAnimationFrame(() => shown.painted());
    return () => {
      cancelAnimationFrame(frame);
      shown.dropped();
    };
  }, [shown]);

  const shownFiles = useMemo((): FileResults => {
    const { scope, text } = only
      ? { scope: 'files' as const, text: query }
      : parseScope(query, { clipboard });
    if (!typed || (scope && scope !== 'files')) return noFiles;
    if (files.query === `${only}|${query}`) return files;
    // Found for other kinds: none of them may be listed meanwhile.
    if (!files.query.startsWith(`${only}|`)) return { ...noFiles, done: false };
    const needle = normalize(text);
    return {
      items: files.items.filter(({ title }) =>
        normalize(title).includes(needle),
      ),
      done: false,
      // Still asked for: the view stays as the next answer comes, rather
      // than blinking out on each keystroke.
      ...(files.access && { access: files.access }),
    };
  }, [files, query, typed, clipboard, only]);

  return {
    apps: typed ? found : suggested,
    files: shownFiles,
    outputs,
    clips,
    fallbacks,
    settings,
  };
}

/** The items that match `text`, as the core orders them (offlane-core's
 *  shared/launcher/rank.ts and src/launcher/ordered.ts): the page's tools
 *  and commands and main's apps, ranked by the same rule and merged by
 *  score, lifted by what was used often and lately, and what this query led
 *  to before; then the apps on top (appsFirst). With a scope, only main's
 *  apps, or none. */
export function useSearch(
  { scope, text }: { scope: Scope | null; text: string },
  items: readonly LauncherItem[],
  learnt: Learnt,
  fromMain: ScoredItem[],
  /** How strictly what is typed is matched (Settings › Launcher). */
  strictness: Strictness = 'default',
): LauncherItem[] {
  return useMemo(() => {
    const local = scope
      ? []
      : rankScored(
          text,
          items,
          { ...learnt, now: Date.now(), strictness },
          MAX_RESULTS,
        );
    return appsFirst(
      [...local, ...(scope && scope !== 'apps' ? [] : fromMain)]
        .sort(byScore)
        .slice(0, MAX_RESULTS)
        .map(({ item }) => item),
    );
  }, [scope, text, items, learnt, fromMain, strictness]);
}

/**
 * What to show before anything is typed: the items used most (frecency),
 * main's apps among them, with room kept at the end for tools that can run
 * (`tools`, best first) until use has put two there (mixSuggestions); then
 * `defaults` not already among them, up to 5. Main fills the list with apps
 * from the start, so the defaults show only where there are no apps.
 */
export function useSuggestions(
  items: readonly LauncherItem[],
  learnt: Learnt,
  tools: readonly LauncherItem[],
  defaults: LauncherItem[],
  fromMain: ScoredItem[],
): LauncherItem[] {
  return useMemo(() => {
    const local = suggestScored(
      items,
      learnt.frecency,
      Date.now(),
      SUGGESTIONS,
    );
    const used = [...local, ...fromMain]
      .sort((a, b) => b.score - a.score || byScore(a, b))
      .map(({ item }) => item);
    return mixSuggestions(used, tools, defaults);
  }, [items, learnt, tools, defaults, fromMain]);
}
