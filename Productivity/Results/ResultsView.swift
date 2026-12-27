import SwiftUI

/// Whether a test has passed. The targets are starting points, not standards.
nonisolated struct Check: Identifiable {
    enum State: String {
        case waiting = "Needs more tests"
        case passed = "Passed"
        case failed = "Below target"
    }

    var name: String
    var target: String
    var result: String
    var state: State
    var id: String { name }

    static func sync(seconds: [Double]) -> Check {
        let median = seconds.median
        return Check(
            name: "Sync", target: "10 timed notes arrive, median under 30 s",
            result: median.map { "\(seconds.count) timed, median \(Int($0)) s" } ?? "0 timed",
            state: seconds.count < 10 ? .waiting : (median ?? .infinity) < 30 ? .passed : .failed)
    }

    static func alarms(_ trials: [AlarmTrial]) -> Check {
        let verdicts = trials.compactMap(\.verdict)
        let bad = verdicts.count { $0 != .onTime }
        return Check(
            name: "Alarms", target: "20 alarms, none late or missed",
            result: "\(verdicts.count) judged, \(bad) late or missed",
            state: bad > 0 ? .failed : verdicts.count < 20 ? .waiting : .passed)
    }

    static func scans(_ trials: [ScanTrial]) -> Check {
        let faster = trials.count(where: \.beatTyping)
        let error = trials.map(\.errorRate).median
        let blocks = trials.reduce(0) { $0 + $1.blocks }
        let dates = trials.reduce(0) { $0 + $1.datesCorrect }
        return Check(
            name: "Handwriting", target: "20 pages, at least 16 quicker to correct than to type",
            result: error.map {
                "\(trials.count) pages, \(faster) quicker, median \($0.formatted(.percent.precision(.fractionLength(1)))) corrected, \(dates) of \(blocks) dates right"
            } ?? "0 pages",
            state: trials.count < 20 ? .waiting
                : Double(faster) >= 0.8 * Double(trials.count) ? .passed : .failed)
    }
}

struct ResultsView: View {
    private var checks: [Check] {
        [.sync(seconds: SyncMonitor.shared.arrivals.trials.map(\.seconds)),
         .alarms(AlarmService.shared.log.trials),
         .scans(ScanLog.shared.trials)]
    }

    private var summary: String {
        (["Phase 0 results, \(Device.name), \(Date.now.formatted(date: .abbreviated, time: .shortened))"]
            + checks.map { "\($0.name): \($0.state.rawValue). \($0.result). Target: \($0.target)." })
            .joined(separator: "\n")
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(checks) { check in
                    Section(check.name) {
                        LabeledContent("Status") {
                            Text(check.state.rawValue)
                                .foregroundStyle(check.state == .passed ? .green : check.state == .failed ? .red : .secondary)
                        }
                        LabeledContent("So far", value: check.result)
                        LabeledContent("Target", value: check.target)
                    }
                }
                Section {
                    ShareLink("Share results", item: summary)
                } footer: {
                    Text("Results stay on the device where you ran the test. Shared results never include your notes.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Results")
        }
    }
}
