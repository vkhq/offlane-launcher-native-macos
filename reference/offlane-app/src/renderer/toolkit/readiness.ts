// Tools that can't run yet ("Coming soon"), as every list of tools in the
// window shows them. Which are ready is the launcher's one notion of it
// (readyToolIds). Plain logic, no React, so the unit tests load it.
import {
  type EngineOffer,
  firstEngine,
  shortReason,
} from 'offlane-core/shared/engines';
import type { MacView } from 'offlane-core/shared/helper/reasons';
import type { CantRun } from 'offlane-core/shared/launcher/cantRun';
import {
  type EngineFiles,
  runToolkits,
  toolkitsForRun,
} from 'offlane-core/shared/media/engines';
import {
  type FileToolkits,
  type ToolkitId,
  toolkitIds,
  toolkitsForFiles,
} from 'offlane-core/shared/toolkits';

/** A tool in a list, and whether it is shown as coming soon. */
export type Listed<T> = { tool: T; soon: boolean };

/**
 * `tools` with those not ready marked, after the ready ones, each keeping
 * its order. While which are ready isn't known (`ready` null), nothing is
 * marked or moved, so a list never jumps about as the app starts.
 */
export function soonLast<T extends { id: string }>(
  tools: readonly T[],
  ready: ReadonlySet<string> | null,
): Listed<T>[] {
  const listed = tools.map((tool) => ({
    tool,
    soon: ready !== null && !ready.has(tool.id),
  }));
  return [
    ...listed.filter((entry) => !entry.soon),
    ...listed.filter((entry) => entry.soon),
  ];
}

/** Only the ready ones; all of them while that isn't known. */
export const readyOnly = <T extends { id: string }>(
  tools: readonly T[],
  ready: ReadonlySet<string> | null,
) => (ready === null ? [...tools] : tools.filter((tool) => ready.has(tool.id)));

/** What a page that can't run says, and its button's reason. */
export const notReadyNote = (name: string) =>
  `${name} isn’t ready yet. It’s coming soon.`;

/** The label beside a tool that isn't ready. */
export const COMING_SOON = 'Coming soon';

/**
 * What holds a tool's button, if anything. A tool with no back end yet is
 * coming soon, whatever the Mac; otherwise the Mac's reason, if it can't
 * run here (or isn't known yet). Null when it can run.
 */
export function heldBy<R>(
  name: string,
  soon: boolean,
  reason: R | null,
): { kind: 'soon'; note: string } | { kind: 'mac'; reason: R } | null {
  if (soon) return { kind: 'soon', note: notReadyNote(name) };
  return reason ? { kind: 'mac', reason } : null;
}

/** Reasons that say only that the Mac hasn't been asked yet, or couldn't
 *  be: nothing is known to be missing, so no list marks a tool for them. */
const NOT_KNOWN = new Set(['checking', 'unknown']);

/**
 * Why no engine of tool `id` can run on this Mac, as the window's lists of
 * tools say it beside the tool: null while any engine can, or could once
 * it is downloaded, and while what the Mac can do isn't known. A tool with
 * an Engine option goes by its `offers`; one without (no offers), by
 * main's reason for it in `view`. Until main has said what the engines are
 * (`offers` null), nothing is said, so a tool with a downloaded engine is
 * never marked for a moment as the app starts.
 */
export function outOfReach(
  id: string,
  offers: readonly EngineOffer[] | null,
  view: MacView | null,
): CantRun | null {
  if (offers === null) return null;
  if (offers.length > 0) {
    if (offers.some((offer) => offer.ready || offer.download !== null)) {
      return null;
    }
    const mac = offers.find((offer) => offer.kind === 'macos');
    const reason = mac?.reason;
    if (!mac || !reason || NOT_KNOWN.has(reason.code)) return null;
    return { words: reason.words, short: shortReason(mac.area, reason) };
  }
  if (view?.status !== 'known' || !Object.hasOwn(view.reasons, id)) {
    return null;
  }
  const reason = view.reasons[id];
  if (NOT_KNOWN.has(reason.code)) return null;
  // Without an area, a version is said as "a newer macOS"; the words in
  // full name it.
  return { words: reason.words, short: shortReason('media', reason) };
}

/** No files: what a tool needs before it is given any. */
const noFiles: EngineFiles = { inputs: [], attachments: {} };

/**
 * The toolkits a tool's page, and the lists of tools, say it needs, of
 * those its manifest `requires`: all of them for a tool with no Engine
 * option (no `offers`); for one with, only those the engine it would first
 * run on uses (see toolkitsForRun), so a tool macOS's engine runs needs
 * none. While the Mac is still being asked, none for macOS's, so nothing
 * flashes as the app starts. A page then says what the engine chosen for
 * its files needs.
 */
export function pageToolkits(
  requires: readonly ToolkitId[],
  offers: readonly EngineOffer[],
): ToolkitId[] {
  if (offers.length === 0) return [...requires];
  const first = firstEngine(offers);
  if (first?.kind === 'macos' && first.reason?.code === 'checking') {
    return runToolkits(requires, first, noFiles);
  }
  return toolkitsForRun(requires, first, noFiles, offers);
}

/**
 * The toolkits a run on the files called `names` needs: those of the
 * engine it would run on (`engine`, see toolkitsForRun) and those its
 * manifest needs for some of these files alone (`requiresFor`, see
 * toolkitsForFiles), each once, in the order toolkits are listed. Convert
 * to PDF needs the Documents toolkit for a Word file, and none for
 * Markdown.
 */
export function neededToolkits(
  engine: readonly ToolkitId[],
  requiresFor: FileToolkits | undefined,
  names: readonly string[],
): ToolkitId[] {
  const files = toolkitsForFiles(requiresFor, names);
  return toolkitIds.filter((id) => engine.includes(id) || files.includes(id));
}

/** Of the files called `names`, those that need one of `missing`, by
 *  their tool's `requiresFor`. */
export const filesNeeding = (
  requiresFor: FileToolkits | undefined,
  names: readonly string[],
  missing: readonly ToolkitId[],
): string[] =>
  names.filter((name) =>
    toolkitsForFiles(requiresFor, [name]).some((id) => missing.includes(id)),
  );

/**
 * What a page says of the toolkits it needs and hasn't (by name): that
 * "this" needs them, or, when only some of its files do (`files`, of
 * `total`), which, and that the rest run without them once those are
 * taken out, as a run with any of them in is refused.
 */
export function toolkitNeededWords(
  names: readonly string[],
  files: readonly string[] = [],
  total = 0,
): string {
  const many = names.length > 1;
  const toolkits = `the ${names.join(' and ')} toolkit${many ? 's' : ''}`;
  if (files.length === 0 || files.length >= total) {
    return `This needs ${toolkits}.`;
  }
  const [first] = files;
  const rest = `run the rest without ${many ? 'them' : 'it'}`;
  return files.length === 1
    ? `“${first}” needs ${toolkits}. Take it out to ${rest}.`
    : `“${first}” and ${files.length - 1} more need ${toolkits}. Take them out to ${rest}.`;
}
