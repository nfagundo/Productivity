import Foundation
import Observation
#if os(iOS)
import UIKit
#endif

/// Knows how long the app has been continuously in the foreground.
///
/// Sync and alarm timings are only trustworthy if the app was open the whole
/// time. Otherwise "when we noticed" is just "when the app was next opened".
@Observable
final class AppActivity {
    static let shared = AppActivity()
    private(set) var activeSince: Date?

    func update(isActive: Bool, now: Date = .now) {
        if isActive {
            activeSince = activeSince ?? now
        } else {
            activeSince = nil
        }
    }

    func wasActive(since date: Date) -> Bool {
        guard let activeSince else { return false }
        return activeSince <= date
    }
}

enum Device {
    static let id: String = {
        let key = "deviceID"
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: key)
        return new
    }()

    static var name: String {
        #if os(iOS)
        UIDevice.current.name
        #else
        Host.current().localizedName ?? "Mac"
        #endif
    }
}

/// A small list of test results kept on this device only.
@Observable
final class TrialLog<Trial: Codable & Identifiable> {
    private(set) var trials: [Trial]
    @ObservationIgnored private let key: String
    @ObservationIgnored private let defaults: UserDefaults

    init(key: String, defaults: UserDefaults = .standard) {
        self.key = key
        self.defaults = defaults
        trials = defaults.data(forKey: key)
            .flatMap { try? JSONDecoder().decode([Trial].self, from: $0) } ?? []
    }

    func add(_ trial: Trial) {
        trials.insert(trial, at: 0)
        save()
    }

    func update(_ id: Trial.ID, _ change: (inout Trial) -> Void) {
        guard let index = trials.firstIndex(where: { $0.id == id }) else { return }
        change(&trials[index])
        save()
    }

    func remove(_ id: Trial.ID) {
        trials.removeAll { $0.id == id }
        save()
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(trials), forKey: key)
    }
}

nonisolated extension Collection where Element == Double {
    var median: Double? {
        guard !isEmpty else { return nil }
        let sorted = self.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
