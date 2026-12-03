import LauncherKit
import XCTest

final class AwayNoticeTests: XCTestCase {
    func testEveryStatusButConnectedSaysSomething() {
        XCTAssertNil(AwayNotice.forStatus(.connected))
        XCTAssertEqual(AwayNotice.forStatus(.connecting)?.kind, .connecting)
        XCTAssertEqual(AwayNotice.forStatus(.connecting)?.offersOpen, false)
        XCTAssertEqual(AwayNotice.forStatus(.reconnecting)?.kind, .notRunning)
        XCTAssertEqual(AwayNotice.forStatus(.stopped)?.kind, .notRunning)
        XCTAssertEqual(AwayNotice.forStatus(.refused("not Offlane"))?.kind, .refused)
        for status in [CoreConnection.Status.reconnecting, .stopped, .refused("x")] {
            let notice = AwayNotice.forStatus(status)
            XCTAssertEqual(notice?.offersOpen, true, "\(status)")
            XCTAssertFalse(notice?.title.isEmpty ?? true)
            XCTAssertNotNil(notice?.detail)
        }
        XCTAssertEqual(AwayNotice(kind: .notRunning).title, "Offlane isn’t running")
        XCTAssertFalse(AwayNotice(kind: .notFound).offersOpen)
    }
}
