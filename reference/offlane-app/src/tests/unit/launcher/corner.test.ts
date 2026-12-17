// The panel's window takes the launcher's continuous corner where its
// native part can draw it, and keeps the system's where it can't.
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, test } from 'node:test';

import {
  canRoundCorners,
  keepInactive,
  setContinuousCorners,
  type WindowAppearance,
} from '../../../main/launcher/screen/appearance';
import { PANEL_RADIUS } from '../../../shared/launcher/size';

const handle = Buffer.alloc(8);
const window = { getNativeWindowHandle: () => handle };

describe('the panel’s corner', () => {
  test('is the launcher’s panel radius', () => {
    const css = readFileSync(
      path.join(import.meta.dirname, '../../../renderer/launcher/launcher.css'),
      'utf8',
    );
    assert.match(css, /--radius-launcher-panel: 26\.5px;/);
    assert.equal(PANEL_RADIUS, 26.5);
  });

  test('is set through the native part, with the window and radius', () => {
    const calls: [Buffer, number][] = [];
    const native: WindowAppearance = {
      setDark: () => true,
      setCorner: (given, radius) => {
        calls.push([given, radius]);
        return true;
      },
    };
    assert.equal(canRoundCorners(native), true);
    assert.equal(setContinuousCorners(window, PANEL_RADIUS, native), true);
    assert.deepEqual(calls, [[handle, 26.5]]);
  });

  test('is left to the system by a native part built before it', () => {
    const older: WindowAppearance = { setDark: () => true };
    assert.equal(canRoundCorners(older), false);
    assert.equal(setContinuousCorners(window, PANEL_RADIUS, older), false);
    assert.equal(canRoundCorners(null), false);
    assert.equal(setContinuousCorners(window, PANEL_RADIUS, null), false);
  });

  test('doesn’t stop the panel when the native part fails', () => {
    const failing: WindowAppearance = {
      setDark: () => true,
      setCorner: () => {
        throw new Error('no window');
      },
    };
    const warn = console.warn;
    console.warn = () => {};
    try {
      assert.equal(setContinuousCorners(window, PANEL_RADIUS, failing), false);
    } finally {
      console.warn = warn;
    }
  });
});

describe('a panel clicked', () => {
  test('is kept from bringing Offlane forward, through the native part', () => {
    const asked: Buffer[] = [];
    const native: WindowAppearance = {
      setDark: () => true,
      keepInactive: (given) => {
        asked.push(given);
        return true;
      },
    };
    assert.equal(keepInactive(window, native), true);
    assert.deepEqual(asked, [handle]);
  });

  test('works as before without that part', () => {
    assert.equal(keepInactive(window, { setDark: () => true }), false);
    assert.equal(keepInactive(window, null), false);
  });

  test('every panel is', () => {
    const main = path.join(import.meta.dirname, '../../../main');
    const files = readdirSync(main, { recursive: true, encoding: 'utf8' });
    let panels = 0;
    for (const file of files.filter((one) => one.endsWith('.ts'))) {
      const source = readFileSync(path.join(main, file), 'utf8');
      const made = source.match(/type: 'panel'/g)?.length ?? 0;
      const kept = source.match(/^ *keepInactive\(\w+\);$/gm)?.length ?? 0;
      panels += made;
      assert.equal(kept, made, file);
    }
    assert.ok(panels >= 7);
  });
});
