import { type RefObject, useEffect, useMemo, useRef, useState } from 'react';

import { secondaryOf } from 'offlane-core/shared/launcher/commands';
import type { MoveKeys } from 'offlane-core/shared/launcher/moveKeys';
import type {
  ActionId,
  LauncherItem,
} from 'offlane-core/shared/launcher/types';
import {
  filterSections,
  type ListView as List,
  type ViewSection,
} from 'offlane-core/shared/launcher/views';
import { detailPictureOf } from '../../../shared/launcher/detailPicture';
import { asksMain, fieldText } from '../../../shared/launcher/listField';
import { ChevronDown } from '../../components/icons';
import { Footer } from '../Footer';
import { isKey, keyedAction, moveFor, movedIndex } from '../keys';
import { ClipSample, ResultList, RESULTS_ID, resultId } from '../ResultList';
import { Menu } from './form/Menu';
import { ViewHeader } from './ViewHeader';

type ListViewProps = {
  viewId: string;
  view: List;
  query: string;
  /** Its filter's choice, once changed. */
  filter: string | undefined;
  selectedId: string | null;
  inputRef: RefObject<HTMLInputElement | null>;
  toast: string | null;
  frontApp: string | null;
  aliases: Readonly<Record<string, string>>;
  /** The sets of ⌃ keys that move the selection. */
  moveKeys: MoveKeys;
  onQuery: (query: string) => void;
  onFilter: (filter: string) => void;
  onSelect: (itemId: string | null) => void;
  onRun: (item: LauncherItem, action?: ActionId) => void;
  /** ⌘K. */
  onActions: (item: LauncherItem) => void;
  onBack: () => void;
};

/** A list with a search field of its own, which filters it: here, or in main
 *  for a view that asks for that. One may also have a filter (⌘P) and a pane
 *  at the side with the selected row's detail. */
export function ListView({
  viewId,
  view,
  query,
  filter: chosen,
  selectedId,
  inputRef,
  toast,
  frontApp,
  aliases,
  moveKeys,
  onQuery,
  onFilter,
  onSelect,
  onRun,
  onActions,
  onBack,
}: ListViewProps) {
  const filter = chosen ?? view.filter?.value;
  const { sections, pending } = useSections(viewId, view, query, filter);
  const [filtering, setFiltering] = useState(false);
  const [filterBox, setFilterBox] = useState<HTMLButtonElement | null>(null);
  const listed = useMemo(
    () =>
      sections.map(({ title, items }) => ({
        heading: title ?? view.title,
        items,
      })),
    [sections, view.title],
  );
  const rows = useMemo(
    () => sections.flatMap(({ items }) => items),
    [sections],
  );
  const selected = Math.max(
    0,
    rows.findIndex(({ id }) => id === selectedId),
  );
  const item: LauncherItem | undefined = rows[selected];
  const filterLabel = view.filter?.options.find(
    ({ value }) => value === filter,
  )?.label;

  return (
    <>
      <ViewHeader onBack={onBack}>
        <input
          ref={inputRef}
          autoFocus
          aria-label={view.title}
          role="combobox"
          aria-expanded={rows.length > 0}
          aria-controls={RESULTS_ID}
          aria-activedescendant={item ? resultId(selected) : undefined}
          placeholder={view.searchPlaceholder ?? `Search ${view.title}…`}
          // Text main handed it may have lines, which one line can't show.
          value={fieldText(query)}
          maxLength={view.maxLength}
          onChange={(event) => onQuery(event.target.value)}
          onKeyDown={(event) => {
            if (event.nativeEvent.isComposing) return;
            const move = moveFor(event, moveKeys);
            const keyed = keyedAction(event, item);
            if (move) {
              // A row at a time goes round; a page at a time stops.
              event.preventDefault();
              if (rows.length > 0)
                onSelect(rows[movedIndex(move, selected, rows.length)].id);
            } else if (item && keyed) {
              // ⌘⇧P pins a copy, ⌃X deletes one.
              event.preventDefault();
              if (!event.repeat) onRun(item, keyed);
            } else if (view.filter && isKey(event, 'filter')) {
              // ⌘P: what to list.
              event.preventDefault();
              setFiltering(true);
            } else if (isKey(event, 'actions')) {
              event.preventDefault();
              if (item && item.actions.length > 0) onActions(item);
            } else if (event.key === 'Enter') {
              event.preventDefault();
              if (!item) return;
              if (!event.metaKey) onRun(item);
              else {
                // ⌘↵ only where the row offers it: a translation that
                // failed has nothing to copy.
                const secondary = secondaryOf(item);
                if (secondary) onRun(item, secondary);
              }
            }
          }}
          className="min-w-0 flex-1 bg-transparent text-launcher-large font-medium text-launcher-ink caret-launcher-ink outline-none select-text placeholder:text-launcher-faint"
        />
        {view.filter && (
          <button
            ref={setFilterBox}
            type="button"
            tabIndex={-1}
            aria-haspopup="listbox"
            aria-expanded={filtering}
            aria-label={`${view.filter.label}: ${filterLabel ?? ''}`}
            title="⌘P"
            // The keys stay in the search field.
            onMouseDown={(event) => event.preventDefault()}
            onClick={() => setFiltering(true)}
            className="flex h-7 shrink-0 items-center gap-1.5 rounded-launcher-button-css squircle border border-launcher-line bg-launcher-bar px-2.5 text-launcher-small font-medium text-launcher-ink hover:bg-launcher-line"
          >
            {filterLabel}
            <ChevronDown size={11} strokeWidth={3} />
          </button>
        )}
        {view.filter && filtering && filterBox && (
          <Menu
            id={`${viewId}-filter`}
            label={view.filter.label}
            anchor={filterBox}
            value={filter}
            options={view.filter.options}
            onPick={onFilter}
            onClose={() => {
              setFiltering(false);
              inputRef.current?.focus();
            }}
          />
        )}
      </ViewHeader>
      <div className="flex min-h-0 flex-1">
        <div className="min-h-0 min-w-0 flex-1 scroll-pb-14 overflow-y-auto overscroll-none mask-b-from-85% pb-14">
          <ResultList
            sections={listed}
            selected={selected}
            aliases={aliases}
            onSelect={(index) => onSelect(rows[index]?.id ?? null)}
            onRun={(row) => onRun(row)}
          />
          {rows.length === 0 && !pending && (
            <p className="pt-3 pb-6 text-center text-launcher-body font-medium text-launcher-soft">
              {query.trim() ? 'No results' : (view.empty ?? 'Nothing here yet')}
            </p>
          )}
        </div>
        {view.detail === 'side' && <DetailPane item={item} />}
      </div>
      <Footer item={item} toast={toast} frontApp={frontApp} />
    </>
  );
}

/** The selected row's detail, at the side: its text or picture, and facts
 *  about it. Only what main sent for it. A code to be scanned fills the
 *  pane's width, whole and with sharp edges. */
export function DetailPane({ item }: { item: LauncherItem | undefined }) {
  const detail = item?.detail;
  const picture = item ? detailPictureOf(item) : null;
  return (
    <aside
      aria-label="Detail"
      className="w-64 shrink-0 overflow-y-auto overscroll-none border-l border-launcher-line px-4 pb-14 text-launcher-small"
    >
      {item && detail && (
        <>
          {picture?.kind === 'code' && (
            <img
              src={picture.image}
              alt={picture.label}
              draggable={false}
              className="mt-3 aspect-square w-full rounded-launcher-code-block-css squircle object-contain crisp-pixels"
            />
          )}
          {picture?.kind === 'sample' && (
            <ClipSample
              item={item}
              className={`mt-3 w-full rounded-launcher-code-block-css squircle border border-launcher-line ${
                detail.image ? 'max-h-44 object-contain' : 'h-20'
              }`}
            />
          )}
          {detail.text !== undefined && (
            // A translation is prose, in a script that may run from the
            // right; anything else is shown as it was copied or written.
            <p
              dir="auto"
              className={`mt-3 text-launcher-small leading-relaxed break-words whitespace-pre-wrap select-text ${item.source === 'translation' ? '' : 'font-mono'}`}
            >
              {detail.text}
            </p>
          )}
          <dl className="mt-3 border-t border-launcher-line pt-1">
            {detail.metadata.map(({ label, value }) => (
              <div key={label} className="py-1.5">
                <dt className="text-launcher-soft">{label}</dt>
                <dd className="break-words select-text">{value}</dd>
              </div>
            ))}
          </dl>
        </>
      )}
    </aside>
  );
}

/** The rows to show: filtered here, or as main found them. Until main's
 *  answer to what is typed now, the last one stands. A view main changes is
 *  searched again, so what is shown follows it. Main is asked from the
 *  first change on (see `asksMain`). */
function useSections(
  viewId: string,
  view: List,
  query: string,
  filter: string | undefined,
) {
  const [asked, setAsked] = useState(false);
  const inMain = asksMain(view, query, filter, asked);
  const [found, setFound] = useState<ViewSection[] | null>(null);
  const [pending, setPending] = useState(false);
  const latest = useRef(0);
  const { sections: given } = view;

  useEffect(() => {
    const request = ++latest.current;
    if (!inMain) {
      setFound(null);
      setPending(false);
      return;
    }
    setAsked(true);
    setPending(true);
    window.launcher
      .viewSearch(viewId, query, view.filter ? filter : undefined)
      .then((sections) => {
        if (request === latest.current) setFound(sections);
      })
      .catch((error) => console.error('[launcher] view search failed:', error))
      .finally(() => {
        if (request === latest.current) setPending(false);
      });
  }, [inMain, viewId, query, filter, view.filter, given]);

  const sections = useMemo(
    () =>
      view.search === 'main'
        ? ((inMain ? found : null) ?? view.sections)
        : filterSections(view.sections, query),
    [view, inMain, found, query],
  );
  return { sections, pending };
}
