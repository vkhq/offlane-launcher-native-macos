import Foundation

/// The launcher's parts as the Electron launcher's components draw them,
/// each value one of the generated tokens (`Tokens`, from launcher.css and
/// theme.css at `APP_PIN`), named for the part that uses it and citing the
/// component's class. Nothing here is a value of its own: where a
/// component gives a size only as an icon's `size` prop (not in the CSS),
/// it is the token of the same number, and says so.
public enum Look {
    private typealias L = Tokens.Launcher
    private typealias S = Tokens.Spacing

    // MARK: The panel (size.ts, launcher.css, window.ts)

    public static let panelWidth = CGFloat(Tokens.Panel.width)
    public static let panelHeight = CGFloat(Tokens.Panel.height)
    /// --radius-launcher-panel, a continuous corner.
    public static let panelRadius = L.Radius.panel

    // MARK: The search row (LauncherApp: label.flex.h-launcher-header.gap-3.px-4)

    public static let searchHeight = L.Size.header
    public static let searchGap = S.s3
    public static let searchSide = S.s4
    /// `<Search size={22}>`: the tile's size (22).
    public static let searchIcon = L.Size.tile
    /// `opacity-40` on the magnifier.
    public static let searchIconOpacity = Tokens.Opacity.o40
    /// The pin and a view's Back: size-launcher-chip.
    public static let chip = L.Size.chip
    public static let chipRadius = L.Radius.chip
    /// `<MapPin size={14}>`, `<ChevronLeft size={14}>`: 3.5 steps.
    public static let chipIcon = S.s3_5
    /// What is held, before the field (HeldChip.tsx): h-launcher-chip
    /// rounded-launcher-chip, a line, the bar's grey; its preview pl-1
    /// pr-1.5 gap-1.5, a picture size-4.5 rounded-launcher-thumb or its
    /// kind's `size={14}` icon ml-0.5; its ✕ px-1 `<X size={12}>`.
    public static let heldLeading = S.s1
    public static let heldTrailing = S.s1_5
    public static let heldGap = S.s1_5
    public static let heldPicture = S.s4_5
    public static let heldPictureRadius = L.Radius.thumb
    public static let heldIcon = S.s3_5
    public static let heldIconInset = S.s0_5
    public static let heldRemoveSide = S.s1
    public static let heldRemove = S.s3
    /// A plain Back (a form's): `<ChevronLeft size={20}>`, 5 steps.
    public static let plainBackIcon = S.s5
    /// Back's box: rounded-launcher-button.
    public static let buttonRadius = L.Radius.button

    // MARK: A list view's filter (ListView: h-7 px-2.5 gap-1.5, rounded-launcher-button)

    public static let filterHeight = S.s7
    public static let filterSide = S.s2_5
    public static let filterGap = S.s1_5
    /// `<ChevronDown size={11} strokeWidth={3}>`: the caption's size.
    public static let filterChevron = L.Text.caption
    public static let filterChevronStroke = Tokens.BorderWidth.px2 + Tokens.BorderWidth.px1

    // MARK: The list (ResultList: px-2 pb-1, in a scroller with pb-14 and mask-b-from-85%)

    public static let listSide = S.s2
    /// Room under the last row: the list's pb-1, then the scroller's pb-14
    /// (under the notes, when there are any).
    public static let listRowsBottom = S.s1
    public static let scrollerBottom = S.s14
    public static let listBottom = scrollerBottom + listRowsBottom
    /// Where the list's bottom fade starts, as a share of its height.
    public static let fadeFrom = Tokens.Opacity.fadeFrom
    /// A section's heading: h-launcher-heading items-end px-2 pb-1.5.
    public static let headerHeight = L.Size.heading
    public static let headerSide = S.s2
    public static let headerBottom = S.s1_5
    // MARK: Overlays (OverlayView.tsx)

    /// A note's or a list's window: macOS's rounded window corner
    /// (`roundedCorners`), drawn with the token of the same 10 points.
    public static let overlayWindowRadius = L.Radius.card
    /// A note: px-3 py-2, its sign and words gap-3 apart.
    public static let hudSide = S.s3
    public static let hudTop = S.s2
    public static let hudGap = S.s3
    /// `<Check size={18}>` / `<CircleAlert size={18}>`: the token of 18.
    public static let hudSign = S.s4_5
    /// Its progress: mt-1.5, h-1, rounded-launcher-pill.
    public static let hudBarTop = S.s1_5
    public static let hudBarHeight = S.s1
    /// A list: p-2; rows h-launcher-row px-3 gap-3, rounded-launcher-row.
    public static let overlayListPad = S.s2
    public static let overlayRowSide = S.s3
    public static let overlayRowGap = S.s3
    /// A grid: p-1, each cell m-1 rounded-launcher-cell with a 1 pt line;
    /// the covered cells with a 2 pt line (border-2).
    public static let overlayGridPad = S.s1
    public static let overlayCellMargin = S.s1
    public static let overlayCoverLine = Tokens.BorderWidth.px2
    /// What it takes, in its middle: rounded-launcher-card px-4 py-3 gap-1.
    public static let overlayCardRadius = L.Radius.card
    public static let overlayCardSide = S.s4
    public static let overlayCardTop = S.s3
    public static let overlayCardGap = S.s1
    /// Each overlay fades in as it shows: animate-fade-in.
    public static let overlayFadeIn = Tokens.Motion.fadeIn
    /// The characters a typed name finds (a pick list): p-launcher-pick-pad;
    /// rows h-launcher-pick-row px-2 gap-2, rounded-launcher-pick-row; the
    /// character in a w-launcher-pick-glyph column, text-launcher-large.
    public static let pickPad = L.Size.pickPad
    public static let pickRow = L.Size.pickRow
    public static let pickRowRadius = L.Radius.pickRow
    public static let pickSide = S.s2
    public static let pickGap = S.s2
    public static let pickGlyph = L.Size.pickGlyph
    /// Window Cycler's strip: p-2; each window w-launcher-window
    /// h-launcher-window-tall p-2 gap-1, rounded-launcher-cell; its picture
    /// h-launcher-window-picture (an app's icon size-launcher-window-icon,
    /// a picture rounded-launcher-cell-image).
    public static let stripPad = S.s2
    public static let stripWindow = L.Size.window
    public static let stripWindowTall = L.Size.windowTall
    public static let stripWindowPad = S.s2
    public static let stripWindowGap = S.s1
    public static let stripPicture = L.Size.windowPicture
    public static let stripIcon = L.Size.windowIcon
    /// A lock: gap-3 px-6, centred; `<Lock size={28}>` (7 steps); its
    /// detail at most max-w-launcher-walk-text; its Unlock button
    /// h-launcher-card-button rounded-launcher-card-button px-2.5.
    public static let lockGap = S.s3
    public static let lockSide = S.s6
    public static let lockIcon = S.s7
    /// Where a window dragged to a screen's edge will go: rounded-launcher-snap,
    /// a snap-edge line of focus-strong, the snap-preview veil and the
    /// shadow-launcher-snap line inside it.
    public static let snapRadius = L.Radius.snap
    public static let snapEdge = L.Size.snapEdge
    public static let snapShadow = L.Shadow.snap
    public static let snapShadowStrong = L.IncreaseContrastShadow.snap

    // MARK: The Top-Edge Tray (EdgeTrayView.tsx)

    /// The tray: p-2 round its rows; a row h-launcher-row px-3 gap-3,
    /// rounded-launcher-row; a file's icon size-launcher-app-icon, or
    /// `<File size={18}>`; its remove button size-launcher-icon-tile
    /// rounded-launcher-button with `<X size={12}>`; its foot h-launcher-bar
    /// px-3, Clear Tray h-launcher-tag px-2 rounded-launcher-button.
    public static let trayPad = S.s2
    public static let trayRowSide = S.s3
    public static let trayRowGap = S.s3
    public static let trayFileIcon = S.s4_5
    public static let trayRemove = L.Size.iconTile
    public static let trayRemoveIcon = S.s3
    public static let trayFootSide = S.s3
    public static let trayClear = L.Size.tag
    public static let trayClearSide = S.s2
    /// How far the pointer moves with the button down before a row drags
    /// out: one step (a click that wobbles stays a click).
    public static let trayDragStart = S.s1

    // MARK: A grid view (GridView.tsx: px-2 pb-1; a cell h-launcher-cell p-1 rounded-launcher-cell)

    /// A cell: h-launcher-cell, p-1, rounded-launcher-cell when selected.
    public static let cellHeight = L.Size.cell
    public static let cellPadding = S.s1
    public static let cellRadius = L.Radius.cell
    /// A picture in a cell: rounded-launcher-cell-image.
    public static let cellImageRadius = L.Radius.cellImage
    /// No cells: pt-3 pb-6, centred, text-launcher-body font-medium soft.
    public static let gridEmptyTop = S.s3
    public static let gridEmptyBottom = S.s6

    /// A row: h-launcher-row (h-launcher-answer), gap-3, px-2, rounded-launcher-row.
    public static let rowHeight = L.Size.row
    public static let answerHeight = L.Size.answer
    public static let rowGap = S.s3
    public static let rowSide = S.s2
    public static let rowRadius = L.Radius.row
    /// A calculation drawn as a card (ResultList.tsx's CalcCardView): its
    /// row h-launcher-calc-card px-4 rounded-launcher-card, on the field's
    /// ground (the active white when selected); each half's text over its
    /// unit's pill, gap-2; between the halves a 1 pt line with the arrow's
    /// circle (size-launcher-calc-arrow, rounded-launcher-pill, a line's
    /// border) at its middle, px-4 either side; a pill h-launcher-calc-name
    /// px-2 rounded-launcher-pill.
    public static let calcCardHeight = L.Size.calcCard
    public static let calcCardSide = S.s4
    public static let calcCardRadius = L.Radius.card
    public static let calcCardGap = S.s2
    public static let calcArrow = L.Size.calcArrow
    public static let calcArrowSide = S.s4
    /// The ring's corner: the page's pill on a square box reaches half its
    /// side as a squircle; a continuous corner covers that much with the
    /// radius the launcher's CSS radii are scaled from (`-css` is 1.4×).
    public static let calcArrowRadius = calcArrow / 2 / (Tokens.Radius.launcherButtonCss / L.Radius.button)
    public static let calcName = L.Size.calcName
    public static let calcNameSide = S.s2
    public static let calcNameRadius = L.Radius.pill
    /// A row's tile, and an app's icon (-m-0.5 size-launcher-app-icon).
    public static let tile = L.Size.tile
    public static let tileRadius = L.Radius.tile
    public static let appIcon = L.Size.appIcon
    public static let appIconOutset = S.s0_5
    /// A tile's line icon: `<Icon size={16} strokeWidth={2.4}>` (RowIcon).
    public static let tileIcon = S.s4
    /// The kind at the right: ml-auto pl-3.
    public static let kindLeading = S.s3
    /// A file's name keeps at most this share of the row (max-w-[70%]).
    public static let titleShare: CGFloat = 0.7
    /// An alias beside a title: rounded-launcher-keycap, px-1.5.
    public static let aliasSide = S.s1_5
    /// Dimmed rows: opacity-40.
    public static let dimmed = Tokens.Opacity.o40
    /// A note under the rows: px-4 pt-1 pb-3; the empty words: pt-3 pb-6.
    public static let noteSide = S.s4
    public static let noteTop = S.s1
    public static let noteBottom = S.s3
    public static let emptyTop = S.s3
    public static let emptyBottom = S.s6

    // MARK: The walkthrough (Walkthrough.tsx)

    /// A step's page: its "Step 1 of 3" row h-launcher-header px-5; its
    /// text px-5, the detail mt-1.5 max-w-launcher-walk-text; the hotkey
    /// and Accessibility rows mt-5; its bar's buttons px-3.5 (the main
    /// one pr-2.5).
    public static let walkSide = S.s5
    public static let walkDetailTop = S.s1_5
    public static let walkText = L.Size.walkText
    public static let walkRowTop = S.s5
    public static let walkRowGap = S.s3
    public static let walkHotkey = L.Size.walkHotkey
    public static let walkHotkeySide = S.s3
    public static let walkNoteTop = S.s2
    public static let walkListIndent = S.s5
    public static let walkAllowedGap = S.s2
    public static let walkCheck = S.s4
    public static let walkBarSide = S.s3_5
    public static let walkBarMainTrailing = S.s2_5
    /// The card over the rows: px-2 pb-1.5 round it; rounded-launcher-card
    /// px-3 py-2; its buttons h-launcher-card-button
    /// rounded-launcher-card-button px-2.5 gap-1.5; its rows mt-2 gap-1.5,
    /// each gap-2.5 with a size-launcher-walk-tick ring, m-px.
    public static let walkCardSide = S.s2
    public static let walkCardBottom = S.s1_5
    public static let walkCardRadius = L.Radius.card
    public static let walkCardPadSide = S.s3
    public static let walkCardPadTop = S.s2
    public static let walkCardGap = S.s3
    public static let walkCardButton = L.Size.cardButton
    public static let walkCardButtonRadius = L.Radius.cardButton
    public static let walkCardButtonSide = S.s2_5
    public static let walkCardButtonGap = S.s1_5
    public static let walkTriesTop = S.s2
    public static let walkTriesGap = S.s1_5
    public static let walkTryGap = S.s2_5
    public static let walkTick = L.Size.walkTick
    public static let walkTickRadius = L.Radius.pill

    // MARK: The view that asks for access to files (FileAccess.tsx): a
    // section px-5 pt-3 pb-6; its title text-launcher-large font-semibold;
    // its body mt-1.5 max-w-launcher-walk-text text-launcher-body
    // leading-relaxed, soft; its buttons mt-4 flex-wrap gap-1.5, each
    // h-launcher-card-button rounded-launcher-card-button-css border
    // px-2.5 gap-1.5 text-launcher-small font-medium (with the keys,
    // bg-launcher-line and border-launcher-focus-strong); each key
    // h-launcher-keycap min-w-launcher-keycap rounded-launcher-keycap-css
    // border px-1 text-launcher-caption, soft; the note mt-3
    // text-launcher-small, soft.

    public static let accessSide = S.s5
    public static let accessTop = S.s3
    public static let accessBottom = S.s6
    public static let accessBodyTop = S.s1_5
    public static let accessButtonsTop = S.s4
    public static let accessButtonGap = S.s1_5
    public static let accessButton = L.Size.cardButton
    public static let accessButtonRadius = L.Radius.cardButton
    public static let accessButtonSide = S.s2_5
    public static let accessKeySide = S.s1
    public static let accessNoteTop = S.s3

    // MARK: A run's cards (JobCards.tsx): under the search field, px-2
    // pb-1.5 gap-1.5, at most max-h-44 then scrolled; each card as the
    // walkthrough's (rounded-launcher-card px-3 py-2 gap-3, its buttons
    // h-launcher-card-button rounded-launcher-card-button px-2.5 gap-1.5),
    // an 18 pt picture of how it stands, and under one running a bar mt-2
    // h-1 rounded-launcher-pill; 12 of 100 drawn while it can't tell.

    public static let jobsSide = S.s2
    public static let jobsBottom = S.s1_5
    public static let jobsGap = S.s1_5
    public static let jobsMax = S.s44
    public static let jobIcon = S.s4_5
    public static let jobProgressTop = S.s2
    public static let jobProgress = S.s1
    public static let jobProgressRadius = L.Radius.pill
    public static let jobProgressUnknown: Double = 12

    // MARK: The footer (Footer: px-2 pb-2 gap-3; pills h-launcher-bar)

    public static let footerSide = S.s2
    public static let footerBottom = S.s2
    public static let footerGap = S.s3
    public static let barHeight = L.Size.bar
    /// What is said at the left: px-3.5.
    public static let saidSide = S.s3_5
    /// The action pill: pl-3.5 pr-2.5 gap-1; labels mr-1, the later ones ml-3.
    public static let pillLeading = S.s3_5
    public static let pillTrailing = S.s2_5
    public static let pillGap = S.s1
    public static let labelAfter = S.s1
    public static let labelBefore = S.s3
    /// The first label at most max-w-60, a second at most max-w-44.
    public static let firstLabelWidth = S.s60
    public static let secondLabelWidth = S.s44
    /// A key: size-launcher-keycap rounded-launcher-keycap.
    public static let keycap = L.Size.keycap
    public static let keycapRadius = L.Radius.keycap
    /// Every line round a pill, key or field: border (1 px).
    public static let line = Tokens.BorderWidth.px1

    // MARK: A list view's detail at the side (ListView DetailPane: w-64 px-4 pb-14, mt-3, py-1.5)

    public static let sideWidth = S.s64
    public static let sidePadding = S.s4
    public static let sideBottom = S.s14
    public static let sideGap = S.s3
    public static let factPadding = S.s1_5
    /// Its picture: rounded-launcher-code-block, max-h-44; a colour h-20.
    public static let sampleRadius = L.Radius.codeBlock
    public static let sampleHeight = S.s44
    public static let swatchHeight = S.s20

    // MARK: A detail view (DetailView: px-5 pb-6, facts w-52 px-4 py-2)

    public static let pageSide = S.s5
    public static let pageBottom = S.s6
    public static let factsWidth = S.s52
    public static let factsSide = S.s4
    public static let factsGap = S.s2
    public static let factsBottom = S.s4
    /// Headings' room: h1 mt-1 mb-2, h2 mt-4 mb-1.5, h3 mt-3 mb-1; p my-2.
    public static let paragraphGap = S.s2
    public static let heading1Top = S.s1
    public static let heading2Top = S.s4
    public static let heading2Bottom = S.s1_5
    public static let heading3Top = S.s3
    public static let heading3Bottom = S.s1
    public static let itemGap = S.s1
    public static let ruleGap = S.s4
    /// Lists' indent (pl-5) and a quote's line (border-l-2, pl-3).
    public static let listIndent = S.s5
    public static let quoteIndent = S.s3
    public static let quoteLine = Tokens.BorderWidth.px2
    /// A block of code: p-3, rounded-launcher-code-block.
    public static let codePadding = S.s3
    public static let codeRadius = L.Radius.code
    public static let codeBlockRadius = L.Radius.codeBlock

    // MARK: The ⌘K panel (ActionPanel)

    /// absolute right-2 bottom-launcher-menu-bottom w-launcher-menu
    public static let menuWidth = L.Size.menu
    public static let menuRight = S.s2
    public static let menuBottom = L.Size.menuBottom
    public static let menuRadius = L.Radius.menu
    /// Its title: px-4 pt-2.5 pb-1.
    public static let menuTitleSide = S.s4
    public static let menuTitleTop = S.s2_5
    public static let menuTitleBottom = S.s1
    /// Its list: max-h-launcher-menu-list, px-1.5 pb-1.5.
    public static let menuList = L.Size.menuList
    public static let menuListSide = S.s1_5
    public static let menuListBottom = S.s1_5
    /// A later group: mt-1 border-t pt-1; its heading px-2.5 pt-1 pb-0.5.
    public static let menuGroupGap = S.s1
    public static let menuHeadingSide = S.s2_5
    public static let menuHeadingTop = S.s1
    public static let menuHeadingBottom = S.s0_5
    /// A row: h-launcher-menu-row gap-2 px-2.5 rounded-launcher-menu-row.
    public static let menuRow = L.Size.menuRow
    public static let menuRowGap = S.s2
    public static let menuRowSide = S.s2_5
    public static let menuRowRadius = L.Radius.menuRow
    /// An action's glyph: 16 on its 16-unit grid (ActionGlyph); a tool's
    /// icon 18 (`size={18}`, -m-px).
    public static let menuGlyph = S.s4
    public static let menuToolIcon = S.s4_5
    /// The menu a row holds, beside the panel: flex gap-1.
    public static let menuSubGap = S.s1
    /// "N more" (py-1.5) and "No actions" (py-2): px-2.5.
    public static let menuNoteSide = S.s2_5
    public static let menuMoreTop = S.s1_5
    public static let menuEmptyTop = S.s2
    /// The filter: h-launcher-menu-filter border-t px-4.
    public static let menuFilter = L.Size.menuFilter
    public static let menuFilterSide = S.s4

    // MARK: A question over the panel (ConfirmDialog)

    /// Its box: w-launcher-menu rounded-launcher-menu p-4, flex-col gap-3;
    /// the question and the line under it gap-1.
    public static let askWidth = L.Size.menu
    public static let askPad = S.s4
    public static let askGap = S.s3
    public static let askTextGap = S.s1
    /// Its buttons: justify-end gap-2, each h-launcher-card-button
    /// rounded-launcher-card-button border px-2.5.
    public static let askButton = L.Size.cardButton
    public static let askButtonRadius = L.Radius.cardButton
    public static let askButtonSide = S.s2_5
    public static let askButtonGap = S.s2
    /// animate-fade-in.
    public static let askFadeIn = Tokens.Motion.fadeIn

    // MARK: A form (FormView, form/parts.tsx)

    /// The scroller: pt-1.5 pb-12; each field mb-5.
    public static let formTop = S.s1_5
    public static let formBottom = S.s12
    public static let formRowGap = S.s5
    /// The label's column, the field's, and the gap: grid-cols, gap-x-launcher-form-gap.
    public static let formLabel = L.Size.formLabel
    public static let formField = L.Size.formField
    public static let formGap = L.Size.formGap
    /// The label: pt-2, right-aligned.
    public static let formLabelTop = S.s2
    /// A field's box: rounded-launcher-field, border, bg-launcher-field;
    /// focused: border-launcher-focus-edge and ring-1 ring-launcher-focus.
    public static let field = L.Size.field
    public static let fieldTall = L.Size.fieldTall
    public static let textBox = L.Size.textBox
    public static let fieldRadius = L.Radius.field
    public static let fieldSide = S.s3
    public static let fieldTextTop = S.s2
    public static let ring = Tokens.BorderWidth.ring1
    /// A button in a field: size-launcher-field-button rounded-launcher-button, right-1.5 bottom-1.5 gap-1.5.
    public static let fieldButton = L.Size.fieldButton
    public static let fieldButtonInset = S.s1_5
    /// Its icon: `<InsertText size={16}>`, `<Folder size={16}>`.
    public static let fieldButtonIcon = S.s4
    /// A note under a field: px-0.5 pt-2, leading-launcher-note.
    public static let noteInset = S.s0_5
    public static let noteGap = S.s2
    public static let noteLeading = L.Leading.note
    /// A list of ticks (FormView.tsx's Tick): px-4; each row mb-3 gap-3,
    /// its box mt-0.5, its note pt-1.
    public static let tickSide = S.s4
    public static let tickRowGap = S.s3
    public static let tickGap = S.s3
    public static let tickBoxTop = S.s0_5
    public static let tickNoteTop = S.s1
    /// A checkbox: size-launcher-checkbox rounded-launcher-checkbox, mt-2.
    public static let checkbox = L.Size.checkbox
    public static let checkboxRadius = L.Radius.checkbox
    public static let checkboxTop = S.s2
    /// A dropdown's box: gap-2 px-3; its chevron `<ChevronDown size={14}>`.
    public static let dropdownGap = S.s2
    public static let dropdownChevron = S.s3_5
    /// A tag: h-launcher-tag rounded-launcher-chip pr-1 pl-2 gap-1; the box px-1.5 py-1 gap-1.5.
    public static let tag = L.Size.tag
    public static let tagLeading = S.s2
    public static let tagTrailing = S.s1
    public static let tagGap = S.s1
    public static let tagsSide = S.s1_5
    public static let tagsTop = S.s1
    public static let tagsGap = S.s1_5
    /// What is being typed: h-6 min-w-20 flex-1 px-1.5.
    public static let tagsInput = S.s6
    public static let tagsInputMin = S.s20
    public static let tagsInputSide = S.s1_5
    /// A tag's ✕: `<X size={11}>`. The one size here with no token of the
    /// same number (Tailwind has no 2.75 step), so given as the prop is.
    public static let tagRemove: CGFloat = 11
    /// A choice's picture (Dropdown.tsx's AppPicture): size-4.5; the empty
    /// choice's grid `<LayoutGrid size={14}>`.
    public static let optionPicture = S.s4_5
    public static let optionPlain = S.s3_5
    /// A quicklink's icon in its field: border-l my-1.5 px-3 gap-2.5, a 18 pt tile.
    public static let iconPickerSide = S.s3
    public static let iconPickerGap = S.s2_5
    public static let iconPickerInset = S.s1_5
    public static let iconTile = L.Size.iconTile
    public static let iconTileRadius = L.Radius.iconTile
    /// The icon on it, and the picker's chevron: `size={12}`.
    public static let iconGlyph = S.s3
    /// The form's bar: as the footer's, its pills over frosted glass (bg-launcher-menu/90 backdrop-blur-launcher-glass).
    public static let glassOpacity = 0.9
    public static let glassBlur = L.Blur.glass

    // MARK: A choice's menu (form/Menu.tsx)

    /// Its filter: h-launcher-dropdown-filter border-b px-4.
    public static let choiceFilter = L.Size.dropdownFilter
    public static let choiceFilterSide = S.s4
    /// Its list: p-2; each row h-launcher-dropdown-row gap-2 px-2 rounded-launcher-dropdown.
    public static let choicePadding = S.s2
    public static let choiceRow = L.Size.dropdownRow
    public static let choiceRowGap = S.s2
    public static let choiceRowSide = S.s2
    public static let choiceRowRadius = L.Radius.dropdown
    /// Between groups: mx-1 my-2 border-t; "No matches" px-2 py-1.5.
    public static let choiceRuleSide = S.s1
    public static let choiceRuleGap = S.s2
    public static let choiceNoneTop = S.s1_5
    /// Menu.tsx's own measures (its constants, not tokens): the filter with
    /// its line, a row, a rule with its room, the list's padding, "No
    /// results"; at most 280 tall (about six rows), 240 wide when not as
    /// wide as what it opens from, 6 from it, at least 120 of room.
    public static let choiceSearch = L.Size.dropdownFilter + Tokens.BorderWidth.px1
    public static let choiceRule = 2 * S.s2 + Tokens.BorderWidth.px1
    public static let choiceNone = 2 * S.s1_5 + L.Text.small * Tokens.LineHeight.base.value
    public static let choiceMaxHeight: CGFloat = 280
    public static let choiceNarrow: CGFloat = 240
    public static let choiceGap: CGFloat = 6
    public static let choiceMinRoom: CGFloat = 120

    // MARK: Text (Inter; launcher.css --text-launcher-*)

    /// Every line is 1.5 times its text (Tailwind's preflight on html,
    /// which the launcher's text sizes don't change).
    public static let lineFactor = Tokens.LineHeight.base.value
    public static let medium = Double(Tokens.Weight.medium)
    public static let semibold = Double(Tokens.Weight.semibold)
    public static let regular = medium - 100
    /// <strong> (preflight's `bolder` from the regular weight).
    public static let bold = semibold + 100

    public enum Font {
        private static func f(_ size: CGFloat, _ weight: Double) -> LauncherFont {
            LauncherFont(size: size, lineHeight: size * Look.lineFactor, weight: weight)
        }

        /// The search field: text-launcher-large font-medium.
        public static let field = f(L.Text.large, Look.medium)
        /// A view's title in its top row: text-launcher-title font-medium.
        public static let title = f(L.Text.title, Look.medium)
        /// Rows: text-launcher-body font-medium.
        public static let row = f(L.Text.body, Look.medium)
        /// The calculator's answer: text-launcher-answer.
        public static let answer = f(L.Text.answer, Look.medium)
        /// A calculation card's halves: font-semibold, as large as they fit
        /// (text-launcher-calc-card, -middle, -least).
        public static let calcCard = f(L.Text.calcCard, Look.semibold)
        public static let calcCardMiddle = f(L.Text.calcCardMiddle, Look.semibold)
        public static let calcCardLeast = f(L.Text.calcCardLeast, Look.semibold)
        /// A card's unit pill: text-launcher-caption font-medium.
        public static let calcName = f(L.Text.caption, Look.medium)
        /// Headings, keys and aliases: text-launcher-caption (headings font-medium).
        public static let caption = f(L.Text.caption, Look.medium)
        public static let key = f(L.Text.caption, Look.regular)
        /// Notes, labels and the footer: text-launcher-small (font-medium in pills and labels).
        public static let small = f(L.Text.small, Look.regular)
        public static let smallMedium = f(L.Text.small, Look.medium)
        /// Body text not in a row (a field's text, ⌘K's filter): text-launcher-body.
        public static let body = f(L.Text.body, Look.regular)
        /// A form's bar: text-launcher-body font-medium.
        public static let bodyMedium = f(L.Text.body, Look.medium)
        /// A character in a grid's cell: text-launcher-glyph leading-none.
        public static let glyph = LauncherFont(size: L.Text.glyph, lineHeight: L.Text.glyph, weight: Look.regular)
        /// A page's headings: h1 large, h2 heading, h3 body, font-semibold.
        public static let heading1 = f(L.Text.large, Look.semibold)
        /// A pick list's character: text-launcher-large; a strip window's
        /// detail: text-launcher-caption (neither font-medium).
        public static let pickGlyph = f(L.Text.large, Look.regular)
        public static let stripDetail = f(L.Text.caption, Look.regular)
        public static let heading2 = f(L.Text.heading, Look.semibold)
        public static let heading3 = f(L.Text.body, Look.semibold)
        /// A page's text: text-launcher-body leading-relaxed.
        public static let page = LauncherFont(
            size: L.Text.body, lineHeight: L.Text.body * Tokens.LineHeight.relaxed.value, weight: Look.regular)
        /// A field's note: text-launcher-small leading-launcher-note font-medium.
        public static let note = LauncherFont(size: L.Text.small, lineHeight: L.Leading.note, weight: Look.medium)
        /// Text as it is (font-mono: the system's monospaced face):
        /// text-launcher-small, leading-relaxed at the side, leading-snug
        /// on a page.
        public static let sideText = LauncherFont(
            size: L.Text.small, lineHeight: L.Text.small * Tokens.LineHeight.relaxed.value, weight: Look.regular)
        public static let pageCode = LauncherFont(
            size: L.Text.small, lineHeight: L.Text.small * Tokens.LineHeight.snug.value, weight: Look.regular)
        /// A tall field's text: leading-snug.
        public static let textBox = LauncherFont(
            size: L.Text.body, lineHeight: L.Text.body * Tokens.LineHeight.snug.value, weight: Look.regular)
    }
}

/// The notice in place of the rows while the core can't be reached. The
/// Electron launcher has no such state (its core is in the same app), so
/// its look is the launcher's own parts: the list's sides doubled round
/// it, its words as wide as the form's field.
public enum AwayLook {
    public static let padding = 2 * Look.searchSide
    public static let textWidth = Look.formField
}

/// The Settings window's measures. It is a standard macOS Settings window
/// (a grouped form in system controls), not a launcher surface, so the
/// launcher's CSS doesn't cover it; these are its own.
public enum SettingsLook {
    public static let width: CGFloat = 620
    public static let height: CGFloat = 460
    /// The hotkey recorder's box.
    public static let hotkeyWidth: CGFloat = 128
    public static let hotkeyHeight: CGFloat = 28
    public static let hotkeyRadius: CGFloat = 6
    /// Its edge, and while recording.
    public static let edge: CGFloat = 1
    public static let recordingEdge: CGFloat = 2
    /// A hotkey capsule's padding.
    public static let capsuleSide: CGFloat = 8
    public static let capsuleTop: CGFloat = 2
}

/// The notice shown while the panel isn't up: the footer's said pill,
/// held this far over the bottom of the screen.
public enum NoticeLook {
    public static let lift: CGFloat = 140
}
