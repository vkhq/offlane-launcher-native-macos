// The words Settings uses for a colour scheme's parts.
import type {
  Appearance,
  SchemeMode,
  SchemeToken,
} from 'offlane-core/shared/launcher/scheme';

/** What each colour is called in the editor, in the order they are listed. */
export const TOKEN_LABELS: Record<SchemeToken, string> = {
  tint: 'Panel Tint',
  ink: 'Names',
  soft: 'Subtitles',
  faint: 'Placeholders',
  active: 'Selected Row',
  bar: 'Footer Bar',
  line: 'Lines',
  menu: 'Actions Menu',
  field: 'Fields',
  focus: 'Focus Ring',
  'focus-edge': 'Focus Edge',
  'focus-strong': 'Focus Edge, Strong',
  error: 'Errors',
  'error-soft': 'Error Details',
  danger: 'Actions You Can’t Undo',
  done: 'Finished Runs',
  insert: 'Placeholders to Insert',
  'insert-hover': 'Placeholders to Insert, Hovered',
  'calc-unit': 'Calculator Units',
  'calc-operator': 'Calculator Operators',
  'icon-tile': 'Link Icon Tile',
};

export const MODE_LABELS: Record<SchemeMode, string> = {
  dark: 'Dark',
  light: 'Light',
};

export const APPEARANCE_OPTIONS: readonly {
  value: Appearance;
  label: string;
}[] = [
  { value: 'dark', label: 'Dark' },
  { value: 'light', label: 'Light' },
  { value: 'system', label: 'Match macOS' },
];
