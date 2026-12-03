import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import {
  DragPhase,
  type DragStep,
  DragWatch,
  DROP_GRACE_MS,
} from '../../shared/launcher/dragPhase';

/** What it says of each look: [buttons, drag count], the first as the panel
 *  lost the keys. Those without a note are as macOS 27 gave them. */
const steps = (blur: [number, number], ...looks: [number, number][]) => {
  const phase = new DragPhase({ buttons: blur[0], dragCount: blur[1] });
  return looks.map(
    ([buttons, dragCount]): DragStep => phase.look({ buttons, dragCount }),
  );
};

test('a file dragged from Finder onto the panel', () => {
  assert.deepEqual(steps([1, 188], [1, 188], [1, 189], [1, 189], [0, 189]), [
    'wait',
    'dragging',
    'dragging',
    'ended',
  ]);
});

test('a picture from a web page, which counts twice', () => {
  assert.deepEqual(steps([1, 195], [1, 195], [1, 196], [1, 197], [0, 197]), [
    'wait',
    'dragging',
    'dragging',
    'ended',
  ]);
});

test('a click elsewhere hides it', () => {
  assert.deepEqual(steps([1, 189], [0, 189]), ['hide']);
});

test('text selected in another app hides it, once let go', () => {
  assert.deepEqual(steps([1, 195], [1, 195], [1, 195], [0, 195]), [
    'wait',
    'wait',
    'hide',
  ]);
});

test('a drag cancelled with Esc ends as the button comes up', () => {
  assert.deepEqual(steps([1, 193], [1, 193], [1, 194], [1, 194], [0, 194]), [
    'wait',
    'dragging',
    'dragging',
    'ended',
  ]);
});

test('another app coming forward, no button down, hides it', () => {
  assert.deepEqual(steps([0, 189], [0, 189], [1, 190]), ['hide', 'hide']);
});

test('a button other than the left is no drag', () => {
  assert.deepEqual(steps([2, 5], [2, 5]), ['hide']);
});

test('a drag and its end between two looks is seen', () => {
  assert.deepEqual(steps([1, 5], [0, 6]), ['ended']);
});

test('what it ended as stands, whatever comes after', () => {
  assert.deepEqual(steps([1, 5], [0, 5], [1, 6], [0, 7]), [
    'hide',
    'hide',
    'hide',
  ]);
});

describe('staying for a drag', () => {
  const at = (buttons: number, dragCount: number, ms: number) => ({
    buttons,
    dragCount,
    ms,
  });

  test('a click, or text selected: goes as the button comes up', () => {
    const watch = new DragWatch({ buttons: 1, dragCount: 4 });
    assert.equal(watch.tick(at(1, 4, 50)), 'stay');
    assert.equal(watch.tick(at(0, 4, 100)), 'hide');
  });

  test('a drag: stays, and a moment after it ends, for its drop', () => {
    const watch = new DragWatch({ buttons: 1, dragCount: 4 });
    assert.equal(watch.tick(at(1, 5, 400)), 'stay');
    assert.equal(watch.tick(at(0, 5, 900)), 'stay');
    assert.equal(watch.tick(at(0, 5, 900 + DROP_GRACE_MS - 1)), 'stay');
    assert.equal(watch.tick(at(0, 5, 900 + DROP_GRACE_MS)), 'hide');
  });

  test('no button down, as with ⌘Tab: at once', () => {
    const watch = new DragWatch({ buttons: 0, dragCount: 4 });
    assert.equal(watch.tick(at(0, 4, 0)), 'hide');
  });
});
