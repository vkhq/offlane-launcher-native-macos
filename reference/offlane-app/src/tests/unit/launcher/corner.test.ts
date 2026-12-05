// The panel's window takes the launcher's continuous corner where its
// native part can draw it, and keeps the system's where it can't.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, test } from 'node:test';

import {
  canRoundCorners,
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
