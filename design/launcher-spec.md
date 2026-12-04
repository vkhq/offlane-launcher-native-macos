# Launcher design spec

The owner's design for the panel, read from the design tool on 2026-12-04. `launcher.svg` beside this file is a rendered picture of the same frame; where the two differ, the numbers here win.

All sizes are points. Colors are sRGB hex; `@0.08` means alpha 0.08. Fonts are SF Pro (the system font): weight 400 = regular, 500 = medium, 510 = SF Pro's "medium-ish" 510 (use `.medium` in SwiftUI unless a variable weight is available).

## Panel

| Property | Value |
|---|---|
| Size | 750 × 474 |
| Fill | `#1E1E20@0.97` |
| Border | 1, inside, `#FFFFFF@0.10` |
| Corner radius | 14 |
| Shadow | drop, x 0, y 24, blur 64, spread 0, `#000000@0.55` |
| Background blur | 40 |
| Layout | vertical stack, no gap, no padding: search bar, list; fade and footer float over the bottom |

## Search bar (750 × 60)

Horizontal, gap 12, padding left 15, right 20, top/bottom 0, centered vertically.

| Element | Spec |
|---|---|
| Search icon | 22 × 22 box; magnifier drawn with 1.83 stroke `#98989D` (circle 13 × 13, handle 4 × 4) |
| Input | horizontal, gap 2: caret then text |
| Caret | 2 × 22, `#E5432A` (brand), radius 1 |
| Placeholder | "Search for apps and commands…", SF Pro 400, **18**, line height **21.09**, `#6E6E73` |
| "Quick AI" | SF Pro 400, **15**, line height **17.58**, `#6E6E73` |
| Keycap (⇥) | height 20, padding 5 left/right, radius **5**, border 1 inside `#FFFFFF@0.22`, glyph SF Pro 510, **12**, line height **14.32**, `#98989D` |

## List

Vertical, gap 0, padding top 4, left 7, right 7, bottom 0. Rows and section headers are 734 wide.

### Row (734 × 38)

Horizontal, gap 12, padding left 8, right 9, centered vertically, radius 8.

| Element | Spec |
|---|---|
| Selected background | `#FFFFFF@0.08`, radius 8 (no fill when not selected) |
| Content | horizontal, gap 12: icon, title, subtitle; fills the width |
| Icon | 22 × 22, radius 6. Command icons: solid fill with a white 14 × 14 glyph, stroke 1.28 (`#E5484D` red, `#7C5CFF` purple, `#3D8BFF` blue in the frame). App rows: the app's own icon image, 22 × 22 |
| Title | SF Pro 510, **14**, line height **16.71**, `#F5F5F7` |
| Subtitle | SF Pro 400, **14**, line height **16.71**, `#98989D`; truncates (a long `file:///…` path stays one line); hidden when empty |
| Accessory (right) | SF Pro 400, **14**, line height **16.71**, `#98989D`; `#5BC46B` (green) for "Draft" |

### Section header (734 × 33)

Padding top 13, bottom 6, left 8. Text SF Pro 510, **12**, line height **14.32**, `#98989D` ("Drafts", "Suggestions", "Commands").

### Order in the frame

Row "See what's new" (red icon, subtitle "v1.0.0", accessory "Changelog") · header "Drafts" · 2 rows "Create Quicklink" (purple, file URL subtitle, accessory "Draft" green; the first is selected) · header "Suggestions" · rows Google Chrome, Visual Studio Code, Claude (app icons, accessory "Application") · row "Maximize" (blue, subtitle "Window Management", accessory "Command") · row Finder · header "Commands".

## Bottom fade (750 × 70, from y 404)

Linear gradient top to bottom: `#1E1E20@0` at 0, `#1E1E20@0.92` at 0.60, `#1E1E20@1` at 1.

## Footer (750 × 36, at y 430: 8 above the panel's bottom)

Horizontal, space between, padding left 7, right 9, centered. Floats over the list and the fade.

| Element | Spec |
|---|---|
| Pills (both) | fill `#2C2C2E`, border 1 inside `#FFFFFF@0.10`, radius 18, height 36, shadow x 0, y 4, blur 12, `#000000@0.35` |
| Filter button | 36 × 36 circle; 16 × 16 icon (two lines), stroke 1.33 `#C7C7CC` |
| Action bar | 250 wide; horizontal, gap 16, padding left 14, right 8 |
| Primary action | gap 8: "Open Draft" SF Pro 500, **14**, line height **16.41**, `#F5F5F7`, then keycap ↩ |
| Actions | gap 6: "Actions" SF Pro 400, **14**, line height **16.41**, `#C7C7CC`, then shortcut (gap 3): keycaps ⌘ and K |
| Keycaps | as in the search bar: height 20, padding 5, radius 5, border `#FFFFFF@0.22`, glyph SF Pro 510, 12, `#98989D` |

## Where the picture misleads

Background blur is 40 (not 20), the panel shadow's blur is 64, keycap radius is 5 (the SVG's 4.5 is the inside-stroke path), and the placeholder is 18 pt.
