import Foundation
import Observation
#if os(iOS)
import AlarmKit
import AppIntents
import SwiftUI
#else
import UserNotifications
#endif

enum AlarmServiceError: LocalizedError {
    case notAllowed
    case inPast

    var errorDescription: String? {
        switch self {
        case .notAllowed: "Alarms aren't allowed. Turn them on for Productivity in Settings, then try again."
        case .inPast: "Pick a time in the future."
        }
    }
}

/// Schedules alarms with AlarmKit on iPhone and local notifications on Mac,
/// where AlarmKit doesn't exist. Mac alerts obey Focus and the volume setting.
@Observable
final class AlarmService {
    static let shared = AlarmService()
    let log = TrialLog<AlarmTrial>(key: "alarmTrials")

    func schedule(label: String, at date: Date) async throws {
        guard date > .now else { throw AlarmServiceError.inPast }
        let trial = AlarmTrial(label: label, scheduledFor: date)
        try await platformSchedule(trial)
        log.add(trial)
    }

    func cancel(_ trial: AlarmTrial) {
        platformCancel(trial.id)
        log.remove(trial.id)
    }

    #if os(iOS)
    nonisolated struct Metadata: AlarmMetadata {}

    func start() {
        Task {
            for await alarms in AlarmManager.shared.alarmUpdates { record(alarms) }
        }
    }

    func refresh() async {}

    private func record(_ alarms: [Alarm]) {
        let now = Date.now
        for alarm in alarms where alarm.state == .alerting {
            log.update(alarm.id) { trial in
                // If the app was suspended, this update may be long overdue,
                // so leave the trial for the user to report instead.
                if trial.firedAt == nil, AppActivity.shared.wasActive(since: trial.scheduledFor) {
                    trial.firedAt = now
                }
            }
        }
    }

    private func platformSchedule(_ trial: AlarmTrial) async throws {
        let manager = AlarmManager.shared
        var state = manager.authorizationState
        if state == .notDetermined { state = try await manager.requestAuthorization() }
        guard state == .authorized else { throw AlarmServiceError.notAllowed }
        // The permission prompt may have sat unanswered past the alarm time.
        guard trial.scheduledFor > .now else { throw AlarmServiceError.inPast }

        let alert = AlarmPresentation.Alert(title: "\(trial.label)")
        let attributes = AlarmAttributes<Metadata>(
            presentation: AlarmPresentation(alert: alert), tintColor: .orange)
        _ = try await manager.schedule(id: trial.id, configuration: .alarm(
            schedule: .fixed(trial.scheduledFor), attributes: attributes,
            stopIntent: StopAlarmIntent(alarmID: trial.id.uuidString)))
    }

    private func platformCancel(_ id: UUID) {
        try? AlarmManager.shared.cancel(id: id)   // Already fired alarms no longer exist.
    }
    #else
    private let presenter = NotificationPresenter()

    func start() {
        UNUserNotificationCenter.current().delegate = presenter
    }

    /// macOS records the delivery time itself, so this works even if the app was closed.
    func refresh() async {
        let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
            .map { ($0.request.identifier, $0.date) }
        for (identifier, date) in delivered { recordDelivery(identifier, at: date) }
    }

    fileprivate func recordDelivery(_ identifier: String, at date: Date) {
        guard let id = UUID(uuidString: identifier) else { return }
        log.update(id) { trial in
            if trial.firedAt == nil { trial.firedAt = date }
        }
    }

    private func platformSchedule(_ trial: AlarmTrial) async throws {
        let center = UNUserNotificationCenter.current()
        let allowed: Bool
        do {
            allowed = try await center.requestAuthorization(options: [.alert, .sound])
        } catch UNError.notificationsNotAllowed {
            allowed = false
        }
        guard allowed else { throw AlarmServiceError.notAllowed }
        guard trial.scheduledFor > .now else { throw AlarmServiceError.inPast }
        let content = UNMutableNotificationContent()
        content.title = trial.label
        content.body = "Alarm set for \(trial.scheduledFor.formatted(date: .omitted, time: .shortened))"
        content.sound = .default
        let parts = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: trial.scheduledFor)
        try await center.add(UNNotificationRequest(
            identifier: trial.id.uuidString, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }

    private func platformCancel(_ id: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id.uuidString])
    }
    #endif
}

#if os(iOS)
/// Runs when the user stops a ringing alarm, even from the lock screen.
struct StopAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop alarm"
    static let isDiscoverable = false

    @Parameter(title: "Alarm ID") var alarmID: String

    init() {}
    init(alarmID: String) { self.alarmID = alarmID }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) {
            try? AlarmManager.shared.stop(id: id)
            await MainActor.run { AlarmService.shared.log.update(id) { $0.stoppedAt = .now } }
        }
        return .result()
    }
}
#else
private final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let identifier = notification.request.identifier
        let date = notification.date
        await MainActor.run { AlarmService.shared.recordDelivery(identifier, at: date) }
        return [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let identifier = response.notification.request.identifier
        let date = response.notification.date
        await MainActor.run { AlarmService.shared.recordDelivery(identifier, at: date) }
    }
}
#endif
