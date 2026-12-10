import Foundation
import Testing

@testable import LauncherKit

/// The job cards read runs as the Electron launcher reads them from the
/// core's quickJobs.ts (golden/jobs.json, from scripts/gen-golden-jobs.mjs):
/// each card's buttons and their words, the bar's words for runs under
/// way, and what VoiceOver is told as runs start and end.
struct JobCardsTests {
    struct Golden: Decodable {
        struct Case: Decodable {
            let job: Contract.QuickJob
            let actions: [String]
        }
        struct Summary: Decodable {
            let jobs: [Contract.QuickJob]
            let said: String?
        }
        let titles: [String: String]
        let cases: [Case]
        let summaries: [Summary]
        let announced: [Summary]
    }

    static func golden() throws -> Golden {
        let url = Repo.root.appendingPathComponent("Tests/LauncherKitTests/Fixtures/golden/jobs.json")
        return try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }

    @Test func eachCardsButtonsAreTheReferences() throws {
        let golden = try Self.golden()
        #expect(golden.cases.count == 36)
        for one in golden.cases {
            #expect(JobCards.actions(one.job).map(\.rawValue) == one.actions, "\(one.job)")
        }
        for (action, title) in golden.titles {
            #expect(JobCards.title(Contract.QuickJobAction(rawValue: action)) == title)
        }
    }

    @Test func theBarAndVoiceOverSayWhatTheReferenceSays() throws {
        let golden = try Self.golden()
        for one in golden.summaries {
            #expect(JobCards.runningSummary(one.jobs) == one.said)
        }
        var announcer = JobCards.Announcer()
        for one in golden.announced {
            #expect(announcer.say(one.jobs) == one.said)
        }
    }

    @Test func theKeysAmongTheCards() {
        let running = Contract.QuickJob(
            id: "a", toolId: "t", label: "x", title: "Converting x", detail: "", state: .running, made: 0)
        var done = running
        done.id = "b"
        done.state = .done
        done.made = 1
        let jobs = [running, done]
        let first = JobCards.Focus(job: "a")
        #expect(JobCards.move(.right, from: first, in: jobs) == JobCards.Focus(job: "a", button: 1))
        #expect(JobCards.move(.right, from: JobCards.Focus(job: "a", button: 1), in: jobs)?.button == 1)
        #expect(JobCards.move(.left, from: first, in: jobs) == first)
        #expect(JobCards.move(.down, from: first, in: jobs) == JobCards.Focus(job: "b"))
        #expect(JobCards.move(.up, from: first, in: jobs) == nil, "back to the field")
        #expect(JobCards.move(.down, from: JobCards.Focus(job: "b"), in: jobs) == nil)
        // It ends: its buttons change, the keys go to its new main one.
        var ended = running
        ended.state = .done
        ended.made = 1
        #expect(JobCards.kept(JobCards.Focus(job: "a", button: 1), was: [running], now: [ended]) == first)
        #expect(JobCards.kept(JobCards.Focus(job: "b", button: 2), was: jobs, now: jobs)?.button == 2)
        #expect(JobCards.kept(first, was: jobs, now: [done]) == nil, "gone")
    }
}
