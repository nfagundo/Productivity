import Foundation
import SwiftData
import Testing
@testable import Productivity

@MainActor
struct NoteStoreTests {
    @Test func everySavedVersionIsKept() throws {
        let container = try NoteStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let note = try NoteStore.create(text: "one", in: context)
        try NoteStore.save(text: "two", to: note, in: context)
        try NoteStore.save(text: "two", to: note, in: context)
        #expect(note.text == "two")
        #expect(Set((note.revisions ?? []).map(\.text)) == ["one", "two"])
        #expect(note.revisions?.count == 2)

        context.delete(note)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<NoteRevision>()) == 0)
    }

    @Test func fingerprintIgnoresOrderButNotContent() throws {
        let container = try NoteStore.makeContainer(inMemory: true)
        let a = try NoteStore.create(text: "a", in: container.mainContext)
        let b = try NoteStore.create(text: "b", in: container.mainContext)
        let code = NoteStore.fingerprint(of: [a, b])
        #expect(code == NoteStore.fingerprint(of: [b, a]))
        #expect(code != NoteStore.fingerprint(of: [a]))
        b.text = "changed"
        #expect(code != NoteStore.fingerprint(of: [a, b]))
    }
}

@MainActor
struct TrialTests {
    @Test func activityOnlyCountsUnbrokenTime() {
        let activity = AppActivity()
        let start = Date(timeIntervalSince1970: 1000)
        activity.update(isActive: true, now: start)
        activity.update(isActive: true, now: start + 50)
        #expect(activity.wasActive(since: start + 10))
        activity.update(isActive: false)
        activity.update(isActive: true, now: start + 100)
        #expect(!activity.wasActive(since: start + 10))
    }

    @Test func logSurvivesRelaunch() throws {
        let name = "TrialTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let trial = AlarmTrial(label: "a", scheduledFor: .now)
        let log = TrialLog<AlarmTrial>(key: "k", defaults: defaults)
        log.add(trial)
        log.update(trial.id) { $0.reported = .late }
        #expect(TrialLog<AlarmTrial>(key: "k", defaults: defaults).trials.first?.verdict == .late)
    }

    @Test func alarmVerdicts() {
        let due = Date(timeIntervalSince1970: 1000)
        var trial = AlarmTrial(label: "a", scheduledFor: due)
        #expect(!trial.needsReport(now: due + 5))
        #expect(trial.needsReport(now: due + 11))
        trial.reported = .missed
        #expect(trial.verdict == .missed)
        trial.firedAt = due + 2
        #expect(trial.verdict == .missed)   // Started, but the user never heard it.
        trial.reported = nil
        #expect(trial.verdict == .onTime)
        trial.firedAt = due + 60
        #expect(trial.verdict == .late)
    }

    @Test func checksNeedEnoughEvidence() {
        #expect(Check.sync(seconds: []).state == .waiting)
        #expect(Check.sync(seconds: Array(repeating: 5, count: 10)).state == .passed)
        #expect(Check.sync(seconds: Array(repeating: 45, count: 10)).state == .failed)

        let good = AlarmTrial(label: "a", scheduledFor: .now, reported: .onTime)
        let missed = AlarmTrial(label: "a", scheduledFor: .now, reported: .missed)
        #expect(Check.alarms(Array(repeating: good, count: 19)).state == .waiting)
        #expect(Check.alarms(Array(repeating: good, count: 20)).state == .passed)
        #expect(Check.alarms([good, missed]).state == .failed)

        let quick = ScanTrial(characters: 400, errorRate: 0.02, reviewSeconds: 30, blocks: 1, datesCorrect: 1)
        let slow = ScanTrial(characters: 400, errorRate: 0.4, reviewSeconds: 300, blocks: 1, datesCorrect: 0)
        #expect(Check.scans(Array(repeating: quick, count: 16) + Array(repeating: slow, count: 4)).state == .passed)
        #expect(Check.scans(Array(repeating: quick, count: 15) + Array(repeating: slow, count: 5)).state == .failed)
    }
}
