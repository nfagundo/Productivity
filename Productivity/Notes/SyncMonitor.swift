import CloudKit
import CoreData
import Observation

struct SyncArrival: Codable, Identifiable {
    var id: UUID
    var fromDevice: String
    var seconds: Double
    var seenAt: Date
}

@Observable
final class SyncMonitor {
    static let shared = SyncMonitor()

    private(set) var status = NoteStore.isSyncEnabled ? "Checking iCloud…" : "Off (this device only)"
    private(set) var lastError: String?
    let arrivals = TrialLog<SyncArrival>(key: "syncArrivals")
    @ObservationIgnored private var seen: Set<UUID>?

    func start() {
        guard NoteStore.isSyncEnabled else { return }
        Task {
            for await note in NotificationCenter.default.notifications(
                named: NSPersistentCloudKitContainer.eventChangedNotification
            ).compactMap({ notification -> Event? in Event(notification) }) {
                handle(note)
            }
        }
        Task { await checkAccount() }
    }

    private func checkAccount() async {
        do {
            switch try await CKContainer(identifier: NoteStore.cloudContainer).accountStatus() {
            case .available: status = "iCloud ready"
            case .noAccount: status = "Not signed in to iCloud"
            case .restricted: status = "iCloud is restricted on this device"
            default: status = "iCloud is temporarily unavailable"
            }
        } catch {
            status = "iCloud check failed"
            lastError = error.localizedDescription
        }
    }

    private func handle(_ event: Event) {
        if let error = event.error {
            status = "\(event.kind) failed"
            lastError = error
        } else if let endDate = event.endDate {
            status = "\(event.kind) finished \(endDate.formatted(date: .omitted, time: .standard))"
            lastError = nil
        } else {
            status = "\(event.kind)…"
        }
    }

    /// Times notes that arrive from other devices. The clock starts when the
    /// other device saved the note, so differing device clocks add error.
    func observe(_ notes: [Note], now: Date = .now) {
        let ids = Set(notes.map(\.id))
        defer { seen = ids.union(seen ?? []) }
        guard let seen else { return }   // First look: everything is already old.
        for note in notes where !seen.contains(note.id)
            && note.originDeviceID != Device.id
            && AppActivity.shared.wasActive(since: note.createdAt) {
            arrivals.add(SyncArrival(id: note.id, fromDevice: note.originDeviceName,
                                     seconds: max(0, now.timeIntervalSince(note.createdAt)), seenAt: now))
        }
    }

    private nonisolated struct Event: Sendable {
        var kind: String
        var endDate: Date?
        var error: String?

        init?(_ notification: Notification) {
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event else { return nil }
            switch event.type {
            case .setup: kind = "Setup"
            case .import: kind = "Download"
            case .export: kind = "Upload"
            @unknown default: kind = "Sync"
            }
            endDate = event.endDate
            error = event.error?.localizedDescription
        }
    }
}
