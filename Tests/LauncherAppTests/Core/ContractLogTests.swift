#if canImport(AppKit)
import Foundation
import LauncherKit
import OSLog
import XCTest

/// The contract's lines reach the unified log, under the launcher's
/// subsystem and the contract's category, so `log show` finds them on an
/// installed Mac.
final class ContractLogTests: XCTestCase {
    func testALineReachesTheUnifiedLog() async throws {
        let start = Date().addingTimeInterval(-1)
        let marker = "unifiedlogcheck\(UUID().uuidString.prefix(8).lowercased())"
        // A request this launcher doesn't know is noted with its name.
        let request = try JSONValue.object(["request": .string(marker)]).decode(Contract.LauncherScreenRequest.self)
        guard case .unknown = request else { return XCTFail("\(marker) was taken as a request this launcher knows") }

        let predicate = NSPredicate(
            format: "subsystem == %@ AND category == %@", ContractLog.subsystem, ContractLog.category)
        var found: [String] = []
        let deadline = Date().addingTimeInterval(10)
        repeat {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            found = try store.getEntries(at: store.position(date: start), matching: predicate)
                .compactMap { ($0 as? OSLogEntryLog)?.composedMessage }
                .filter { $0.contains(marker) }
            if !found.isEmpty { break }
            try await Task.sleep(for: .milliseconds(200))
        } while Date() < deadline
        XCTAssertEqual(found.count, 1, "the line wasn't in the unified log")
        XCTAssertEqual(
            found.first, "ignored a LauncherScreenRequest with request \"\(marker)\", which this launcher doesn't know")
    }
}
#endif
