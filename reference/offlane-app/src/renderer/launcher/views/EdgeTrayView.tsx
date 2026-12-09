// SPDX-License-Identifier: GPL-3.0-or-later
// The Top-Edge Tray's page: the files it holds, one row each, with their
// icons and names (never where they are), and a foot to clear it. Files let
// go of on it are handed to main by the preload; a row drags out as its
// file, opens on a double click, and has its menu on a right click. Opened
// from the launcher, it has the keys: ↑↓ move, ↵ opens, ⌫ takes the row
// out and Esc closes it.
import { type DragEvent, useEffect, useRef, useState } from 'react';

import {
  type EdgeTrayRow,
  type EdgeTrayView as Tray,
  trayKeyOf,
} from '../../../shared/launcher/edgeTray';
import { File, X } from '../../components/icons';

/** Whether a drag over the tray carries files. */
const hasFiles = (event: DragEvent) =>
  event.dataTransfer.types.includes('Files');

/** How many files, in words. */
const countOf = (count: number) => `${count} ${count === 1 ? 'File' : 'Files'}`;

function Row({
  row,
  selected,
  onSelect,
}: {
  row: EdgeTrayRow;
  selected: boolean;
  onSelect: () => void;
}) {
  const act = window.launcher.edgeTrayAct;
  return (
    <div
      id={`tray-${row.id}`}
      role="option"
      aria-selected={selected}
      aria-label={row.missing ? `${row.name}, Not Found` : row.name}
      ref={
        selected
          ? (element) => element?.scrollIntoView({ block: 'nearest' })
          : undefined
      }
      draggable={!row.missing || undefined}
      onDragStart={(event) => {
        if (row.missing) return;
        // A drag of the file itself, which main begins.
        event.preventDefault();
        act({ do: 'dragOut', ids: [row.id] });
      }}
      onMouseDown={onSelect}
      onDoubleClick={() => {
        if (!row.missing) act({ do: 'open', id: row.id });
      }}
      onContextMenu={(event) => {
        event.preventDefault();
        onSelect();
        act({ do: 'menu', id: row.id });
      }}
      className={`group flex h-launcher-row items-center gap-3 rounded-launcher-row-css squircle px-3 ${selected ? 'bg-launcher-active' : ''}`}
    >
      {row.icon ? (
        <img
          src={row.icon}
          alt=""
          draggable={false}
          className="size-launcher-app-icon shrink-0 object-contain"
        />
      ) : (
        <File aria-hidden size={18} className="shrink-0 text-launcher-soft" />
      )}
      <p
        className={`min-w-0 flex-1 truncate text-launcher-body ${row.missing ? 'text-launcher-faint' : 'text-launcher-ink'}`}
      >
        {row.name}
      </p>
      {row.missing && (
        <p className="shrink-0 text-launcher-small text-launcher-soft">
          Not Found
        </p>
      )}
      <button
        type="button"
        aria-label={`Remove ${row.name}`}
        title="Remove from Tray"
        onMouseDown={(event) => event.stopPropagation()}
        onClick={() => act({ do: 'remove', ids: [row.id] })}
        className="flex size-launcher-icon-tile shrink-0 items-center justify-center rounded-launcher-button-css squircle text-launcher-soft opacity-0 group-hover:opacity-100 hover:bg-launcher-active focus-visible:opacity-100"
      >
        <X size={12} />
      </button>
    </div>
  );
}

export function EdgeTrayView() {
  const [tray, setTray] = useState<Tray | null>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  /** A drag carrying files is over it. */
  const [dropping, setDropping] = useState(false);
  const list = useRef<HTMLDivElement>(null);

  useEffect(
    () =>
      window.launcher.onEdgeTray((view) => {
        setTray(view);
        if (!view) {
          setSelectedId(null);
          setDropping(false);
        }
      }),
    [],
  );

  const rows = tray?.rows ?? [];
  // The row selected, or else the first, as long as there is one.
  const selected = rows.find((row) => row.id === selectedId) ?? rows[0] ?? null;

  // Opened from the launcher, the keys are its.
  useEffect(() => {
    if (!tray?.keys) return;
    list.current?.focus();
    const onKey = (event: KeyboardEvent) => {
      const key = trayKeyOf(event.key);
      if (!key) return;
      event.preventDefault();
      const act = window.launcher.edgeTrayAct;
      if (key === 'hide') return act({ do: 'hide' });
      if (!selected) return;
      const at = rows.indexOf(selected);
      if (key === 'up') return setSelectedId(rows[Math.max(at - 1, 0)].id);
      if (key === 'down') {
        return setSelectedId(rows[Math.min(at + 1, rows.length - 1)].id);
      }
      if (key === 'remove') return act({ do: 'remove', ids: [selected.id] });
      if (!selected.missing) act({ do: 'open', id: selected.id });
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [tray, rows, selected]);

  if (!tray) return null;
  return (
    <div
      onDragOver={(event) => {
        if (!hasFiles(event)) return;
        event.preventDefault();
        event.dataTransfer.dropEffect = 'copy';
        setDropping(true);
      }}
      onDragLeave={(event) => {
        // Only on leaving the tray, not on going from one row to another.
        if (!event.currentTarget.contains(event.relatedTarget as Node | null)) {
          setDropping(false);
        }
      }}
      onDrop={(event) => {
        setDropping(false);
        if (!hasFiles(event)) return;
        event.preventDefault();
        window.launcher.edgeTrayDrop([...event.dataTransfer.files]);
      }}
      className={`flex h-full flex-col p-2 motion-safe:animate-fade-in ${dropping ? 'bg-launcher-active' : ''}`}
    >
      {rows.length === 0 ? (
        <p
          role="status"
          className="flex h-launcher-row items-center justify-center text-launcher-body text-launcher-soft"
        >
          Drop Files Here
        </p>
      ) : (
        <>
          <div
            ref={list}
            role="listbox"
            aria-label="Tray"
            tabIndex={-1}
            aria-activedescendant={selected ? `tray-${selected.id}` : undefined}
            className="min-h-0 flex-1 overflow-y-auto outline-none"
          >
            {rows.map((row) => (
              <Row
                key={row.id}
                row={row}
                selected={row === selected}
                onSelect={() => setSelectedId(row.id)}
              />
            ))}
          </div>
          <div className="flex h-launcher-bar shrink-0 items-center justify-between px-3">
            <p className="text-launcher-small text-launcher-soft">
              {countOf(rows.length)}
            </p>
            <button
              type="button"
              onClick={() => window.launcher.edgeTrayAct({ do: 'clear' })}
              className="h-launcher-tag rounded-launcher-button-css squircle px-2 text-launcher-small text-launcher-soft hover:bg-launcher-active hover:text-launcher-ink"
            >
              Clear Tray
            </button>
          </div>
        </>
      )}
    </div>
  );
}
