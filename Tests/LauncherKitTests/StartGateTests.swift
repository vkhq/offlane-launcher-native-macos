import Foundation
import Testing

@testable import LauncherKit

/// Starting from Offlane's bundle only once it is whole: a fake clock, fake
/// bundle reads and a fake process.
@MainActor
@Suite struct StartGateTests {
    @MainActor
    final class World {
        var now: Double = 0
        /// What the clock will run, by when.
        var queue: [(at: Double, run: @MainActor () -> Void)] = []
        var versions: [String?] = ["1.3.7", "0.7.5"]
        var valid = true
        var lines: [String] = []
        /// When each start happened.
        var starts: [Double] = []
        /// How long each started process lives (by start); nil: for good.
        var lives: [Double?] = []
        /// Bundle changes to make at given times.
        var changes: [(at: Double, change: @MainActor (World) -> Void)] = []
        var fails = false

        func gate() -> StartGate {
            StartGate("the core", deps: StartGate.Deps(
                now: { self.now },
                later: { seconds, run in self.queue.append((self.now + seconds, run)) },
                versions: { self.versions },
                signed: { done in done(self.valid) },
                log: { self.lines.append($0) }
            )) { done in
                let at = self.now
                self.starts.append(at)
                if self.fails { return done(.failed("no program")) }
                let life = self.lives.count >= self.starts.count ? self.lives[self.starts.count - 1] : nil
                done(.running(alive: { life.map { self.now - at < $0 } ?? true }))
            }
        }

        /// Runs the clock on to `end`.
        func run(until end: Double) {
            while true {
                for change in changes where change.at <= now { change.change(self) }
                changes.removeAll { $0.at <= now }
                guard let index = queue.indices.min(by: { queue[$0].at < queue[$1].at }), queue[index].at <= end + 1e-9
                else { break }
                let next = queue.remove(at: index)
                now = max(now, next.at)
                for change in changes where change.at <= now { change.change(self) }
                changes.removeAll { $0.at <= now }
                next.run()
            }
            now = max(now, end)
        }
    }

    @Test func aWholeBundleStartsAfterThreeSeconds() {
        let world = World()
        let gate = world.gate()
        gate.request()
        world.run(until: 2.9)
        #expect(world.starts.isEmpty)
        world.run(until: 3.0)
        #expect(world.starts == [3.0])
        #expect(world.lines.first?.contains("waiting for a whole bundle before starting the core") == true)
    }

    @Test func aVersionThatChangesRestartsTheThreeSeconds() {
        let world = World()
        world.changes = [(2.0, { $0.versions = ["1.3.8", "0.7.5"] })]
        let gate = world.gate()
        gate.request()
        world.run(until: 4.9)
        #expect(world.starts.isEmpty)
        world.run(until: 10)
        #expect(world.starts == [5.0])
    }

    @Test func aMissingVersionHoldsTheStart() {
        let world = World()
        world.versions = ["1.3.7", nil]
        world.changes = [(4.0, { $0.versions = ["1.3.8", "0.7.6"] })]
        let gate = world.gate()
        gate.request()
        world.run(until: 20)
        #expect(world.starts == [7.0])
    }

    @Test func aBadSignatureHoldsTheStart() {
        let world = World()
        world.valid = false
        world.changes = [(10.0, { $0.valid = true })]
        let gate = world.gate()
        gate.request()
        world.run(until: 9.9)
        #expect(world.starts.isEmpty)
        #expect(gate.phase == .waiting(attempt: 1))
        world.run(until: 30)
        #expect(world.starts.count == 1)
        #expect(world.starts[0] >= 10)
        #expect(world.lines.contains { $0.contains("signature isn't valid") })
    }

    @Test func aStartThatEndsAtOnceIsTriedAgainThreeTimesAtMost() {
        let world = World()
        world.lives = [1, 1, 1, 1]
        let gate = world.gate()
        gate.request()
        world.run(until: 200)
        #expect(world.starts.count == 3)
        // Each try waits for a whole bundle again first.
        for (a, b) in zip(world.starts, world.starts.dropFirst()) { #expect(b - a >= 3 + 1) }
        #expect(gate.phase == .parked)
        let parked = world.lines.filter { $0.contains("wasn't started") }
        #expect(parked.count == 1)
        #expect(parked.first?.contains("3 times") == true)
        // Nothing more until asked again.
        world.run(until: 400)
        #expect(world.starts.count == 3)
    }

    @Test func aParkedGateTriesAgainWhenNudged() {
        let world = World()
        world.lives = [1, 1, 1]
        let gate = world.gate()
        gate.request()
        world.run(until: 200)
        #expect(gate.phase == .parked)
        gate.again()
        world.run(until: 300)
        #expect(world.starts.count == 4)
        #expect(gate.phase == .idle)
    }

    @Test func aStartThatLivesPastTenSecondsIsNotTriedAgain() {
        let world = World()
        world.lives = [10.5]
        let gate = world.gate()
        var stayed: [Double] = []
        gate.onStayed = { stayed.append(world.now) }
        gate.request()
        world.run(until: 200)
        #expect(world.starts == [3.0])
        #expect(stayed == [13.0])
        #expect(gate.phase == .idle)
        // Only a gate that gave up is nudged.
        gate.again()
        world.run(until: 300)
        #expect(world.starts == [3.0])
    }

    @Test func aStartThatFailsIsTriedAgain() {
        let world = World()
        world.fails = true
        let gate = world.gate()
        gate.request()
        world.run(until: 200)
        #expect(world.starts.count == 3)
        #expect(gate.phase == .parked)
    }

    @Test func noWholeBundleInSixtySecondsStartsNothing() {
        let world = World()
        world.valid = false
        let gate = world.gate()
        gate.request()
        world.run(until: 59.4)
        #expect(gate.phase == .waiting(attempt: 1))
        world.run(until: 61)
        #expect(gate.phase == .parked)
        #expect(world.starts.isEmpty)
        #expect(world.lines.last?.contains("wasn't whole within 60 s") == true)
        world.run(until: 300)
        #expect(world.starts.isEmpty)
    }

    @Test func aSecondRequestWhileWaitingIsTheSameStart() {
        let world = World()
        let gate = world.gate()
        gate.request()
        world.run(until: 1)
        gate.request()
        world.run(until: 30)
        #expect(world.starts == [3.0])
    }
}
