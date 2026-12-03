// Contact sheets of the launcher's art, drawn by the reference's own
// components: #tiles is every row picture (RowIcon) and #icons every line
// icon (components/icons.tsx) and ⌘K glyph (ActionGlyph), each in the order
// art.json lists them, one to a 30-point cell from (16, 16), 23 to a line.
// The native sheet draws the same cells from art.json. #blank is nothing at
// all: the panel's tint alone.
import { createRoot } from 'react-dom/client';

import art from '../../../Sources/LauncherApp/Resources/art.json';
import * as icons from '../../offlane-app/src/renderer/components/icons';
import { ActionGlyph } from '../../offlane-app/src/renderer/launcher/ActionGlyph';
import { RowIcon } from '../../offlane-app/src/renderer/launcher/RowIcon';
import * as rowArt from '../../offlane-app/src/renderer/launcher/rowArt';
import type { ActionId } from '../../offlane-app/src/shared/launcher/types';

export const CELL = 30;
export const ORIGIN = 16;
export const PER_LINE = 23;

/** art.json's row groups, by the rowArt.ts export each comes from. */
const GROUPS: Record<string, Record<string, rowArt.RowArt>> = {
  command: rowArt.commandArt,
  fallback: rowArt.fallbackArt,
  file: rowArt.fileArt,
  folder: { folder: rowArt.folderArt },
  heldFile: rowArt.heldFileArt,
  other: rowArt.otherArt as Record<string, rowArt.RowArt>,
  tool: rowArt.toolArt,
};

function Sheet({ cells }: { cells: { key: string; node: React.ReactNode }[] }) {
  return (
    <div className="relative h-screen">
      {cells.map(({ key, node }, i) => (
        <div
          key={key}
          data-cell={key}
          className="absolute flex items-center justify-center text-white"
          style={{
            left: ORIGIN + (i % PER_LINE) * CELL,
            top: ORIGIN + Math.floor(i / PER_LINE) * CELL,
            width: CELL,
            height: CELL,
          }}
        >
          {node}
        </div>
      ))}
    </div>
  );
}

const tiles = Object.entries(art.rows).flatMap(([group, rows]) =>
  Object.keys(rows).map((key) => ({
    key: `${group}/${key}`,
    node: <RowIcon art={GROUPS[group][key]} />,
  })),
);

const lineIcons = [
  ...Object.keys(art.icons.set).map((name) => {
    const Icon = (icons as unknown as Record<string, icons.AppIcon>)[name];
    return { key: `icon/${name}`, node: <Icon size={16} /> };
  }),
  ...Object.keys(art.glyphs.paths).map((id) => ({
    key: `glyph/${id}`,
    node: <ActionGlyph id={id as ActionId} />,
  })),
];

const sheets: Record<string, React.ReactNode> = {
  '#tiles': <Sheet cells={tiles} />,
  '#icons': <Sheet cells={lineIcons} />,
  // Nothing on the panel: its tint over the backdrop, the plainest state.
  '#blank': <div data-sheet="blank" className="h-screen" />,
};

createRoot(document.getElementById('root')!).render(sheets[window.location.hash]);
