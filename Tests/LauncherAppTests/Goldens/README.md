The snapshot tests' goldens: `<state>-<look>.png`, renders of the app's own
look (looks: `dark` and `light`), recorded on
the Mac build with `-f record=true`, looked at, and committed here.
A state may also be drawn with the panel's Increase Contrast or Reduce
Transparency colours forced (`<state>-contrast-<look>.png`,
`<state>-opaque-<look>.png`).

A menu macOS draws outside the app (the menu bar icon's) can't be rendered
offscreen: its golden is its text, `menu-bar.txt` (each item's title, key
and submenu), recorded and compared the same way.
