import Foundation

nonisolated enum AlarmVerdict: String, Codable, CaseIterable {
    case onTime = "On time"
    case late = "Late"
    case missed = "Never rang"
}

nonisolated struct AlarmTrial: Codable, Identifiable, Sendable {
    /// How late an alarm may be and still count as on time.
    static let tolerance: TimeInterval = 10

    var id = UUID()
    var label: String
    var scheduledFor: Date
    /// When it rang, recorded only if the app could measure it reliably.
    var firedAt: Date?
    var stoppedAt: Date?
    var reported: AlarmVerdict?

    var delay: TimeInterval? { firedAt?.timeIntervalSince(scheduledFor) }

    /// What the user reports wins. A measured time only shows when the system
    /// started the alarm, not whether anyone could see or hear it.
    var verdict: AlarmVerdict? {
        reported ?? delay.map { $0 <= Self.tolerance ? .onTime : .late }
    }

    func needsReport(now: Date = .now) -> Bool {
        verdict == nil && now > scheduledFor.addingTimeInterval(Self.tolerance)
    }
}
