import Foundation
import Testing

@testable import LauncherKit

/// Starting again after Offlane.app is replaced: the version on disk read
/// against this process's, with a fake bundle reader and a fake clock.
@MainActor
@Suite struct UpdateWatchTests {
    /// The world the watch sees, set by each test.
    @MainActor
    final class World {
        var onDisk: String? = "41"
        var shown = false
        var restarts: [(String, String)] = []
        var lines: [String] = []
        /// The minute's tick, as the watch asked for it.
        var tick: (@MainActor () -> Void)?
        var cancelled = 0

        func watch(running: String? = "41") -> UpdateWatch {
            UpdateWatch(UpdateWatch.Deps(
                running: running,
                onDisk: { self.onDisk },
                panelBusy: { self.shown },
                restart: { self.restarts.append(($0, $1)) },
                every: { seconds, run in
                    #expect(seconds == 60)
                    self.tick = run
                    return { self.cancelled += 1 }
                },
                log: { self.lines.append($0) }))
        }

        func minutes(_ n: Int) {
            for _ in 0..<n { tick?() }
        }
    }

    @Test func sameVersionDoesNothing() {
        let world = World()
        let watch = world.watch()
        watch.start()
        world.minutes(5)
        watch.check(.wake)
        watch.check(.disconnected)
        #expect(world.restarts.isEmpty)
        #expect(world.lines.isEmpty)
    }

    @Test func aNewVersionStartsAgainOnTheMinute() {
        let world = World()
        let watch = world.watch()
        watch.start()
        world.minutes(1)
        world.onDisk = "42"
        world.minutes(1)
        #expect(world.restarts.count == 1)
        #expect(world.restarts.first?.0 == "41")
        #expect(world.restarts.first?.1 == "42")
        #expect(world.lines == ["Offlane Launcher was updated (41 → 42); starting again."])
        // The minute's look stops once the new copy is started.
        #expect(world.cancelled == 1)
    }

    @Test func wakesAndLostConnectionsLookToo() {
        for reason in [UpdateWatch.Reason.wake, .disconnected] {
            let world = World()
            let watch = world.watch()
            world.onDisk = "42"
            watch.check(reason)
            #expect(world.restarts.count == 1)
        }
    }

    @Test func noRestartWhileThePanelShows() {
        let world = World()
        let watch = world.watch()
        watch.start()
        world.shown = true
        world.onDisk = "42"
        world.minutes(3)
        watch.check(.wake)
        #expect(world.restarts.isEmpty)
        #expect(watch.waiting == "42")
        // Put away: started then, once.
        world.shown = false
        watch.panelHidden()
        #expect(world.restarts.count == 1)
        watch.panelHidden()
        world.minutes(2)
        #expect(world.restarts.count == 1)
    }

    @Test func oneRestartPerChange() {
        let world = World()
        let watch = world.watch()
        watch.start()
        world.onDisk = "42"
        world.minutes(1)
        // The copy started didn't end this one (it failed to open, say):
        // the same version on disk isn't started again.
        watch.check(.wake)
        watch.check(.disconnected)
        watch.panelHidden()
        #expect(world.restarts.count == 1)
        // Replaced again: that one is.
        world.onDisk = "43"
        watch.check(.wake)
        #expect(world.restarts.map(\.1) == ["42", "43"])
    }

    @Test func noLoopWhenTheVersionOnDiskCantBeRead() {
        let world = World()
        let watch = world.watch()
        watch.start()
        world.onDisk = nil
        world.minutes(10)
        watch.check(.wake)
        watch.check(.disconnected)
        watch.panelHidden()
        #expect(world.restarts.isEmpty)
        #expect(world.lines.isEmpty)
    }

    @Test func putBackWhileShownStartsNothing() {
        let world = World()
        let watch = world.watch()
        world.shown = true
        world.onDisk = "42"
        watch.check(.timer)
        world.onDisk = "41"
        watch.check(.timer)
        world.shown = false
        watch.panelHidden()
        #expect(world.restarts.isEmpty)
        #expect(watch.waiting == nil)
    }

    @Test func aBuildThatIsntABundleNeverLooks() {
        let world = World()
        let watch = world.watch(running: nil)
        watch.start()
        #expect(world.tick == nil)
        world.onDisk = "42"
        watch.check(.wake)
        #expect(world.restarts.isEmpty)
    }

    @Test func versionReadFromInfoPlistOnDisk() throws {
        let bundle = FileManager.default.temporaryDirectory
            .appendingPathComponent("update-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: bundle) }
        let contents = bundle.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        // Missing: nothing.
        #expect(BundleVersion.onDisk(bundle: bundle) == nil)
        let plist = contents.appendingPathComponent("Info.plist")
        func write(_ version: String) throws {
            let data = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleVersion": version, "CFBundleShortVersionString": "0.7.2"],
                format: .xml, options: 0)
            try data.write(to: plist)
        }
        try write("41")
        #expect(BundleVersion.onDisk(bundle: bundle) == "41")
        // Read afresh each time, as the file is replaced.
        try write("42")
        #expect(BundleVersion.onDisk(bundle: bundle) == "42")
        // Half written: nothing.
        try Data("<?xml version".utf8).write(to: plist)
        #expect(BundleVersion.onDisk(bundle: bundle) == nil)
    }

    @Test func theNewCopyWaitsForTheOld() {
        #expect(AfterUpdate.oldProcess(in: ["/x/Offlane Launcher"]) == nil)
        #expect(AfterUpdate.oldProcess(in: ["/x"] + AfterUpdate.arguments(oldProcess: 812)) == 812)
        #expect(AfterUpdate.oldProcess(in: ["/x", "--after-pid"]) == nil)

        // Not started by an old copy: at once.
        var started = 0
        AfterUpdate.wait(for: nil, alive: { _ in true }, later: { _, _ in Issue.record("waited") }) { started += 1 }
        #expect(started == 1)

        // The old one ends after three looks: started then, not before.
        var looks = 0
        var pending: [@MainActor () -> Void] = []
        started = 0
        AfterUpdate.wait(for: 812, alive: { pid in
            #expect(pid == 812)
            looks += 1
            return looks < 4
        }, later: { _, run in pending.append(run) }) { started += 1 }
        while !pending.isEmpty {
            #expect(started == 0)
            pending.removeFirst()()
        }
        #expect(started == 1)
        #expect(looks == 4)

        // One that never ends: started after the limit all the same.
        started = 0
        var waited: Double = 0
        AfterUpdate.wait(for: 812, alive: { _ in true }, later: { seconds, run in
            waited += seconds
            pending.append(run)
        }) { started += 1 }
        while !pending.isEmpty { pending.removeFirst()() }
        #expect(started == 1)
        #expect(abs(waited - AfterUpdate.limit) < 0.5)
    }
}
