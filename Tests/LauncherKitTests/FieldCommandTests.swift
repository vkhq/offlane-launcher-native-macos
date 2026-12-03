import Testing

@testable import LauncherKit

@Suite struct FieldCommandTests {
    @Test func keysTheLauncherTakes() {
        #expect(FieldCommand(selector: "moveUp:") == .up)
        #expect(FieldCommand(selector: "moveDown:") == .down)
        #expect(FieldCommand(selector: "insertTab:") == .tab)
        #expect(FieldCommand(selector: "insertBacktab:") == .backtab)
        #expect(FieldCommand(selector: "cancelOperation:") == .escape)
        #expect(FieldCommand(selector: "insertNewline:") == .enter)
        #expect(FieldCommand(selector: "deleteBackward:") == .backspace)
    }

    @Test func editingStaysInTheField() {
        for selector in ["moveLeft:", "moveRight:", "moveToBeginningOfLine:", "deleteForward:",
                         "selectAll:", "moveWordLeft:", "insertText:", "noop:"] {
            #expect(FieldCommand(selector: selector) == nil, "\(selector)")
        }
    }
}
