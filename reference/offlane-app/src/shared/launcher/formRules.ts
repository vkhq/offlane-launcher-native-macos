// What a form's page decides for itself: what of a form is kept while another
// screen is over it, and where a menu of choices is ruled. No Electron, Node
// or React imports, so the launcher page and the unit tests load it.
import type { FormField, FormValues } from 'offlane-core/shared/launcher/views';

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
