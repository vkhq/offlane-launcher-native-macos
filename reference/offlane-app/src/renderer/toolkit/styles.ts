// Classes the toolkit's parts share, so every tool's form reads as one
// system: compact, and with no fills except where they say something (a
// field at rest, the main button).

/** A row's icon: bare, with no tile behind it. */
export const tile = 'grid size-5 shrink-0 place-items-center text-ink-faint';
export const row = 'flex h-10 items-center gap-3';
export const rowLabel = 'flex-1 truncate text-[13px] font-medium';
export const zone =
  'flex w-full flex-col items-center rounded-xl px-6 py-5 text-center';
/** A quiet text button: Browse, Clear, Start Over, Show in Finder. */
export const smallButton =
  'inline-flex h-6.5 shrink-0 items-center gap-1 rounded-md px-2 text-[12px] font-medium text-ink-soft';
export const softButton = smallButton;
/** The one button that moves the workflow on: Go, Download, Compress. */
export const goButton =
  'inline-flex h-7 shrink-0 items-center gap-1 rounded-lg bg-ink px-2.5 text-[12px] font-semibold text-canvas disabled:bg-transparent disabled:text-ink-faint';
/** A button for another way on, beside the main one: filled, so it reads
 *  as a button, but quieter than the main one (Make Searchable PDF). */
export const button =
  'inline-flex h-7 shrink-0 items-center gap-1 rounded-lg bg-well px-2.5 text-[12px] font-semibold text-ink hover:bg-field';
export const iconButton =
  'grid size-6.5 shrink-0 place-items-center rounded-md text-ink-faint hover:bg-ink/5 hover:text-ink';
