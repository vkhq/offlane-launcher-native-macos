/**
 * The lines the core puts above what the list shows: how far the file
 * index's first look is, that some folders aren't listed, that only the
 * best of many are shown, or what a typed answer or what is held has to
 * say. Drawn between the search field and the list, outside its scrolling,
 * in small soft text, so they are seen however full the list is.
 */
export function ListNotes({ notes }: { notes: readonly string[] }) {
  if (notes.length === 0) return null;
  return (
    <div className="shrink-0 px-4 pt-1 pb-1.5">
      {notes.map((note) => (
        <p key={note} className="text-launcher-small text-launcher-soft">
          {note}
        </p>
      ))}
    </div>
  );
}
