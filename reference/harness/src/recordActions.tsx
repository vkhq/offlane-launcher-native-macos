// The launcher page's ⌘K panel, as the reference draws it, noting what it
// was given: the selected item's name, its actions (what the core will send
// the native launcher), and which one is waiting for a second ↵. The capture
// lists them as the panel shows them for what is typed in its field (the
// core's filtering, N3.1), with the reference's own panelList. Only
// LauncherApp.tsx's panel is swapped for this (build.mjs).
import type { ComponentProps } from 'react';

import { GROUP_HEADINGS, panelList } from '../../offlane-app/src/shared/launcher/actionPanel';
import { ActionPanel as Real } from '../../offlane-app/src/renderer/launcher/ActionPanel';

type Props = ComponentProps<typeof Real>;

const page = window as unknown as {
  __actions?: object | null;
  __panelList?: typeof panelList;
  __groupHeadings?: typeof GROUP_HEADINGS;
};
page.__panelList = panelList;
page.__groupHeadings = GROUP_HEADINGS;

export function ActionPanel(props: Props) {
  page.__actions = {
    title: props.title,
    actions: props.actions,
    confirming: props.confirming,
  };
  return <Real {...props} />;
}
