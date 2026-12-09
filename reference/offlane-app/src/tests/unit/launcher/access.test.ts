// What VoiceOver is told about the launcher's list, its ⌘K menu and its
// forms, and what the menu's keys do. The parts are drawn to markup, as the
// page would draw them before any effect runs.
import assert from 'node:assert/strict';
import Module, { createRequire } from 'node:module';
import { describe, test } from 'node:test';

import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';

import { menuKey, typeSelect } from '../../../shared/launcher/menuKeys';
import { DEFAULT_MOVE_KEYS } from 'offlane-core/shared/launcher/moveKeys';
import type { ActionDescriptor } from 'offlane-core/shared/launcher/types';

const require = createRequire(import.meta.filename);

// The tools' list is gathered by the page's bundler, which isn't here, and
// none of these parts needs a tool: they are drawn with none.
const toolsPath = require.resolve('../../../renderer/launcher/providers/tools');
const noTools = new Module(toolsPath);
noTools.filename = toolsPath;
noTools.loaded = true;
noTools.exports = { toolEntries: new Map(), toolLaunches: new Map() };
require.cache[toolsPath] = noTools;

const { ActionPanel } =
  require('../../../renderer/launcher/ActionPanel') as typeof import('../../../renderer/launcher/ActionPanel');
const { ResultList } =
  require('../../../renderer/launcher/ResultList') as typeof import('../../../renderer/launcher/ResultList');
const { FormView } =
  require('../../../renderer/launcher/views/FormView') as typeof import('../../../renderer/launcher/views/FormView');

type Props = Record<string, string>;
interface Tag {
  name: string;
  props: Props;
}

/** Every opening tag in some markup, with its attributes. */
function tagsOf(html: string): Tag[] {
  return [...html.matchAll(/<([a-z]+)((?:\s[^>]*?)?)\/?>/g)].map(
    ([, name, rest]) => ({
      name,
      props: Object.fromEntries(
        [...rest.matchAll(/([a-zA-Z-]+)(?:="([^"]*)")?/g)].map(
          ([, key, value]) => [key, value ?? ''],
        ),
      ),
    }),
  );
}

const withRole = (tags: Tag[], role: string) =>
  tags.filter(({ props }) => props.role === role);
const ids = (tags: Tag[]) => new Set(tags.map(({ props }) => props.id));

describe('the ⌘K menu', () => {
  const actions = [
    { id: 'open', title: 'Open', group: 'main', shortcut: '↵' },
    { id: 'reveal', title: 'Show in Finder', group: 'file', shortcut: '⌘⇧F' },
    { id: 'trash', title: 'Move to Trash', group: 'danger', destructive: true },
  ];
  const tags = tagsOf(
    renderToStaticMarkup(
      createElement(ActionPanel, {
        title: 'Report.pdf',
        moveKeys: DEFAULT_MOVE_KEYS,
        actions: actions as never,
        confirming: null,
        onRun: () => {},
        onClose: () => {},
      }),
    ),
  );

  test('is a menu of menu items, in groups named by their headings', () => {
    const [menu] = withRole(tags, 'menu');
    assert.equal(menu.props['aria-label'], 'Actions for Report.pdf');
    assert.equal(withRole(tags, 'option').length, 0);
    assert.equal(withRole(tags, 'listbox').length, 0);
    const items = withRole(tags, 'menuitem');
    assert.equal(items.length, 3);
    assert.deepEqual(
      items.map(({ props }) => props['aria-keyshortcuts']),
      ['Enter', 'Meta+Shift+F', undefined],
    );
    const known = ids(tags);
    for (const group of withRole(tags, 'group')) {
      const named = group.props['aria-labelledby'] ?? group.props['aria-label'];
      if (group.props['aria-labelledby']) {
        assert.ok(known.has(group.props['aria-labelledby']));
      }
      // The first group, the item's own, has no heading, as in macOS menus.
      if (named === undefined) continue;
      assert.ok(named.length > 0);
    }
    assert.ok(withRole(tags, 'group').some((g) => g.props['aria-label']));
  });

  test('has a labelled filter field that points at the selected item', () => {
    const field = tags.find(({ name }) => name === 'input');
    assert.ok(field);
    assert.equal(field.props['aria-label'], 'Filter Actions');
    const [menu] = withRole(tags, 'menu');
    assert.equal(field.props['aria-controls'], menu.props.id);
    const [first] = withRole(tags, 'menuitem');
    assert.equal(field.props['aria-activedescendant'], first.props.id);
  });

  test('a row that holds a sub-menu says so, closed until it is opened', () => {
    const folded = tagsOf(
      renderToStaticMarkup(
        createElement(ActionPanel, {
          title: 'Report.pdf',
          moveKeys: DEFAULT_MOVE_KEYS,
          actions: [
            actions[0],
            {
              id: 'open-in-tool',
              title: 'Open With',
              group: 'tools',
              submenu: [
                { id: 'open-in-tool', title: 'Open in A', group: 'tools' },
                { id: 'open-in-tool', title: 'Open in B', group: 'tools' },
              ],
            },
          ] as never,
          confirming: null,
          onRun: () => {},
          onClose: () => {},
        }),
      ),
    );
    const items = withRole(folded, 'menuitem');
    // The sub-menu's own items aren't there until it opens.
    assert.equal(items.length, 2);
    assert.equal(withRole(folded, 'menu').length, 1);
    assert.equal(items[0].props['aria-haspopup'], undefined);
    assert.equal(items[1].props['aria-haspopup'], 'menu');
    assert.equal(items[1].props['aria-expanded'], 'false');
  });

  test('↑ and ↓ stop at the ends, ↵ runs, Esc and ⌘K close, ⇥ stays', () => {
    const plain = (key: string) => ({ key, metaKey: false });
    const rows = actions as never as ActionDescriptor[];
    const at = (selected: number) => ({ selected, open: false, sub: 0 });
    const step = (key: string, selected: number) => {
      const effect = menuKey(plain(key), at(selected), rows);
      assert.equal(effect?.kind, 'step');
      return effect?.kind === 'step' ? effect.step : assert.fail();
    };
    assert.equal(step('ArrowDown', 0).state.selected, 1);
    assert.equal(step('ArrowDown', 2).state.selected, 2);
    assert.equal(step('ArrowUp', 0).state.selected, 0);
    assert.equal(step('Enter', 1).run?.id, 'reveal');
    assert.equal(step('Escape', 1).close, true);
    assert.deepEqual(menuKey({ key: 'k', metaKey: true }, at(1), rows), {
      kind: 'close',
    });
    assert.deepEqual(menuKey(plain('Tab'), at(1), rows), { kind: 'stay' });
    // With nothing listed, the keys still stay in the menu, and Esc closes.
    assert.deepEqual(menuKey(plain('ArrowUp'), at(0), []), { kind: 'stay' });
    assert.deepEqual(menuKey(plain('Enter'), at(0), []), { kind: 'stay' });
    const none = menuKey(plain('Escape'), at(0), []);
    assert.ok(none?.kind === 'step' && none.step.close);
    // Typed: left to the filter field.
    assert.equal(menuKey(plain('k'), at(1), rows), null);
    assert.equal(menuKey(plain('s'), at(1), rows), null);
  });

  test('typing selects the first item whose name begins with it', () => {
    const titles = ['Open', 'Copy Path', 'Show in Finder', 'Share…'];
    assert.equal(typeSelect(titles, ''), 0);
    assert.equal(typeSelect(titles, 'sh'), 2);
    assert.equal(typeSelect(titles, 'SHA'), 3);
    assert.equal(typeSelect(titles, 'c'), 1);
    // Nothing begins so: the first, which is the best match.
    assert.equal(typeSelect(titles, 'path'), 0);
  });
});

describe('the result list', () => {
  const item = (id: string, title: string) => ({
    id,
    title,
    source: 'snippet',
    actions: ['do'],
  });
  const tags = tagsOf(
    renderToStaticMarkup(
      createElement(ResultList, {
        sections: [
          { heading: 'Suggestions', items: [item('a', 'Alpha') as never] },
          {
            heading: 'Commands',
            items: [item('b', 'Beta'), item('c', 'Gamma')] as never,
          },
        ],
        selected: 1,
        onSelect: () => {},
        onRun: () => {},
      }),
    ),
  );

  test('is a listbox of options, the selected one said so', () => {
    const [list] = withRole(tags, 'listbox');
    assert.equal(list.props.id, 'launcher-results');
    const options = withRole(tags, 'option');
    assert.equal(options.length, 3);
    assert.deepEqual(
      options.map(({ props }) => props['aria-selected']),
      ['false', 'true', 'false'],
    );
    // The search field points at them by these ids.
    assert.deepEqual(
      options.map(({ props }) => props.id),
      ['launcher-result-0', 'launcher-result-1', 'launcher-result-2'],
    );
  });

  test('has each section as a group named by its heading', () => {
    const groups = withRole(tags, 'group');
    assert.equal(groups.length, 2);
    const headings = groups.map(({ props }) =>
      tags.find((tag) => tag.props.id === props['aria-labelledby']),
    );
    for (const heading of headings) {
      assert.ok(heading);
      // Not read as a row of its own.
      assert.equal(heading.props.role, 'presentation');
    }
  });
});

describe('a form', () => {
  const html = renderToStaticMarkup(
    createElement(FormView, {
      viewId: 'view',
      view: {
        type: 'form',
        title: 'Create Quicklink',
        submit: 'Create Quicklink',
        fields: [
          {
            kind: 'text',
            id: 'name',
            label: 'Name',
            value: '',
            required: true,
            hint: 'What it is called',
          },
          { kind: 'text', id: 'note', label: 'Note', value: '' },
          {
            kind: 'dropdown',
            id: 'app',
            label: 'Open With',
            value: 'safari',
            options: [{ value: 'safari', label: 'Safari' }],
          },
          { kind: 'hotkey', id: 'key', label: 'Hotkey', value: '' },
          { kind: 'checkbox', id: 'on', label: 'Enabled', value: true },
        ],
      } as never,
      kept: undefined,
      combo: null,
      toast: null,
      onKeep: () => {},
      onSubmit: async () => ({ errors: {} }),
      onTool: async () => null,
      onBack: () => {},
    }),
  );
  const tags = tagsOf(html);
  const controls = tags.filter(({ props }) => props['data-field']);
  const control = (field: string) =>
    controls.find(({ props }) => props['data-field'] === field)!;
  const known = ids(tags);

  test('gives every field a name', () => {
    const labelled = new Set(
      tags.filter(({ name }) => name === 'label').map(({ props }) => props.for),
    );
    assert.equal(controls.length, 5);
    for (const { props } of controls) {
      assert.ok(labelled.has(props.id), `${props['data-field']} has a label`);
    }
    // A button's own words would be its name otherwise: its label first.
    for (const field of ['app', 'key']) {
      const { props } = control(field);
      assert.deepEqual(props['aria-labelledby'].split(' '), [
        `${props.id}-label`,
        props.id,
      ]);
      assert.ok(known.has(`${props.id}-label`));
    }
  });

  test('says which fields are required', () => {
    assert.equal(control('name').props['aria-required'], 'true');
    assert.equal(control('note').props['aria-required'], undefined);
  });

  test('ties a field to the note under it', () => {
    const described = control('name').props['aria-describedby'];
    assert.ok(described && known.has(described));
    assert.equal(control('note').props['aria-describedby'], undefined);
  });

  test('shows where the keys are with the focus token', () => {
    const boxes = tags.filter(({ props }) =>
      props.class?.includes('rounded-launcher-field-css'),
    );
    assert.ok(boxes.length >= 4);
    for (const box of boxes) {
      assert.match(box.props.class, /ring-launcher-focus/);
    }
    assert.match(
      control('on').props.class,
      /focus-visible:outline-launcher-focus/,
    );
    assert.match(control('app').props.class, /focus:ring-launcher-focus/);
    assert.match(control('key').props.class, /focus:ring-launcher-focus/);
  });

  test('goes from field to field in the order they are shown', () => {
    assert.deepEqual(
      controls.map(({ props }) => props['data-field']),
      ['name', 'note', 'app', 'key', 'on'],
    );
    // Nothing is taken out of the order, or put before it.
    for (const { props } of controls) {
      assert.ok(!props.tabindex || Number(props.tabindex) === 0);
    }
  });
});

describe('a hotkey field while Combo Key runs', () => {
  const draw = (value: string, combo: { shift: boolean } | null) =>
    renderToStaticMarkup(
      createElement(FormView, {
        viewId: 'view',
        view: {
          type: 'form',
          title: 'Set Hotkey',
          submit: 'Save',
          fields: [{ kind: 'hotkey', id: 'key', label: 'Hotkey', value }],
        } as never,
        kept: undefined,
        combo,
        toast: null,
        onKeep: () => {},
        onSubmit: async () => ({ errors: {} }),
        onTool: async () => null,
        onBack: () => {},
      }),
    );
  /** What the field's button holds, markup and all. */
  const button = (html: string) =>
    /<button[^>]*data-field="key"[^>]*>(.*?)<\/button>/.exec(html)?.[1];

  test('writes its modifiers as ✦, and says them in words', () => {
    const inside = button(draw('Control+Alt+Command+L', { shift: false }));
    assert.equal(
      inside,
      '<span aria-hidden="true">✦L</span>' +
        '<span class="sr-only">Control Option Command L</span>',
    );
  });

  test('writes a hotkey as it is while Combo Key is off', () => {
    assert.equal(button(draw('Control+Alt+Command+L', null)), '⌃⌥⌘L');
  });

  test('writes a hotkey without all its modifiers as it is', () => {
    assert.equal(button(draw('Control+Alt+L', { shift: false })), '⌃⌥L');
  });
});
