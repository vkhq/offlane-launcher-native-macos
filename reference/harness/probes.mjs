// What the reference capture measures. Named probes are the parts the native
// views report with `.probe(name)`; a probe that matches several elements is
// numbered from 0 (`row-0`, `row-1`…). Beside them, every element drawn is
// listed by its path, so anything else can be looked up later.

/** [name, selector, every match?] */
export const PROBES = [
  // The search row.
  ['search-row', 'label:has(> input[aria-label="Search Offlane"])'],
  ['glyph', 'label:has(> input[aria-label="Search Offlane"]) > svg'],
  ['field', 'input[aria-label="Search Offlane"]'],
  ['pin', 'button[aria-label="Keep Launcher Open"]'],
  // What is held, as its chip before the field (HeldChip.tsx).
  ['held-chip', 'span.h-launcher-chip.bg-launcher-bar'],
  // The results.
  ['scroller', 'div.overflow-y-auto:has(> #launcher-results), div.overflow-y-auto:has(> p)'],
  ['list', '#launcher-results'],
  ['heading', '#launcher-results [role=group] > p', true],
  ['row', '#launcher-results [role=option]', true],
  ['row-icon', '#launcher-results [role=option] > :first-child', true],
  ['row-kind', '#launcher-results [role=option] > :last-child', true],
  // A calculation drawn as a card: each half's text, the pill naming its
  // unit, and the circle with the arrow between the halves.
  ['calc-text', '#launcher-results [role=option] span.font-semibold.truncate', true],
  ['calc-name', '#launcher-results [role=option] span.h-launcher-calc-name', true],
  ['calc-arrow', '#launcher-results [role=option] span.size-launcher-calc-arrow', true],
  ['note', 'div.overflow-y-auto > p', true],
  // The view that asks for access to files (FileAccess.tsx).
  ['access-title', 'section[aria-labelledby] > h2'],
  ['access-button', 'section[aria-labelledby] button', true],
  ['access-note', 'section[aria-labelledby] > p[role=status]'],
  // The footer.
  ['said', 'span[role=status] > span'],
  ['footer-actions', 'div.absolute.bottom-0 > div.rounded-launcher-pill-css:not(:has(> span.truncate:only-child))'],
  ['keycap', 'kbd.size-launcher-keycap', true],
  // The ⌘K panel.
  // The panel itself, not a row's own menu open beside it.
  ['action-panel', 'div.w-launcher-menu:has([role=menu][aria-label^="Actions for"])'],
  ['action-title', 'div.w-launcher-menu > p[aria-hidden]'],
  ['action-heading', '[role=menu] [role=group] > p', true],
  ['action-row', '[role=menu][aria-label^="Actions for"] [role=menuitem]:not([aria-disabled])', true],
  ['action-subpanel', 'div.w-launcher-menu:has(> #launcher-subactions)'],
  ['action-subrow', '#launcher-subactions [role=menuitem]', true],
  ['action-filter', 'input[aria-label="Filter Actions"]'],
  // Views.
  ['view-header', 'div.h-16:has(> button[aria-label="Back"])'],
  ['back', 'button[aria-label="Back"]'],
  ['view-field', 'div.h-16 > input'],
  ['view-filter', 'button[aria-haspopup]'],
  ['form-label', 'label.text-right, form label', true],
  ['form-field', 'form div.bg-launcher-field, form input[type=checkbox]', true],
  // Contact sheets.
  ['cell', '[data-cell]', true],
  // Settings › Launcher.
  ['settings-section', '#settings-pane section, #settings-pane > div > div', true],
];

/** In a dropdown's own menu window. */
export const MENU_PROBES = [
  ['menu-search', 'input[role=combobox]'],
  ['menu-list', '[role=listbox]'],
  ['menu-row', '[role=listbox] [role=option]', true],
];

/**
 * Runs in the page: the named probes and every element drawn, with what
 * the native side must match. Self-contained, as Playwright sends it as
 * source.
 */
export function geometry(probes) {
  const round = (n) => Math.round(n * 100) / 100;
  const STYLE = [
    'font-family',
    'font-size',
    'font-weight',
    'line-height',
    'letter-spacing',
    'color',
    'background-color',
    'background-image',
    'border-top-width',
    'border-top-color',
    'border-top-left-radius',
    'opacity',
    'box-shadow',
    'text-align',
  ];
  const DEFAULTS = {
    'background-color': 'rgba(0, 0, 0, 0)',
    'background-image': 'none',
    'border-top-width': '0px',
    'border-top-left-radius': '0px',
    opacity: '1',
    'box-shadow': 'none',
    'letter-spacing': 'normal',
    'text-align': 'start',
  };
  const describe = (el) => {
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    const style = {};
    for (const p of STYLE) {
      const v = cs.getPropertyValue(p);
      if (DEFAULTS[p] !== v) style[p] = v;
    }
    if (style['border-top-width'] === undefined) delete style['border-top-color'];
    // The element's own text, not its children's.
    const text = [...el.childNodes]
      .filter((n) => n.nodeType === Node.TEXT_NODE)
      .map((n) => n.textContent)
      .join('')
      .trim();
    const out = {
      tag: el.tagName.toLowerCase(),
      rect: { x: round(r.x), y: round(r.y), w: round(r.width), h: round(r.height) },
      style,
    };
    if (text) out.text = text;
    if (el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement) {
      out.value = el.value;
      if (el.placeholder) out.placeholder = el.placeholder;
    }
    for (const a of ['role', 'aria-label', 'aria-selected', 'aria-disabled', 'data-item', 'data-cell']) {
      const v = el.getAttribute(a);
      if (v !== null) out[a] = v;
    }
    return out;
  };

  const named = {};
  for (const [name, selector, all] of probes) {
    const found = [...document.querySelectorAll(selector)].filter((el) => {
      const r = el.getBoundingClientRect();
      return r.width > 0 && r.height > 0;
    });
    if (all) found.forEach((el, i) => (named[`${name}-${i}`] = describe(el)));
    else if (found[0]) named[name] = describe(found[0]);
  }

  const elements = [];
  const walk = (el, path) => {
    const r = el.getBoundingClientRect();
    if (r.width > 0 && r.height > 0 && getComputedStyle(el).visibility !== 'hidden') {
      elements.push({ path, ...describe(el) });
    }
    const counts = {};
    for (const child of el.children) {
      const tag = child.tagName.toLowerCase();
      counts[tag] = (counts[tag] ?? 0) + 1;
      walk(child, `${path}/${tag}[${counts[tag]}]`);
    }
  };
  walk(document.body, 'body');
  return { named, elements };
}
