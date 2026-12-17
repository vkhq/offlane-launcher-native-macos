// What a form's page decides for itself: what of a form is kept while another
// screen is over it, where a menu of choices is ruled, and which key sends it
// again when main asks for that. No Electron, Node or React imports, so the
// launcher page and the unit tests load it.
import type { KeyPress } from 'offlane-core/shared/launcher/moveKeys';
import type { FormField, FormValues } from 'offlane-core/shared/launcher/views';

/** What sending a form came to: what is wrong with it, by field, and
 *  whether main asks for it to be sent again before it does it. */
export interface FormAnswer {
  errors: Record<string, string>;
  again?: boolean;
}

/**
 * Whether a key press sends a form again that main asked to have sent again
 * before it does something that can't be undone, such as moving old
 * screenshots to the Trash. Its question says "↵ again", so a plain ↵ does
 * it, whichever field has the keys: a menu of choices would otherwise take
 * that ↵ to open itself. Only while the question stands; ⌘↵ sends a form
 * at any time, and goes on doing so.
 */
export const sendsAgain = (press: KeyPress, asked: boolean): boolean =>
  asked &&
  press.key === 'Enter' &&
  !press.metaKey &&
  !press.ctrlKey &&
  !press.altKey &&
  !press.shiftKey;

/**
 * What is kept of a form while another screen is open over it, to fill it
 * in again when that one closes. A password isn't: it is left empty, so that
 * once it has been sent the page holds it nowhere, and it is typed again by
 * whoever comes back to the form.
 */
export function valuesToKeep(
  fields: readonly FormField[],
  values: FormValues,
): FormValues {
  const secret = new Set(
    fields.flatMap((field) =>
      field.kind === 'text' && field.secret ? [field.id] : [],
    ),
  );
  if (secret.size === 0) return values;
  return Object.fromEntries(
    Object.entries(values).map(([id, value]) => [
      id,
      secret.has(id) ? '' : value,
    ]),
  );
}

/**
 * Whether a form is a list of ticks: it has fields, and every one is a
 * checkbox. Such a form is drawn as rows across the whole panel, each with
 * its tick first and its name beside it, and not with each name in the
 * labels' column. What is ticked there is often named by a path ("~/Library/
 * Caches/…" of an app being removed) or an app's long name, which that
 * narrow column can't hold.
 */
export const isTickList = (fields: readonly FormField[]): boolean =>
  fields.length > 0 && fields.every(({ kind }) => kind === 'checkbox');

/** The ticks a project's form ends with, by the ids the core gives them:
 *  each app, document, file and tab it opens, each browser to allow, and
 *  where its windows are. */
const LISTED_TICK = /^(?:(?:app|doc|file|tab|allow):.+|windows)$/;

/**
 * Where the list of ticks that ends a project's form starts, after its
 * other fields; -1 where the form has none. Made, changed or saved from
 * what is open, a project's form ticks each app, document and tab to open:
 * those are drawn as a list of ticks across the panel, as a form of ticks
 * alone is, since a tab's title or a document's name can't be held in the
 * labels' column. Every other form is drawn as it was.
 */
export function listedTicksFrom(fields: readonly FormField[]): number {
  let at = fields.length;
  while (
    at > 0 &&
    fields[at - 1].kind === 'checkbox' &&
    LISTED_TICK.test(fields[at - 1].id)
  ) {
    at -= 1;
  }
  return at > 0 && at < fields.length ? at : -1;
}

/**
 * Whether a rule is drawn under the choice at `index`. A note sets a choice
 * apart ("Default"), and the rule ends those set apart: so it follows the
 * last of them, where one without a note comes next. Where every choice has
 * a note (each backup's size) there is nothing to set apart, and no rule.
 */
export function ruledAfter(
  options: readonly { note?: string }[],
  index: number,
): boolean {
  const next = options[index + 1];
  return Boolean(options[index]?.note) && next !== undefined && !next.note;
}

/** How many rules a menu of these choices has, for its height. */
export const ruleCount = (options: readonly { note?: string }[]): number =>
  options.filter((_option, index) => ruledAfter(options, index)).length;
