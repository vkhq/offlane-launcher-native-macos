import Foundation

/// The panel's side of the core, apart from AppKit: keys go to the
/// presentation state, what they lead to goes to the core (searches, runs,
/// ⌘K's list, undo, showing and hiding), and what comes back is handed to
/// the panel to draw. The panel only reads keys, draws and carries out what
/// it is told; the driver decides nothing the core decides.
@MainActor
public final class PanelDriver {
    /// What happens to the ⌘K panel.
    public enum ActionsChange: Sendable, Equatable {
        /// Open it with this list.
        case open(ActionsShown)
        /// The list for a new filter (the selection back at the first row).
        case list(ActionsShown)
        /// The action waiting for its second ↵, or none.
        case confirming(String?)
        case close
    }

    /// What the panel is drawn by, apart from its rows: the size the
    /// person chose, and the step of the first-run walkthrough to show.
    public struct Face: Equatable, Sendable {
        /// small, default or large (`Contract.LauncherSettingsStateInterfaceSize`).
        public var interfaceSize = InterfaceSize.standard
        /// Slim Start is on: only the search field shows until something
        /// is typed, where the core says so.
        public var slimStart = false
        public var walkthrough: Contract.Walkthrough?
        /// Combo Key is on (and with ⇧ or not): its hotkeys are written with ✦.
        public var comboKey: Contract.ComboShown?

        public init() {}
    }

    /// How long a note stays in the footer (the reference's two seconds).
    public static let noteMs: Double = 2000

    public private(set) var presentation = Presentation()
    private let core: any CoreCaller
    public let search: SearchLoop
    private let actionsCall = LatestCall<ActionsShown>()
    /// The latest answer for what is typed.
    private var answer: SearchAnswer?
    /// The latest answer for no text, kept across hides so the next show
    /// has its rows from its first frame (typed text's answers are never
    /// kept); dropped whenever it may be wrong.
    private var resting: SearchAnswer?
    /// What is drawn is the kept answer, not yet replaced by a fresh one
    /// this show.
    public private(set) var drawsResting = false
    /// The row the ⌘K panel is open for, and what is typed in its field.
    private var actionsFor: (itemId: String, filter: String)?
    /// When the ⌘K panel is open for a row of a view the core opened: that
    /// row and what is typed in the view (its actions run as the view's).
    private var actionsView: (item: Item, query: String)?
    /// A note in the footer, and when it goes.
    private var note: (text: String, until: Double)?
    /// Whether the panel is up (between `showing` and `hidden`).
    public private(set) var isShown = false
    private var timer: Task<Void, Never>?
    private var showTurn = 0
    /// The panel hides by itself once a note has been seen.
    private var laterHide = LaterHide()

    public private(set) var face = Face() {
        didSet { if face != oldValue { onFace(face) } }
    }
    /// The size, Slim Start or the walkthrough's step changed.
    public var onFace: (Face) -> Void = { _ in }
    /// A walkthrough's call failed: said in its bar.
    public var onWalkNote: (String) -> Void = { _ in }

    /// A view is open over the search (the panel's host says so).
    public var viewsOpen = false {
        didSet { if viewsOpen != oldValue { changed() } }
    }

    /// Only the search field is to show (Slim Start, as the core decides
    /// it for what it knows: `showsSlim`): nothing typed, and nothing here
    /// that has to be seen, a view, the walkthrough or a note.
    public var slim: Bool {
        guard face.slimStart, presentation.query.isEmpty, !viewsOpen, face.walkthrough == nil else {
            return false
        }
        if let note, now() < note.until { return false }
        return answer?.slim ?? true
    }

    /// What carries out the effects of a run's answer (the panel's host);
    /// without one, they are left alone with a log line.
    public weak var host: (any EffectHost)?

    /// Milliseconds on a steady clock.
    public var now: () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }
    /// What to draw has changed.
    public var onChange: (ResultsShown) -> Void = { _ in }
    public var onActions: (ActionsChange) -> Void = { _ in }
    /// The field's text is set by the launcher (↑ recall, Esc clearing it).
    public var onSetText: (String) -> Void = { _ in }
    public var onHide: () -> Void = {}
    public var onBack: () -> Void = {}
    /// ⌘/: the Launcher Keys page is to show.
    public var onKeys: () -> Void = {}
    /// A run's answer, for the panel to carry out what is left (hiding,
    /// views): called after the driver has taken what it shows (a note, the
    /// second ↵) and carried out its effects; a `pushView` effect comes as
    /// a pushed view.
    public var onRunResult: (Contract.RunResult) -> Void = { _ in }
    /// A call to the core failed.
    public var onError: (any Error) -> Void = { _ in }
    /// What the core holds changed (files or a link, for the chip in the
    /// search row); nil, nothing.
    public var onHeld: (Contract.HeldState?) -> Void = { _ in }
    /// What the core says is held (`launcher:held`, or a hold's answer).
    public private(set) var held: Contract.HeldState?
    /// The runs started from the launcher (`launcher:jobs`), for the cards
    /// under the search field, and where the keys are among them (nil:
    /// in the field).
    public private(set) var jobs: [Contract.QuickJob] = []
    public private(set) var cardFocus: JobCards.Focus?
    /// The runs or where the keys are among them changed.
    public var onJobs: () -> Void = {}
    private var jobsTold = JobCards.Announcer()
    /// Said to VoiceOver as runs start and end, once each.
    public var onJobsSaid: (String) -> Void = { _ in }

    /// The button of the view that asks for access to files the keys are
    /// on (nil: the search field).
    public private(set) var accessFocus: Int?
    /// Said to VoiceOver as the keys move between that view's buttons.
    public var onAccessSaid: (String) -> Void = { _ in }

    /// Whether a key has gone down that the panel hasn't taken yet (the app
    /// asks the system): an answer that comes meanwhile waits for it, as
    /// that key will most likely make it moot. Nil-like by default: never.
    public var keyWaiting: () -> Bool = { false }
    /// How long an answer waits for keys still to come before it is laid
    /// out anyway (ms), and how often it looks again.
    public var keyWaitMs = 100.0
    static let keyWaitStepMs = 2
    /// The answer waiting for a key, if any.
    private var waitingAnswer: Task<Void, Never>?

    /// What effects the core starts itself say while the panel isn't up
    /// (an item's hotkey, a timer): a note, for a small notice of its own.
    public var onNotice: (String) -> Void = { _ in }

    public init(core: any CoreCaller) {
        self.core = core
        search = SearchLoop(core: core)
        search.onAnswer = { [weak self] found in self?.take(found) }
        search.onError = { [weak self] error in self?.onError(error) }
        actionsCall.onAnswer = { [weak self] list in self?.take(list) }
        actionsCall.onError = { [weak self] error in self?.onError(error) }
    }

    // MARK: What is drawn

    /// The list, the footer and the numbers as they are now (the ⌘K panel
    /// is drawn from `onActions`).
    public var shown: ResultsShown {
        let found = answer
        let selected = presentation.selectedItem
        var footer: FooterShown?
        // The keys on a card's button: the bar names what ↵ does there.
        let card = JobCards.footerEntry(cardFocus, in: jobs)
        let entries = card.map { [$0] } ?? selected.flatMap { found?.footers[$0.id] } ?? []
        let said = note.flatMap { now() < $0.until ? $0.text : nil }
        // Runs under way, said at the left when there is no note.
        let details = JobCards.runningSummary(jobs)
        if !entries.isEmpty || said != nil || details != nil {
            footer = FooterShown(said: said, entries: entries, details: details)
        }
        // Only one thing is ever shown as having the keys: while a card's
        // button has them, no row is drawn selected (`shownSelected`).
        return ResultsShown(
            query: presentation.query, sections: slim ? [] : found?.sections ?? [],
            selected: card == nil ? presentation.selected : -1,
            numbers: presentation.numbers, aliases: found?.aliases ?? [:], notes: found?.notes ?? [],
            footer: footer, access: access, accessFocus: accessFocus, rowFooters: found?.footers)
    }

    /// Why the list is placed now (`ListPlace.Why`): the cards and what is
    /// held above it, its rows, what is typed, which show it is, and its
    /// selection.
    public var placeWhy: ListPlace.Why {
        let sections = slim ? [] : answer?.sections ?? []
        return ListPlace.Why(
            shown: ListPlace.shownKey(cards: jobs.count, held: held?.id), rows: ListPlace.rowsKey(sections),
            query: presentation.query, opened: showTurn, selected: presentation.selected,
            selectedId: presentation.selectedItem?.id, free: presentation.selection.free)
    }

    /// How the list is placed now, as what it is placed for changed:
    /// whether from its top (else just far enough to show the selected
    /// row); nil when nothing it is placed for changed (a run's progress,
    /// a note in the bar), so the scroll stays where it is. The person's
    /// last move is let go of once taken.
    public func placeList() -> Bool? {
        guard listPlace.take(placeWhy, movedTo: presentation.selection.movedTo) else { return nil }
        presentation.listPlaced()
        return listPlace.isFromTop
    }

    private var listPlace = ListPlace()

    /// The view that asks for access to files, as the core's answer for
    /// what is typed has it (only in the files view, until the person
    /// answers), drawn in place of the files.
    public var access: Contract.FileAccessView? {
        slim ? nil : answer?.access
    }

    private func changed() {
        onChange(shown)
        schedule()
    }

    // MARK: Showing and hiding

    /// The panel shows: the core is told (`launcher.shown`), and asked for
    /// what it keeps for the panel (`launcher.state`: the searches kept for
    /// ↑, how long the second ↵ may take) and what to show before anything
    /// is typed (the search for no text). The three are sent together, in
    /// that order, without waiting between them: the core handles one
    /// connection's requests in the order sent, so the search sees the new
    /// show. Until the search answers, the rows kept from the last show
    /// stay drawn (they were drawn as the panel hid).
    public func showing() {
        isShown = true
        showTurn += 1
        let turn = showTurn
        let core = core
        typedThisShow.set(!presentation.query.isEmpty)
        let typed = typedThisShow
        // Written and answered off the main actor, from the start: the
        // requests go out even while the main thread is busy. They are
        // written in turn with the keys' searches (`SearchLoop.writes`),
        // so a key typed as the panel shows is always written after them:
        // the core never sees the search for no text after a key's, and
        // never stops a key's search for it. Each answer is waited for and
        // decoded off the main actor too, and handed to it by one call
        // that doesn't wait: nothing on the main actor is ever suspended
        // on an answer, so a key finds it free.
        _ = search.writes.start { [weak self] () async throws -> @Sendable () async -> Void in
            let sent: Sent
            do {
                // Typed already (as it showed, or since): that search
                // answers; one for no text would only be stopped by it.
                sent = try await Self.write(core, search: { !typed.value })
            } catch {
                await self?.failed(error)
                throw error
            }
            return { [weak self] in
                // The rows first, as soon as their answer is here: never
                // after `state`'s or `shown`'s.
                if let search = sent.search {
                    do {
                        let first = SearchAnswer(try await search.answer(of: Contract.Methods.NativeSearch.self))
                        await self?.showed(first, turn: turn)
                    } catch {
                        await self?.failed(error)
                    }
                }
                // Then what the core keeps for the panel.
                do {
                    let kept = try await sent.state.answer(of: Contract.Methods.State.self)
                    await self?.showed(kept, turn: turn)
                } catch {
                    await self?.failed(error)
                }
                // `shown` may answer late or never: only its failing is said.
                do {
                    _ = try await sent.shown.answer(of: Contract.Methods.Shown.self)
                } catch {
                    await self?.failed(error)
                }
            }
        }
    }

    /// One of showing's requests couldn't be written, or failed.
    private func failed(_ error: any Error) {
        onError(error)
    }

    /// The search for no text answered: its rows are drawn.
    private func showed(_ first: SearchAnswer, turn: Int) {
        // Typed meanwhile: that search's rows are drawn instead.
        // Stopped by a key's search: never drawn.
        guard turn == showTurn, presentation.query.isEmpty, !first.superseded else { return }
        search.showing(first)
    }

    /// What the core keeps for the panel came.
    private func showed(_ kept: Contract.LauncherState, turn: Int) {
        guard turn == showTurn else { return }
        presentation.shown(
            past: kept.past, confirmMs: kept.confirmMs, moveKeys: kept.moveKeys,
            escapeCloses: kept.escapeKey == .close)
        face.interfaceSize = kept.interfaceSize.rawValue
        face.slimStart = kept.slimStart
        face.walkthrough = kept.walkthrough
        face.comboKey = kept.comboKey
        changed()
    }

    /// Whether something was typed since the panel last showed: read off
    /// the main actor as showing's requests are written.
    private let typedThisShow = SharedFlag()

    /// What showing sent, each answer still to come.
    struct Sent: Sendable {
        let shown: SentCall
        let state: SentCall
        /// The search for no text; nil when it wasn't asked.
        let search: SentCall?
    }

    /// Writes `launcher.shown`, `launcher.state` and (with `search`) the
    /// search for no text together, in that order, in one call on the
    /// connection, off the main actor. Nothing here waits for an answer.
    nonisolated static func write(_ core: any CoreCaller, search asks: @Sendable () -> Bool) async throws -> Sent {
        let search = asks()
        var requests = [
            try CoreRequest(Contract.Methods.Shown.self, Contract.Nothing()),
            try CoreRequest(Contract.Methods.State.self, Contract.Nothing()),
        ]
        if search {
            requests.append(try CoreRequest(
                Contract.Methods.NativeSearch.self, Contract.NativeSearchParams(text: "", seq: 0)))
        }
        let sent = try await core.sendAll(requests)
        guard sent.count == requests.count else { throw CoreCallError.lost }
        return Sent(shown: sent[0], state: sent[1], search: search ? sent[2] : nil)
    }

    /// The panel hid: everything stops and is reset, and the core is told.
    /// The rows for no text are kept and drawn at once, so the hidden
    /// panel holds them, laid out, for its next show.
    public func hidden() {
        showTurn += 1
        search.stop()
        waitingAnswer?.cancel()
        waitingAnswer = nil
        actionsCall.stop()
        timer?.cancel()
        timer = nil
        laterHide.cancel()
        presentation.hidden()
        answer = resting
        drawsResting = resting != nil
        if let resting { presentation.rowsArrived(resting.sections.flatMap(\.items), tabHolds: resting.tabHolds) }
        actionsFor = nil
        actionsView = nil
        note = nil
        accessFocus = nil
        // The cards go with the panel (ended runs are rows for a while).
        jobs = []
        cardFocus = nil
        onJobs()
        isShown = false
        let core = core
        Task { _ = try? await core.call(Contract.Methods.Hidden.self, Contract.Nothing()) }
        onChange(shown)
    }

    /// The rows kept for no text may be wrong now (the connection dropped
    /// or came back, pins or hidden items changed, the ranking was reset):
    /// they go. While the panel is up what is drawn stays until the next
    /// answer; while it is hidden, it is cleared.
    public func forgetResting() {
        resting = nil
        guard drawsResting else { return }
        drawsResting = false
        guard !isShown else { return }
        answer = nil
        presentation.rowsArrived([])
        onChange(shown)
    }

    /// Fixture mode: a recorded state taken over as drawn.
    public func adopt(_ recorded: ResultsShown, footers: [String: [FooterShown.Entry]] = [:]) {
        answer = SearchAnswer(
            sections: recorded.sections, notes: recorded.notes, aliases: recorded.aliases, footers: footers)
        presentation.adopt(query: recorded.query, rows: recorded.rows, selected: recorded.selected)
        presentation.rowsArrived(recorded.rows, tabHolds: answer?.tabHolds ?? [])
    }

    /// Fixture mode: the ⌘K panel was opened as recorded, for this row
    /// and filter.
    public func actionsOpened(for itemId: String, filter: String) {
        actionsFor = (itemId, filter)
        presentation.actionsShown(true)
    }

    // MARK: From the core

    /// An event from the core, by topic. New settings may change which
    /// rows there are for no text (pins, hidden items), so the kept ones go.
    public func event(_ topic: String, data: JSONValue) {
        if topic == "launcher:settings" { forgetResting() }
        // One of the things the walkthrough asks for was done (it is
        // ticked), or it ended: only where the core says which.
        // `null` ends it; a walkthrough that doesn't fit leaves it as it is.
        if topic == "launcher:context", let said = data.objectValue?["walkthrough"] {
            do {
                face.walkthrough = try said.decodeUnlessNull(Contract.Walkthrough.self)
                changed()
            } catch {
                ContractLog.note("\(topic)'s walkthrough: \(ContractLog.describe(error)), left as it is")
            }
        }
        // `null`: the core let go (a tool took the file, ✕, Esc), so the
        // chip goes; a state is shown; anything that doesn't fit leaves the
        // chip as it is.
        if topic == "launcher:held" {
            do {
                hold(try data.decodeUnlessNull(Contract.HeldState.self))
            } catch {
                ContractLog.note("\(topic): \(ContractLog.describe(error)), the chip left as it is")
            }
            return
        }
        // The core's wait for Full Disk Access ended by itself: access was
        // given, or time ran out.
        if topic == "launcher:file-access" {
            do {
                accessAnswered(try data.decode(Contract.FileAccessAnswer.self))
            } catch {
                ContractLog.note("\(topic): \(ContractLog.describe(error)), left as it is")
            }
            return
        }
        if topic == "launcher:jobs" {
            if let jobs = try? data.decode([Contract.QuickJob].self) { take(jobs: jobs) }
            return
        }
        // Runs that ended lately are rows for no text (Just Finished): the
        // rows kept go, and those shown are asked for again.
        if topic == "launcher:finished" {
            forgetResting()
            if isShown, presentation.query.isEmpty { search.refetch() }
            return
        }
        search.take(event: topic, data: data)
    }

    /// The runs as the core has them now: the keys stay on a card's button
    /// while it is there; as it goes, they go to the field.
    public func take(jobs new: [Contract.QuickJob]) {
        let was = jobs
        jobs = new
        cardFocus = JobCards.kept(cardFocus, was: was, now: new)
        if let said = jobsTold.say(new) { onJobsSaid(said) }
        onJobs()
        changed()
    }

    /// The keys go to a card's button (nil: back to the field), moved
    /// there by the person: no card takes them by itself.
    public func focusCard(_ focus: JobCards.Focus?) {
        guard focus != cardFocus else { return }
        cardFocus = focus.flatMap { f in jobs.contains { $0.id == f.job } ? f : nil }
        onJobs()
        // The bar names what ↵ does with them.
        changed()
    }

    /// ↵ or Space on the card's button that has the keys, or a click on
    /// the bar's entry for it: the core does it. True if a button has them.
    @discardableResult
    public func pressCard() -> Bool {
        guard let focus = cardFocus else { return false }
        guard let job = jobs.first(where: { $0.id == focus.job }) else { return true }
        let actions = JobCards.actions(job)
        if actions.indices.contains(focus.button) { jobAction(job.id, actions[focus.button]) }
        return true
    }

    /// ↑ from the field's first row: the first card's main button, if any.
    @discardableResult
    public func focusCards() -> Bool {
        guard let first = jobs.first else { return false }
        focusCard(JobCards.Focus(job: first.id))
        return true
    }

    /// A key on the cards (←/→ between a card's buttons, ↑/↓ between
    /// cards, past the ends back to the field).
    public func moveOnCards(_ move: JobCards.Move) {
        guard let focus = cardFocus else { return }
        focusCard(JobCards.move(move, from: focus, in: jobs))
    }

    /// One of a card's buttons, or ↵ on it: the core does it
    /// (`launcher.jobAction`) and says what to carry out; a question
    /// ("Cancel …? ⌘. again") is the bar's note. A run tried again has a
    /// new card, which takes no keys: they stay where they were, so one ↵
    /// after it never presses its button.
    public func jobAction(_ id: String, _ action: Contract.QuickJobAction) {
        let core = core
        let turn = showTurn
        Task { @MainActor [weak self] in
            do {
                let answer = try await core.call(
                    Contract.Methods.JobAction.self, Contract.JobActionParams(id: id, action: action))
                guard let self else { return }
                if turn == self.showTurn {
                    if let ask = answer.value.ask { self.say(ask) }
                }
                _ = await self.carryOut(answer.effects, turn: turn)
            } catch {
                guard let self else { return }
                if turn == self.showTurn { self.say(error is CoreCallError ? "\(error)" : error.localizedDescription) }
                self.onError(error)
            }
        }
    }

    /// ⌘.: cancels the run whose card has the keys, or else the newest
    /// under way; one that has ended is left as it is. True if one was.
    @discardableResult
    public func cancelRun() -> Bool {
        let job = cardFocus.flatMap { f in jobs.first { $0.id == f.job } } ?? jobs.first { $0.state == .running }
        guard let job, job.state == .running else { return false }
        jobAction(job.id, .cancel)
        return true
    }

    /// The person's settings, as the core has them now: the size, Slim
    /// Start, which ⌃ keys move the selection and what Esc does.
    public func take(settings: Contract.LauncherSettingsState) {
        presentation.keys(moveKeys: settings.moveKeys, escapeCloses: settings.escapeKey == .close)
        face.interfaceSize = settings.interfaceSize.rawValue
        face.slimStart = settings.slimStart
    }

    /// The walkthrough's button: the core gives the step after this one,
    /// or none when it was the last.
    public func walkNext() {
        guard let from = face.walkthrough?.step else { return }
        let core = core
        Task { @MainActor [weak self] in
            do {
                let next = try await core.call(
                    Contract.Methods.WalkthroughNext.self, Contract.WalkthroughNextParams(from: from))
                guard let self, self.face.walkthrough?.step == from else { return }
                self.face.walkthrough = next
                self.changed()
            } catch {
                self?.walkFailed(error)
            }
        }
    }

    /// Ends the walkthrough at once: it isn't shown again.
    public func walkSkip() {
        guard face.walkthrough != nil else { return }
        let core = core
        Task { @MainActor [weak self] in
            do {
                _ = try await core.call(Contract.Methods.WalkthroughSkip.self, Contract.Nothing())
                self?.face.walkthrough = nil
                self?.changed()
            } catch {
                self?.walkFailed(error)
            }
        }
    }

    /// The step is asked of the core again (the panel has the keys back
    /// from System Settings: Accessibility may be allowed now).
    public func walkRefresh() {
        guard let step = face.walkthrough?.step else { return }
        let core = core
        Task { @MainActor [weak self] in
            guard let kept = try? await core.call(Contract.Methods.State.self, Contract.Nothing()), let self,
                  self.face.walkthrough?.step == step else { return }
            self.face.walkthrough = kept.walkthrough
            self.changed()
        }
    }

    private func walkFailed(_ error: any Error) {
        onWalkNote(error is CoreCallError ? "\(error)" : error.localizedDescription)
        onError(error)
    }

    /// The connection came back, or fell behind: the rows kept for no text
    /// go, and what is shown is asked for again (only while the panel is
    /// up: the next show asks anyway).
    public func refetch() {
        forgetResting()
        if isShown { search.refetch() }
    }

    /// An answer for what is typed: laid out at once, unless a key is
    /// already down that the panel hasn't taken (typing fast, the main
    /// thread busy). Then it waits for that key, and goes if the key
    /// changed the text; it is laid out if the text stays, or after
    /// `keyWaitMs` whatever comes.
    private func take(_ found: SearchLoop.Answer) {
        waitingAnswer?.cancel()
        waitingAnswer = nil
        guard found.text == presentation.query else { return }
        guard keyWaiting() else { return lay(found) }
        let until = now() + keyWaitMs
        waitingAnswer = Task { @MainActor [weak self] in
            while let self, self.keyWaiting(), self.now() < until {
                try? await Task.sleep(for: .milliseconds(Self.keyWaitStepMs))
                if Task.isCancelled { return }
            }
            guard let self, !Task.isCancelled else { return }
            self.waitingAnswer = nil
            guard found.text == self.presentation.query, found.search.seq == self.search.seq else { return }
            self.lay(found)
        }
    }

    private func lay(_ found: SearchLoop.Answer) {
        answer = found.search
        // Slim, no row shows: none is there for the keys either.
        let rows = slim ? [] : found.search.sections.flatMap(\.items)
        let holds = found.search.tabHolds
        // The row the core says to select first (a run just ended), while
        // no key has been pressed.
        let first = found.search.selected
        if found.text.isEmpty {
            resting = found.search
            // A fresh answer in place of the kept rows: the row selected
            // stays selected if it is still there.
            if first == nil, drawsResting, let kept = presentation.selectedItem,
               let at = rows.firstIndex(where: { $0.id == kept.id }) {
                presentation.rowsArrived(rows, tabHolds: holds)
                presentation.keep(at: at)
            } else {
                presentation.rowsArrived(rows, tabHolds: holds, first: first)
            }
        } else {
            presentation.rowsArrived(rows, tabHolds: holds, first: first)
        }
        drawsResting = false
        answer = found.search
        // The keys stay on a button of the access view while it is there.
        if let at = accessFocus, !(found.search.access?.buttons.indices.contains(at) ?? false) { accessFocus = nil }
        changed()
    }

    private func take(_ list: ActionsShown) {
        guard let actionsFor else { return }
        var shown = list
        shown.filter = actionsFor.filter
        shown.confirming = presentation.confirming(at: now())
        if presentation.panel {
            onActions(.list(shown))
        } else {
            presentation.actionsShown(true)
            onActions(.open(shown))
        }
    }

    // MARK: Access to files

    /// A key with the view that asks for access to files up: whether the
    /// view took it (`FileAccessRules.step`); the field takes the rest.
    @discardableResult
    public func accessKey(_ key: FileAccessRules.Key, isRepeat: Bool = false) -> Bool {
        guard let view = access, presentation.panel == false,
              let step = FileAccessRules.step(key, view: view, focus: accessFocus, isRepeat: isRepeat) else {
            return false
        }
        switch step {
        case .choose(let choice):
            chooseAccess(choice)
        case .focus(let at):
            focusAccess(at)
        case .nothing:
            break
        case .toField:
            focusAccess(nil)
            return false
        }
        return true
    }

    /// The keys go to a button of the view (nil: back to the field), said
    /// to VoiceOver as they come to one.
    public func focusAccess(_ at: Int?) {
        let place = at.flatMap { access?.buttons.indices.contains($0) == true ? $0 : nil }
        guard place != accessFocus else { return }
        accessFocus = place
        if let place, let button = access?.buttons[place] { onAccessSaid(FileAccessRules.spoken(button)) }
        changed()
    }

    /// One of the view's buttons, clicked or pressed with its key: the core
    /// does what it needs first (opening System Settings, keeping the
    /// panel), carried out here, then says what to show next.
    public func chooseAccess(_ choice: Contract.FileAccessParamsChoice) {
        let core = core
        let turn = showTurn
        Task { @MainActor [weak self] in
            do {
                let reply = try await core.call(Contract.Methods.FileAccess.self, Contract.FileAccessParams(choice: choice))
                guard let self else { return }
                _ = await self.carryOut(reply.effects, turn: turn)
                if turn == self.showTurn { self.accessAnswered(reply.value) }
            } catch {
                guard let self else { return }
                if turn == self.showTurn { self.say(error is CoreCallError ? "\(error)" : error.localizedDescription) }
                self.onError(error)
            }
        }
    }

    /// What follows the core's answer (`afterFileAccess`): the files view
    /// asked again (the index has started, or the view changed, and the
    /// core's answer for the files view carries it as it is now, so no copy
    /// is kept here), or back to the main results with the words typed.
    func accessAnswered(_ answer: Contract.FileAccessAnswer) {
        guard isShown else { return }
        switch answer {
        case .files, .view:
            search.refetch()
        case .back:
            accessFocus = nil
            let text = FileAccessRules.backQuery(presentation.query)
            onSetText(text)
            if text == presentation.query { changed() } else { edited(text) }
        case .unknown:
            ContractLog.note("launcher.fileAccess: a next of \(answer.next) left alone")
        }
    }

    // MARK: Held

    /// What is held is now `state`: shown, and what is shown for it asked
    /// again (the core's search answers for what is held).
    private func hold(_ state: Contract.HeldState?) {
        guard state != held else { return }
        // Handed over anew: the keys go to the search field, a card's
        // button included, so one ↵ runs the selected row for it.
        if let state, state.id != held?.id, cardFocus != nil {
            cardFocus = nil
            onJobs()
        }
        held = state
        onHeld(state)
        forgetResting()
        if isShown { search.refetch() }
    }

    /// Something was dropped on the panel (`LauncherApp.tsx`'s `takeDrop`):
    /// text goes in the field; files (`paths`, added to what is held with
    /// ⌥) and a link are held by the core, the field emptied; a file not
    /// yet written is said to be so.
    public func drop(_ dropped: Dropped, paths: [String] = [], add: Bool = false) {
        switch dropped {
        case .nothing: return
        case .promise:
            if presentation.panel { closeActions() }
            return say(Dropped.promiseNote)
        case .text(let text):
            if presentation.panel { closeActions() }
            onSetText(text)
            edited(text)
            return
        case .files, .link:
            if presentation.panel { closeActions() }
            if !presentation.query.isEmpty {
                onSetText("")
                edited("")
            }
        }
        let core = core
        Task { @MainActor [weak self] in
            do {
                if case .link(let url) = dropped {
                    _ = try await core.call(Contract.Methods.HoldLink.self, Contract.HoldLinkParams(url: url))
                } else {
                    let answer = try await core.call(
                        Contract.Methods.HoldFiles.self, Contract.HoldFilesParams(paths: paths, add: add, via: .drop))
                    if let state = answer.flatMap(Self.heldState) { self?.hold(state) }
                }
            } catch {
                guard let self else { return }
                self.say(error is CoreCallError ? "\(error)" : error.localizedDescription)
                self.onError(error)
            }
        }
    }

    /// ⇥ (or the bar's Hold) on a row whose file it holds: the core holds
    /// it (`launcher.hold`) and says what is held, shown as a drop's is. If
    /// the core refuses, it says why in the bar, and the text the row was
    /// found with comes back if nothing has been typed since.
    func holdRow(_ itemId: String, typed: String) {
        let core = core
        let turn = showTurn
        Task { @MainActor [weak self] in
            do {
                let state = try await core.call(Contract.Methods.Hold.self, Contract.HoldParams(ids: [itemId]))
                guard let self, turn == self.showTurn else { return }
                if let state { return self.hold(state) }
                // Nothing held after all: the text comes back.
                self.putBack(typed)
            } catch {
                guard let self else { return }
                if turn == self.showTurn {
                    self.putBack(typed)
                    self.say(error is CoreCallError ? "\(error)" : error.localizedDescription)
                }
                self.onError(error)
            }
        }
    }

    /// The text a row was held from, back in the field if nothing has been
    /// typed since.
    private func putBack(_ typed: String) {
        guard !typed.isEmpty, presentation.query.isEmpty else { return }
        onSetText(typed)
        edited(typed)
    }

    /// What is held, from the core's answer to files given: without `show`
    /// it is what is held then (or nothing), in the shape of `HeldState`.
    nonisolated static func heldState(_ answer: Contract.HoldFilesAnswer) -> Contract.HeldState? {
        guard answer.id != nil, let data = try? JSONEncoder().encode(answer) else { return nil }
        return try? JSONDecoder().decode(Contract.HeldState.self, from: data)
    }

    /// Lets go of what is held (✕, Esc), or with `last`, of the file added
    /// last (⌫ with nothing typed): the core says what is held after.
    public func release(last: Bool = false) {
        guard let held else { return }
        if !last || held.count <= 1 { hold(nil) }
        let core = core
        Task { @MainActor [weak self] in
            do {
                _ = try await core.call(Contract.Methods.Release.self, Contract.ReleaseParams(last: last ? true : nil))
            } catch {
                self?.say(error is CoreCallError ? "\(error)" : error.localizedDescription)
                self?.onError(error)
            }
        }
    }

    /// Quick Look on what is held (its chip clicked, ⌘Y): its row that
    /// previews it, run as the core says (`HeldChip`'s `onPreview`); false
    /// if it has none.
    @discardableResult
    public func previewHeld() -> Bool {
        guard let row = held?.rows.first(where: { $0.file == .quickLook }) else { return false }
        ask(itemId: row.id, action: Contract.ActionId.`do`.rawValue, query: presentation.query)
        return true
    }

    // MARK: From the person

    /// The field's text changed, by the key that went down at `keyAt`
    /// (epoch ms, for the trace; nil, not known).
    public func edited(_ text: String, keyAt: Double? = nil) {
        guard text != presentation.query else { return }
        if !text.isEmpty { typedThisShow.set(true) }
        laterHide.key()
        // An answer waiting for this key is moot now.
        waitingAnswer?.cancel()
        waitingAnswer = nil
        let before = shown
        let wasSlim = slim
        search.keyAt = keyAt
        perform(presentation.edited(text, at: now()), typed: true)
        search.keyAt = nil
        // Until the new text's answer comes, the rows, the selection and
        // the footer stay as they were: when nothing drawn changed (the
        // first row was selected already, the panel as slim as it was),
        // nothing is handed on, so a key costs the list nothing.
        if slim == wasSlim, before.drawsSame(as: shown) { schedule() } else { changed() }
    }

    /// Whether the panel takes `key` from the field (the field keeps the
    /// rest).
    public func takes(_ key: Presentation.Key) -> Bool {
        presentation.takes(key, at: now())
    }

    /// A key went down.
    public func key(_ key: Presentation.Key, isRepeat: Bool = false) {
        laterHide.key()
        let before = presentation
        perform(presentation.key(key, isRepeat: isRepeat, at: now()))
        if presentation != before { changed() } else { schedule() }
    }

    public func commandUp() {
        presentation.commandUp()
        changed()
    }

    /// The panel lost the keys.
    public func blurred() {
        guard presentation.numbers else { return }
        presentation.blurred()
        changed()
    }

    /// The pointer is at (x, y) on the screen: once it has really moved, a
    /// note's hiding is called off.
    public func pointer(x: Double, y: Double) {
        guard laterHide.armed else { return }
        laterHide.pointer(x: x, y: y)
        if !laterHide.armed { schedule() }
    }

    /// The pointer is dragging a row out of the panel: the core says which
    /// files go with it (`launcher.dragOut`'s `dragOut` effect), if any.
    public func drag(_ item: Item) {
        let core = core
        let turn = showTurn
        Task { @MainActor [weak self] in
            do {
                let answer = try await core.call(Contract.Methods.DragOut.self, Contract.DragOutParams(id: item.id))
                _ = await self?.carryOut(answer.effects, turn: turn)
            } catch {
                self?.onError(error)
            }
        }
    }

    /// The pointer moved onto a row.
    public func pointed(at index: Int) {
        presentation.pointed(at: index)
        changed()
    }

    /// A row was clicked to run.
    public func clicked(_ item: Item) {
        run(item.id, action: nil, secondary: false)
    }

    /// What ↵ runs on a row: the first of its actions, as the core lists
    /// them; ⌘↵ runs what the core said for it (the search's `secondary`). Nil: the row has nothing for that key.
    public func action(for itemId: String, secondary: Bool) -> String? {
        if secondary { return answer?.secondary[itemId] }
        return (answer?.item(itemId) ?? presentation.rows.first { $0.id == itemId })?.actions.first
    }

    /// A row of a view the core opened is to run (↵ or a click there:
    /// `action`, the first of its actions; nil, as for ⌘↵, which the core
    /// gives views no word for, runs nothing), with what is typed in that
    /// view: its answer is carried out as a search row's is.
    public func runFromView(itemId: String, action: String?, query: String) {
        guard let action else { return }
        ask(itemId: itemId, action: action, query: query)
    }

    /// A form's answer that is a run's (done, or another view): shown and
    /// carried out as a run's.
    public func settleForm(_ result: Contract.RunResult) {
        let turn = showTurn
        Task { @MainActor [weak self] in
            await self?.settle(result, effects: [], action: "primary", turn: turn)
        }
    }

    /// Effects the core started itself (an item's hotkey, a timer, the
    /// menu bar), from a `launcher:screen` request: carried out as a run's,
    /// their notes said in the panel if it is up, else in a notice; whether
    /// all were carried out (false for a paste that couldn't be made).
    public func carryOutForCore(_ effects: [Effect]) async -> Bool {
        await carryOut(effects, turn: isShown ? showTurn : Self.unshown)
    }

    /// The turn of a run with no panel up.
    static let unshown = -1

    /// What is typed in the search field.
    public var query: String { presentation.query }

    /// What is typed in the ⌘K panel's field changed: the core lists the
    /// actions it finds for it.
    public func actionsFilter(_ filter: String) {
        guard let current = actionsFor, current.filter != filter else { return }
        actionsFor = (current.itemId, filter)
        askActions()
    }

    /// An action was chosen in the ⌘K panel: a view's row's runs with
    /// what is typed in its view.
    /// `asked`: what the menu asked about it first, said yes to (an action
    /// that can't be undone): the core's own second ask is then answered
    /// at once, however long the person took.
    public func runAction(_ action: ActionsShown.Action, asked: MenuAsk? = nil) {
        guard let itemId = actionsFor?.itemId else { return }
        if let view = actionsView, view.item.id == itemId {
            ask(itemId: itemId, action: action.id, query: view.query, with: action, asked: asked)
        } else {
            ask(itemId: itemId, action: action.id, query: presentation.query, with: action, asked: asked)
        }
    }

    /// ⌘K in a view the core opened (ListView.tsx's `onActions`): the
    /// panel for its selected row, `item`, asked of the core as a search
    /// row's is; closed again if it is open. A row with no actions opens
    /// nothing.
    public func toggleActions(forViewItem item: Item?, query: String) {
        if presentation.panel || actionsFor != nil { return closeActions() }
        guard let item, !item.actions.isEmpty else { return }
        actionsView = (item, query)
        actionsFor = (item.id, "")
        askActions()
    }

    /// The ⌘K panel closed (Esc in its field, ⌘K, a click outside it).
    public func actionsClosed() {
        guard presentation.panel || actionsFor != nil else { return }
        actionsCall.stop()
        actionsFor = nil
        actionsView = nil
        presentation.actionsShown(false)
        changed()
    }

    /// Carries out what a key led to; `typed`: the field already shows the
    /// text searched for.
    private func perform(_ intents: [Presentation.Intent], typed: Bool = false) {
        for intent in intents {
            switch intent {
            case .search(let text):
                if !typed { onSetText(text) }
                search.search(text)
            case .run(let itemId, let action, let secondary):
                run(itemId, action: action, secondary: secondary)
            case .searched(let text):
                let core = core
                Task { _ = try? await core.call(Contract.Methods.Searched.self, Contract.SearchedParams(text: text)) }
            case .openActions(let itemId):
                actionsView = nil
                actionsFor = (itemId, "")
                askActions()
            case .closeActions:
                actionsCall.stop()
                actionsFor = nil
                actionsView = nil
                onActions(.close)
            case .back: onBack()
            case .hide: onHide()
            case .keys: onKeys()
            case .hold(let itemId, let typed): holdRow(itemId, typed: typed)
            case .undo:
                let core = core
                Task { @MainActor [weak self] in
                    do {
                        let said = try await core.call(Contract.Methods.Undo.self, Contract.Nothing())
                        self?.say(said.isEmpty ? nil : said)
                        // What came back is listed again.
                        self?.refetch()
                    } catch {
                        self?.onError(error)
                    }
                }
            }
        }
    }

    private func askActions() {
        guard let actionsFor else { return }
        let core = core
        let viewItem = actionsView.flatMap { $0.item.id == actionsFor.itemId ? $0.item : nil }
        let item = viewItem ?? answer?.item(actionsFor.itemId) ?? presentation.rows.first { $0.id == actionsFor.itemId }
            ?? Item(id: actionsFor.itemId, source: "", title: "")
        let filter = actionsFor.filter
        actionsCall.ask { try await core.actions(for: item, filter: filter) }
    }

    private func run(_ itemId: String, action: String?, secondary: Bool) {
        // Search in Files: the files view, with what was typed carried
        // over (done by the launcher, as the Electron page does it).
        if itemId == RowLook.Known.searchFiles, action == nil, !secondary {
            let text = FileAccessRules.filesViewQuery(presentation.query)
            onSetText(text)
            edited(text)
            return
        }
        let label = action ?? (secondary ? "secondary" : "primary")
        guard let chosen = action ?? self.action(for: itemId, secondary: secondary) else {
            // Nothing for that key on this row.
            presentation.runAnswered(action: label, confirm: false, at: now())
            return changed()
        }
        ask(itemId: itemId, action: chosen, query: presentation.query, label: label)
    }

    /// Asks the core to run (`launcher.run`), then shows and carries out its
    /// answer; what is drawn only while the panel is still up for the show
    /// it was asked in.
    private func ask(
        itemId: String, action: String, query: String, label: String? = nil, with listed: ActionsShown.Action? = nil,
        asked: MenuAsk? = nil
    ) {
        let core = core
        let turn = showTurn
        let label = label ?? action
        Task { @MainActor [weak self] in
            do {
                let send = {
                    try await core.run(
                        itemId, action: action, query: query, toolId: listed?.toolId, choice: listed?.choice,
                        index: listed?.index)
                }
                var answer = try await send()
                // Already asked about in the menu: the core's second ask is
                // answered at once, and its note names what went.
                if let asked {
                    if case .done(let first) = answer.value, first.confirm == true { answer = try await send() }
                    if case .done(let done) = answer.value {
                        answer.value = .done(MenuAsk.doneNote(done, ask: asked))
                    }
                }
                await self?.settle(
                    answer.value, effects: answer.effects, action: label, turn: turn, asked: asked != nil)
            } catch {
                guard let self else { return }
                if turn == self.showTurn {
                    self.presentation.runAnswered(action: "", confirm: false, at: self.now())
                    self.say(error is CoreCallError ? "\(error)" : error.localizedDescription)
                }
                self.onError(error)
            }
        }
    }

    /// What a run's answer shows here (the second ↵ it waits for, a note,
    /// a note that then hides the panel), then its effects, carried out in
    /// order; the rest (hiding, views) is for the panel.
    private func settle(
        _ result: Contract.RunResult, effects: [Effect], action: String, turn: Int, asked: Bool = false
    ) async {
        if turn == showTurn {
            switch result {
            case .done(let done):
                // Asked again after the menu's own question: only said, the
                // menu it would be answered in closing.
                let asks = (done.confirm ?? false) && !asked
                // Done, with a note that ⌘Z undoes it: so it does, for a
                // while, though what found the row is still typed.
                let hid = action == Self.hideAction && done.toast != nil
                presentation.runAnswered(action: action, confirm: asks, hid: hid, at: now())
                if let delay = LaterHide.delay(done) {
                    if presentation.panel { closeActions() }
                    laterHide.arm(delay, at: now())
                } else if presentation.panel {
                    if asks { onActions(.confirming(action)) } else if !done.hide { closeActions() }
                }
                // After a run the keys are in the search field, a run's new
                // card taking none: one ↵ there runs the selected row, never
                // presses the card's button. They go to the cards only as
                // the person moves there (↑ from the first row).
                if cardFocus != nil {
                    cardFocus = nil
                    onJobs()
                }
                if let toast = done.toast, !done.hide { say(toast) } else { changed() }
            case .push:
                presentation.runAnswered(action: action, confirm: false, at: now())
                if presentation.panel { closeActions() }
                changed()
            case .unknown:
                break
            }
        }
        _ = await carryOut(effects, turn: turn)
        // Hidden meanwhile (an effect hid it, or the person did): nothing of
        // it is for a later show.
        if turn == showTurn { onRunResult(result) }
    }

    /// Carries out effects in order, until one fails (said as the note);
    /// whether all were carried out.
    private func carryOut(_ effects: [Effect], turn: Int) async -> Bool {
        guard !effects.isEmpty else { return true }
        guard let host else {
            ContractLog.note("no host to carry out \(effects.map(\.kind).joined(separator: ", "))")
            return false
        }
        for effect in effects {
            do {
                switch effect {
                case .hide:
                    host.hidePanel()
                case .show:
                    host.showPanel()
                case .keepOpen:
                    host.keepOpen()
                case .toast(let toast):
                    tell(toast.text, turn: turn)
                case .pushView(let push):
                    onRunResult(.push(Contract.PushedView(viewId: push.viewId, view: push.view)))
                case .open(let open):
                    try await host.open(open)
                case .reveal(let reveal):
                    try await host.reveal(reveal.paths)
                case .copy(let copy):
                    try host.copy(copy)
                case .paste(let paste):
                    if await !host.paste(paste) {
                        tell(Self.couldNotPaste, turn: turn)
                        return false
                    }
                case .quickLook(let look):
                    try host.quickLook(look.path)
                case .openPage(let page):
                    try await host.openPage(page.request)
                case .dragOut(let drag):
                    _ = host.dragOut(drag.files)
                case .expand(let expand):
                    // Typed in another app: nothing is said in the panel if
                    // it couldn't, as the keyword stays where it was typed.
                    if await !host.expand(expand) { return false }
                case .airDrop(let drop):
                    try await host.airDrop(drop.files)
                case .beep:
                    host.beep()
                case .sound(let sound):
                    host.sound(sound.sound)
                case .menuBarNote(let note):
                    host.menuBarNote(note.text)
                case .openWindow(let open):
                    // One of Offlane's own windows: the app opens those, and
                    // this launcher has none to show yet. Noted and passed
                    // over, as an effect it doesn't know is.
                    ContractLog.note("effect openWindow (\(open.window)) is not carried out here")
                    continue
                case .unknown:
                    // Noted as it was read.
                    continue
                }
            } catch {
                tell(error is EffectError ? "\(error)" : error.localizedDescription, turn: turn)
                onError(error)
                return false
            }
        }
        return true
    }

    /// The action that hides or disables a row (⌘K's Disable Command).
    static let hideAction = Contract.ActionId.hideItem.rawValue

    /// Said when a paste couldn't be made (no Accessibility, a password
    /// field has the keys, the app went); the clipboard is as it was.
    public static let couldNotPaste = "Couldn’t paste into the app in front"

    /// A note: in the footer for the show it belongs to, in a notice when
    /// no panel is up.
    private func tell(_ text: String, turn: Int) {
        if turn == showTurn && isShown { say(text) } else if turn == Self.unshown { onNotice(text) }
    }

    private func closeActions() {
        actionsCall.stop()
        actionsFor = nil
        actionsView = nil
        presentation.actionsShown(false)
        onActions(.close)
    }

    private func say(_ text: String?) {
        if let text { note = (text, now() + Self.noteMs) }
        changed()
    }

    /// Wakes at the next time something shown changes by itself: the
    /// numbers showing, "Press ↵ Again" or a note going.
    private func schedule() {
        timer?.cancel()
        let times = [presentation.commandHold.due, presentation.confirm.endsAt, note?.until, laterHide.due]
            .compactMap { $0 }
        guard let next = times.min() else { return }
        let wait = max(0, next - now())
        timer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(wait.rounded(.up)) + 1))
            guard !Task.isCancelled, let self else { return }
            let at = self.now()
            let hadConfirm = self.presentation.confirm.waiting != nil
            self.presentation.tick(at: at)
            if hadConfirm, self.presentation.confirm.waiting == nil, self.presentation.panel {
                self.onActions(.confirming(nil))
            }
            if let note = self.note, at >= note.until { self.note = nil }
            if self.laterHide.fire(at: at) { return self.onHide() }
            self.changed()
        }
    }
}

/// A flag set on one thread and read on another.
final class SharedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return on
    }

    func set(_ value: Bool) {
        lock.lock()
        on = value
        lock.unlock()
    }
}
