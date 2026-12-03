// The launcher page's result list, as the reference draws it, noting what it
// was given: the sections (the items the core will send the native
// launcher), which row is selected and whether ⌘ shows the numbers. The
// capture writes that beside the shot, so the native list draws the same
// rows. Only LauncherApp.tsx's list is swapped for this (build.mjs).
import type { ComponentProps } from 'react';

import { ResultList as Real } from '../../offlane-app/src/renderer/launcher/ResultList';

export { RESULTS_ID, resultId } from '../../offlane-app/src/renderer/launcher/ResultList';

type Props = ComponentProps<typeof Real>;

export function ResultList(props: Props) {
  (window as unknown as { __list?: object }).__list = {
    sections: props.sections.filter((section) => section.items.length > 0),
    selected: props.selected,
    numbers: props.numbers ?? false,
    aliases: props.aliases ?? {},
  };
  return <Real {...props} />;
}
