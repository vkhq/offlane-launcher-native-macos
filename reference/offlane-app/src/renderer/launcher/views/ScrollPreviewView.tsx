// SPDX-License-Identifier: GPL-3.0-or-later
// A scrolling capture's preview: the long picture so far, growing as the
// person scrolls, in a small window by the top right of the screen. It is
// only looked at: it takes no click and no key, and VoiceOver hears how
// long the capture has grown. Where Offlane can't scroll for the person,
// it says how to let it.
import { useEffect, useState } from 'react';

import { SCROLL_WORDS } from 'offlane-core/shared/capture/scroll';
import type { PreviewView } from '../../../shared/capture/cardScreen';

export function ScrollPreviewView() {
  const [view, setView] = useState<PreviewView | null>(null);

  useEffect(() => window.launcher.onCapturePreview(setView), []);

  if (!view) return null;
  const label =
    view.width > 0
      ? `Scrolling capture so far, ${view.width} × ${view.height}`
      : 'Scrolling capture';
  return (
    <div
      role="img"
      aria-label={label}
      className="flex size-full flex-col gap-launcher-capture-preview-pad p-launcher-capture-preview-pad"
    >
      {view.needsAccess && (
        <p
          role="status"
          className="text-center text-launcher-small text-launcher-ink"
        >
          {SCROLL_WORDS.allowScroll}
        </p>
      )}
      {view.picture && (
        <img
          src={view.picture}
          alt=""
          draggable={false}
          className="min-h-0 w-full flex-1 rounded-launcher-capture-css squircle object-contain object-bottom"
        />
      )}
    </div>
  );
}
