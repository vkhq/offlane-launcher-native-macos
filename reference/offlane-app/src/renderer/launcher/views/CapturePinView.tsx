// SPDX-License-Identifier: GPL-3.0-or-later
// A pinned picture's page: the capture, filling a window of its own that
// stays over other windows. Dragging the picture moves the window, and its
// edges resize it in the picture's shape. Its buttons, shown as the
// pointer comes onto it, copy it, save it, open it in Mark Up Image, drag
// it into another app as its file, or unpin it; its menu has the rest.
// Clicked, it has the keys, which are the core's: Esc unpins it.
import { useEffect, useState } from 'react';

import { PIN_KEYS } from 'offlane-core/shared/capture/card';
import {
  ACTION_TITLES,
  keyNameOf,
  PIN_BUTTONS,
  type PinView,
} from '../../../shared/capture/cardScreen';
import { Ellipsis, File } from '../../components/icons';
import { ActionButton, Note, keysOf } from './captureParts';

export function CapturePinView() {
  const [view, setView] = useState<PinView | null>(null);

  useEffect(() => window.launcher.onCapturePin(setView), []);

  const id = view?.id ?? null;
  useEffect(() => {
    if (!id) return;
    const onKey = (event: KeyboardEvent) => {
      const key = keyNameOf(event);
      if (!key) return;
      event.preventDefault();
      window.launcher.captureAct({ do: 'key', id, key });
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [id]);

  if (!view) return null;
  const act = window.launcher.captureAct;
  return (
    <div
      role="group"
      aria-label={`Pinned ${view.label}`}
      onContextMenu={(event) => {
        event.preventDefault();
        act({ do: 'menu', id: view.id });
      }}
      className="group relative size-full window-drag"
    >
      {view.picture && (
        <img
          src={view.picture}
          alt=""
          draggable={false}
          className="size-full object-contain"
        />
      )}
      <div className="absolute inset-x-1 top-1 flex items-center gap-1 opacity-0 group-hover:opacity-100 focus-within:opacity-100">
        {PIN_BUTTONS.map((action) => (
          <ActionButton
            key={action}
            title={ACTION_TITLES[action]}
            label={ACTION_TITLES[action]}
            keys={keysOf(PIN_KEYS, action)}
            onPress={() => act({ do: 'act', id: view.id, action })}
            action={action}
            className="window-no-drag"
          />
        ))}
        <button
          type="button"
          tabIndex={-1}
          draggable
          title={ACTION_TITLES.drag}
          aria-label={ACTION_TITLES.drag}
          onDragStart={(event) => {
            // A drag of the file itself, which main begins.
            event.preventDefault();
            act({ do: 'drag', id: view.id });
          }}
          className="flex size-launcher-card-button shrink-0 items-center justify-center rounded-launcher-card-button-css squircle bg-launcher-tint text-launcher-ink window-no-drag hover:bg-launcher-menu"
        >
          <File aria-hidden size={14} />
        </button>
        <ActionButton
          title="More"
          label={`More for ${view.label}`}
          onPress={() => act({ do: 'menu', id: view.id })}
          className="window-no-drag"
        >
          <Ellipsis aria-hidden size={14} />
        </ActionButton>
        <span className="flex-1" />
        <ActionButton
          title={ACTION_TITLES.unpin}
          label={`${ACTION_TITLES.unpin} ${view.label}`}
          keys={keysOf(PIN_KEYS, 'unpin')}
          onPress={() => act({ do: 'act', id: view.id, action: 'unpin' })}
          action="unpin"
          className="window-no-drag"
        />
      </div>
      {view.note && <Note note={view.note} />}
    </div>
  );
}
