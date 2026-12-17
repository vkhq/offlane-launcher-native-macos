// Whether files dropped, browsed or opened in a tool are of a kind it takes,
// what to say of those that aren't, and where they could go instead. No
// Electron, Node or React import, so the unit tests load it.
import type { ExternalToolId } from 'offlane-core/shared/externalTools';
import {
  FILE_KINDS,
  type FileKind,
  fileKindOf,
} from 'offlane-core/shared/fileKinds';
import {
  takesExtensions,
  type ToolInfo,
  toolsForKinds,
} from 'offlane-core/shared/launcher/fileTools';
import { fitsTool } from 'offlane-core/shared/launcher/toolFirst';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

/** How many tools a refused file is offered to instead. */
export const OPEN_INSTEAD = 3;

/** A file's extension from its name, lower case, without the dot; '' for
 *  none. */
const extensionOf = (name: string) =>
  /\.([^./\\]+)$/.exec(name)?.[1]?.toLowerCase() ?? '';

/**
 * Splits items into those a tool takes and those it doesn't, by the kind
 * their names say (fileKindOf, which ignores case). A tool that takes any
 * file takes all; so does every tool a file whose kind is unknown, as its
 * handler is the one to decide. A tool that lists `extensions` takes only
 * files with one of them, whatever their kind, as its manifest says.
 * Links (no name) are always taken.
 */
export function splitByKind<T>(
  items: readonly T[],
  nameOf: (item: T) => string | null,
  accepted: readonly FileKind[],
  extensions?: readonly string[],
): { accepted: T[]; refused: T[] } {
  const takes = (item: T) => {
    const name = nameOf(item);
    if (name === null) return true;
    if (extensions) return extensions.includes(extensionOf(name));
    if (accepted.includes('file')) return true;
    const kind = fileKindOf(name);
    return kind === 'file' || accepted.includes(kind);
  };
  return {
    accepted: items.filter(takes),
    refused: items.filter((item) => !takes(item)),
  };
}

const KIND_WORDS: Record<FileKind, { one: string; many: string }> = {
  video: { one: 'a video', many: 'videos' },
  audio: { one: 'a sound file', many: 'sound files' },
  image: { one: 'an image', many: 'images' },
  pdf: { one: 'a PDF', many: 'PDFs' },
  document: { one: 'a document', many: 'documents' },
  file: { one: 'a file', many: 'files' },
};

/** "videos", "sound files and videos". */
const kindsInWords = (kinds: readonly FileKind[]) => {
  const words = [...new Set(kinds)].map((kind) => KIND_WORDS[kind].many);
  return words.length < 2
    ? (words[0] ?? 'files')
    : `${words.slice(0, -1).join(', ')} and ${words.at(-1)}`;
};

/**
 * What is said of files a tool refused (`refused`, by name), when `added`
 * others were taken: "Trim Video takes videos. “notes.pdf” is a PDF.", or,
 * with some taken, "“notes.pdf” was left out: Trim Video takes videos."
 * A tool that takes only some files of its kinds says which in `formats`,
 * its drop zone's words, and a file of its kind it refused is said to be
 * one it doesn't take.
 */
export function refusalNote(
  tool: string,
  accepted: readonly FileKind[],
  refused: readonly string[],
  added: number,
  formats?: string,
): string {
  const takes = `${tool} takes ${formats ?? kindsInWords(accepted)}`;
  const [first] = refused;
  if (added > 0) {
    const what =
      refused.length === 1 ? `“${first}” was` : `${refused.length} files were`;
    return `${what} left out: ${takes}.`;
  }
  // Refused for what it is, not its kind: saying its kind would say
  // nothing, as the tool takes that kind.
  if (
    formats !== undefined &&
    refused.every((name) => accepted.includes(fileKindOf(name)))
  ) {
    return refused.length === 1
      ? `${takes}, but not “${first}”.`
      : `${takes}, but none of these ${refused.length} files.`;
  }
  if (refused.length === 1) {
    return `${takes}. “${first}” is ${KIND_WORDS[fileKindOf(first)].one}.`;
  }
  const kinds = new Set(refused.map(fileKindOf));
  const [kind] = kinds;
  return kinds.size === 1
    ? `${takes}. These ${refused.length} files are ${KIND_WORDS[kind].many}.`
    : `${takes}. None of these ${refused.length} files is.`;
}

/**
 * The tools refused files could be opened in instead: ready ones (`ready`)
 * made for their kind (not for any file) that take them all, other than
 * the tool that refused them, by name; at most OPEN_INSTEAD.
 */
export function openInstead(
  refused: readonly string[],
  tools: Iterable<ToolInfo>,
  ready: ReadonlySet<string>,
  enabledExternal: readonly ExternalToolId[],
  refusedBy: string,
): ToolInfo[] {
  if (refused.length === 0) return [];
  // With their names, so a tool that reads documents is offered only for
  // those it can read, and one that takes some extensions only for those.
  return toolsForKinds(
    refused.map(fileKindOf),
    [...tools].filter(({ id }) => ready.has(id) && id !== refusedBy),
    enabledExternal,
    {},
    0,
    refused,
  )
    .filter(({ accepts }) => !accepts.includes('file'))
    .slice(0, OPEN_INSTEAD);
}

/**
 * The kinds of file to look for, for a tool picked first in the launcher:
 * every kind for a tool that takes any file, else those it takes, and, for
 * a tool that lists its extensions, the kinds those are, as it takes a file
 * of another kind named as one of them (JSON, to Convert Spreadsheet).
 */
export function kindsToPick(
  accepts: readonly FileKind[],
  extensions?: readonly string[],
): readonly FileKind[] {
  if (accepts.includes('file')) return FILE_KINDS;
  const named = (extensions ?? []).map((ext) => fileKindOf(`.${ext}`));
  return [...new Set([...accepts, ...named])];
}

/**
 * Whether a row found is a file the tool picked first takes: a file, of
 * one of its kinds (`kinds`, see kindsToPick), and, for a tool that lists
 * its `extensions`, named with one of them, as main would refuse it else.
 */
export function fitsPicked(
  item: Pick<LauncherItem, 'source' | 'kind' | 'folder' | 'title'>,
  kinds: readonly FileKind[],
  extensions?: readonly string[],
): boolean {
  return (
    fitsTool(item, kinds) &&
    (!extensions ||
      takesExtensions([item.kind ?? 'file'], [item.title], extensions))
  );
}
