// SPDX-License-Identifier: GPL-3.0-or-later
// What a form's placeholder menu offers to put in a link or a snippet's
// text, and what each is called there. Apart from the page, so the tests can
// check that each is one the core fills. No Electron, Node or React imports.

export interface Placeholder {
  value: string;
  label: string;
}

/** The parts of the tab in front in the browser in front: its address, as
 *  the core gives it when no part is said, then its title and its domain. */
const BROWSER_TAB: readonly Placeholder[] = [
  { value: '{browser-tab}', label: 'Browser Tab Address' },
  { value: '{browser-tab part="title"}', label: 'Browser Tab Title' },
  { value: '{browser-tab part="domain"}', label: 'Browser Tab Domain' },
];

/** When it is now, in each of its forms. */
const WHEN: readonly Placeholder[] = [
  { value: '{date}', label: 'Date' },
  { value: '{time}', label: 'Time' },
  { value: '{datetime}', label: 'Date and Time' },
  { value: '{uuid}', label: 'Unique ID' },
];

/** What can be put in a link, and what each becomes. */
export const LINK_PLACEHOLDERS: readonly Placeholder[] = [
  { value: '{query}', label: 'Query' },
  { value: '{argument name=""}', label: 'Argument' },
  { value: '{clipboard}', label: 'Copied Text' },
  ...BROWSER_TAB,
  ...WHEN,
];

/** And what can be put in a snippet's text. */
export const TEXT_PLACEHOLDERS: readonly Placeholder[] = [
  { value: '{clipboard}', label: 'Copied Text' },
  { value: '{selection}', label: 'Selected Text' },
  ...BROWSER_TAB,
  { value: '{cursor}', label: 'Cursor Position' },
  { value: '{argument name=""}', label: 'Argument' },
  ...WHEN,
];
