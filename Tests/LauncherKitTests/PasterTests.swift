import Foundation
import Testing

@testable import LauncherKit

/// A Mac as the reference's selection tests make one: a clipboard, an app in
/// front that pastes what is there on ⌘V and copies on ⌘C, Accessibility,
/// secure input.
@MainActor
private final class FakeMac: PasteSystem {
    static let text = Paster.textType

    var count = 1
    var board: PasteboardItems = [[
        PasteboardEntry(text, Data("mine".utf8)), PasteboardEntry("public.html", Data("<b>mine</b>".utf8)),
    ]]
    var front: Int? = 10
    var isTrusted = true
    var secure = false
    var selected: String?
    /// What the app in front pasted.
    var pasted: [String] = []
    /// What ⌘C puts there.
    var copies: String?
    var activated: [Int] = []
    var tooBig = false
    var lefts = 0
    /// Every key pressed, in order.
    var presses: [PostedKeys] = []
    var onPaste: () -> Void = {}

    func put(_ items: PasteboardItems) -> Int {
        board = items
        count += 1
        return count
    }

    var text: String {
        board.first?.first { $0.type == Self.text }.map { String(decoding: $0.data, as: UTF8.self) } ?? ""
    }

    var changeCount: Int { count }
    func readItems(maxBytes: Int) -> PasteboardItems? { tooBig ? nil : board }
    func writeItems(_ items: PasteboardItems) -> Int? { put(items) }
    func readText() -> String { text }
    var frontmostPid: Int? { front }

    func activate(_ pid: Int) -> Bool {
        activated.append(pid)
        return true
    }

    func selectedText(_ pid: Int) -> String? { selected }

    func post(_ keys: PostedKeys) -> Bool {
        switch keys {
        case .commandV:
            pasted.append(text)
            onPaste()
        case .commandC:
            if let copies { _ = put([[PasteboardEntry(Self.text, Data(copies.utf8))]]) }
        case .left:
            lefts += 1
        default:
            break
        }
        presses.append(keys)
        return true
    }

    var secureInput: Bool { secure }
    var trusted: Bool { isTrusted }
}

@MainActor
private final class Made {
    let mac = FakeMac()
    var loaded = true
    var hidden = 0
    var held: [Bool] = []
    var onHide: () -> Void = {}
    lazy var paster = Paster(
        system: { [unowned self] in self.loaded ? self.mac : nil },
        hidePanel: { [unowned self] in
            self.hidden += 1
            self.onHide()
        },
        holdHistory: { [unowned self] on in self.held.append(on) },
        wait: { _ in await Task.yield() })
}

/// The reference's `selection.test.ts`, case for case.
@MainActor
@Suite struct PastingTests {
    @Test func putsItInTheAppInFrontAndTheClipboardBack() async {
        let made = Made()
        let before = made.mac.board
        #expect(await made.paster.paste(.text("old copy")))
        #expect(made.mac.pasted == ["old copy"])
        #expect(made.hidden == 1)
        #expect(made.mac.board == before)
    }

    @Test func whatPassesThroughIsMarkedSoThatNothingKeepsIt() async {
        let made = Made()
        var types: [String] = []
        made.mac.onPaste = { types = made.mac.board[0].map(\.type) }
        _ = await made.paster.paste(.png(Data("png".utf8)))
        #expect(types.contains("public.png"))
        #expect(types.contains("org.nspasteboard.TransientType"))
    }

    @Test func thenTakesTheCursorBackOnlyInTheSameAppAndNotTooFar() async {
        let made = Made()
        #expect(await made.paster.paste(.text("Dear , hi"), cursorBack: 5))
        #expect(made.mac.lefts == 5)

        let far = Made()
        _ = await far.paster.paste(.text("x"), cursorBack: 501)
        #expect(far.mac.lefts == 0)

        // Another app came to the front once it was pasted.
        let moved = Made()
        moved.mac.onPaste = { moved.mac.front = 99 }
        _ = await moved.paster.paste(.text("x"), cursorBack: 3)
        #expect(moved.mac.lefts == 0)

        // A password field took the keys.
        let secure = Made()
        secure.mac.onPaste = { secure.mac.secure = true }
        _ = await secure.paster.paste(.text("x"), cursorBack: 3)
        #expect(secure.mac.lefts == 0)
    }

    @Test func somethingCopiedMeanwhileIsntUndone() async {
        let made = Made()
        made.mac.onPaste = { _ = made.mac.put([[PasteboardEntry(FakeMac.text, Data("copied since".utf8))]]) }
        #expect(await made.paster.paste(.text("x")))
        #expect(made.mac.text == "copied since")
    }

    @Test func notIfItIsntAllowedCantBeOrAPasswordFieldHasTheKeys() async {
        let refusals: [(Made) -> Void] = [
            { $0.mac.isTrusted = false },
            { $0.mac.secure = true },
            { $0.loaded = false },
        ]
        for refuse in refusals {
            let made = Made()
            refuse(made)
            #expect(!made.paster.ready)
            #expect(!(await made.paster.paste(.text("x"))))
            #expect(made.mac.pasted.isEmpty)
            #expect(made.mac.count == 1)
            #expect(made.hidden == 0)
        }
    }

    @Test func neverIntoAnAppThatWasntInFront() async {
        let made = Made()
        made.onHide = { made.mac.front = 99 }
        #expect(!(await made.paster.paste(.text("x"))))
        #expect(made.mac.pasted.isEmpty)
        #expect(made.mac.activated == [10])
        #expect(made.mac.text == "mine")
    }

    @Test func norIntoAPasswordFieldThatTakesTheKeysMeanwhile() async {
        let made = Made()
        made.onHide = { made.mac.secure = true }
        #expect(!(await made.paster.paste(.text("x"))))
        #expect(made.mac.pasted.isEmpty)
        #expect(made.mac.text == "mine")
    }

    @Test func tooMuchToPutBackIsLeftAsPasted() async {
        let made = Made()
        made.mac.tooBig = true
        #expect(await made.paster.paste(.text("x")))
        #expect(made.mac.text == "x")
    }

    @Test func oneAtATime() async {
        let made = Made()
        async let first = made.paster.paste(.text("a"))
        async let second = made.paster.paste(.text("b"))
        let both = await [first, second]
        #expect(both.filter { $0 }.count == 1)
        #expect(made.mac.pasted.count == 1)
    }
}

@MainActor
@Suite struct SelectedTextTests {
    @Test func isAskedOfTheAppAndTheClipboardLeftAlone() async {
        let made = Made()
        made.mac.selected = "a word"
        let found = await made.paster.selectedText()
        #expect(found?.text == "a word" && found?.via == .ax)
        #expect(made.mac.count == 1)
    }

    @Test func nothingSelectedIsNothing() async {
        let made = Made()
        made.mac.selected = ""
        made.mac.copies = "the whole line"
        #expect(await made.paster.selectedText() == nil)
        #expect(made.mac.count == 1)
    }

    @Test func isCopiedWhereTheAppDoesntSayAndTheClipboardPutBack() async {
        let made = Made()
        made.mac.copies = "a word"
        let found = await made.paster.selectedText()
        #expect(found?.text == "a word" && found?.via == .copy)
        #expect(made.mac.text == "mine")
        #expect(made.held == [true, false])
    }

    @Test func anAppThatDoesntAnswerCommandCGivesNothing() async {
        let made = Made()
        #expect(await made.paster.selectedText() == nil)
        #expect(made.mac.text == "mine")
        #expect(made.held == [true, false])
    }

    @Test func notWithoutAccessibility() async {
        let made = Made()
        made.mac.isTrusted = false
        made.mac.selected = "a word"
        #expect(await made.paster.selectedText() == nil)
    }
}

/// The core's `carryOutExpansion`, in its order: ⌫ for what was typed, the
/// snippet pasted with its formatting beside it, the clipboard put back,
/// the delimiter typed again and the cursor moved back.
@MainActor
@Suite struct ExpandingTests {
    private func effect(erase: Double = 3, retype: Contract.EffectExpandRetype? = .space, back: Int? = nil) -> Contract.EffectExpand {
        Contract.EffectExpand(
            erase: erase, content: Contract.ExpansionContent(text: "Hello", html: "<b>Hello</b>"),
            retype: retype, cursorBack: back)
    }

    @Test func takesBackWhatWasTypedPastesAndTypesTheDelimiterAgain() async {
        let made = Made()
        let before = made.mac.board
        var types: [String] = []
        made.mac.onPaste = { types = made.mac.board[0].map(\.type) }
        #expect(await made.paster.expand(effect(back: 2)))
        #expect(made.mac.presses == [.delete, .delete, .delete, .commandV, .space, .left, .left])
        #expect(made.mac.pasted == ["Hello"])
        #expect(types.contains("public.html"))
        #expect(types.contains("org.nspasteboard.TransientType"))
        #expect(made.mac.board == before)
        // The panel has no part in it.
        #expect(made.hidden == 0)
    }

    @Test func nothingIsPressedWhileAPasswordFieldHasTheKeys() async {
        let made = Made()
        made.mac.secure = true
        #expect(await !made.paster.expand(effect()))
        #expect(made.mac.presses.isEmpty)
    }

    @Test func notWhenItCantPutTheClipboardBackOrIsAskedForTooMuch() async {
        let full = Made()
        full.mac.tooBig = true
        #expect(await !full.paster.expand(effect()))
        #expect(full.mac.presses.isEmpty)

        let odd = Made()
        #expect(await !odd.paster.expand(effect(erase: 1.5)))
        #expect(await !odd.paster.expand(effect(erase: 10_000)))
        #expect(odd.mac.presses.isEmpty)
    }

    @Test func somethingCopiedMeanwhileIsntUndone() async {
        let made = Made()
        made.mac.onPaste = { _ = made.mac.put([[PasteboardEntry(FakeMac.text, Data("copied since".utf8))]]) }
        #expect(await made.paster.expand(effect(retype: nil)))
        #expect(made.mac.text == "copied since")
        #expect(made.mac.presses.last == .commandV)
    }
}
