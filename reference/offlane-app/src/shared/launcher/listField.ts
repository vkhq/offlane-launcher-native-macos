// SPDX-License-Identifier: GPL-3.0-or-later
// A list view's field, where main searches the view: when main is asked
// for the rows, and what the field shows of text it was handed. Apart from
// the page, so both can be tested. No Electron, Node or React imports.
import type { ListView } from 'offlane-core/shared/launcher/views';

/** What a list view opens with: the text in its field, and its filter. */
type Opened = Pick<ListView, 'search' | 'query' | 'filter'>;

/**
 * Whether main is asked for a view's rows now. As a view opens it isn't:
 * main sent the rows for what the field and filter then hold, and changes
 * them itself. Once either has changed, main is asked, and from then on at
 * every change, back to how the view opened too: main may be working on
 * what was typed (a translation, a search of files), and must hear that
 * it has gone.
 */
export function asksMain(
  view: Opened,
  query: string,
  filter: string | undefined,
  asked: boolean,
): boolean {
  if (view.search !== 'main') return false;
  return asked || query !== (view.query ?? '') || filter !== view.filter?.value;
}

/**
 * What a one-line field shows of text that may have line breaks: text that
 * was selected in another app, or a translation of it. Each break shows as
 * a space, since the field would otherwise drop it and join the words on
 * either side. The text itself keeps its lines until the person changes it.
 */
export const fieldText = (text: string): string =>
  text.replace(/\r\n|[\r\n\u2028\u2029]/g, ' ');
