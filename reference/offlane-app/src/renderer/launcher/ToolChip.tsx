import type { LauncherItem } from 'offlane-core/shared/launcher/types';
import { X } from '../components/icons';
import { toolIcon } from './ResultList';

type ToolChipProps = {
  /** The tool picked first, as its row was found. */
  tool: LauncherItem;
  toolId: string;
  /** Goes back to the search it was found by. */
  onBack: () => void;
};

/**
 * A tool picked first, in the search field before the cursor, as what is
 * held shows there: its icon, its name and ✕. The button doesn't take the
 * keys from the search field, where Esc, ⌫ and ⇧⇥ also go back.
 */
export function ToolChip({ tool, toolId, onBack }: ToolChipProps) {
  const Icon = toolIcon(toolId);
  return (
    <span className="flex h-launcher-chip shrink-0 items-center rounded-launcher-chip-css squircle border border-launcher-line bg-launcher-bar text-launcher-small font-medium text-launcher-ink">
      <span className="flex h-full items-center gap-1.5 pr-1.5 pl-1">
        {Icon && (
          <Icon size={14} className="ml-0.5 shrink-0 text-launcher-soft" />
        )}
        {tool.title}
      </span>
      <button
        type="button"
        tabIndex={-1}
        aria-label={`Back from ${tool.title}`}
        aria-keyshortcuts="Shift+Tab"
        title="Back"
        onMouseDown={(event) => event.preventDefault()}
        onClick={(event) => {
          event.preventDefault();
          onBack();
        }}
        className="flex h-full items-center rounded-r-launcher-chip-css squircle px-1 text-launcher-soft hover:bg-launcher-line hover:text-launcher-ink"
      >
        <X size={12} />
      </button>
    </span>
  );
}
