import CryptoKit
import Foundation
import SwiftData

// CloudKit rules: every property needs a default, relationships are optional,
// and nothing can be unique. Once this schema is deployed to production,
// fields can be added but not renamed, removed, or switched to encrypted.

@Model
final class Note {
    var id: UUID = UUID()
    @Attribute(.allowsCloudEncryption) var text: String = ""
    /// The date the writing belongs to, which for a scan is the date on the page.
    var entryDate: Date = Date.now
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var originDeviceID: String = ""
    var originDeviceName: String = ""
    @Attribute(.externalStorage, .allowsCloudEncryption) var scanImage: Data?
    @Relationship(deleteRule: .cascade, inverse: \NoteRevision.note) var revisions: [NoteRevision]?

    @MainActor init(text: String, entryDate: Date = .now, scanImage: Data? = nil) {
        self.text = text
        self.entryDate = entryDate
        self.scanImage = scanImage
        originDeviceID = Device.id
        originDeviceName = Device.name
    }

    var title: String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.isEmpty ? "Empty note" : line
    }
}

/// CloudKit keeps only the last write to `Note.text`. Revisions are separate
/// records, so when two devices edit the same note, both versions survive.
@Model
final class NoteRevision {
    var id: UUID = UUID()
    @Attribute(.allowsCloudEncryption) var text: String = ""
    var savedAt: Date = Date.now
    var deviceName: String = ""
    var note: Note?

    @MainActor init(text: String) {
        self.text = text
        deviceName = Device.name
    }
}

enum NoteStore {
    static var isSyncEnabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "SyncEnabled") as? String == "YES"
    }

    static var cloudContainer: String {
        Bundle.main.object(forInfoDictionaryKey: "CloudContainer") as? String ?? ""
    }

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([Note.self, NoteRevision.self])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: isSyncEnabled && !inMemory ? .private(cloudContainer) : .none
        )
        return try ModelContainer(for: schema, configurations: configuration)
    }

    @discardableResult
    static func create(text: String, entryDate: Date = .now, scanImage: Data? = nil,
                       in context: ModelContext) throws -> Note {
        let note = Note(text: text, entryDate: entryDate, scanImage: scanImage)
        context.insert(note)
        addRevision(to: note, in: context)
        try context.save()
        return note
    }

    static func save(text: String, to note: Note, in context: ModelContext) throws {
        guard text != note.text else { return }
        note.text = text
        note.updatedAt = .now
        addRevision(to: note, in: context)
        try context.save()
    }

    private static func addRevision(to note: Note, in context: ModelContext) {
        let revision = NoteRevision(text: note.text)
        context.insert(revision)
        revision.note = note
    }

    /// A short code computed from every note. Two devices showing the same code
    /// hold the same notes, so any lost or stale note is visible at a glance.
    static func fingerprint(of notes: [Note]) -> String {
        let content = notes
            .map { "\($0.id.uuidString)\u{1F}\($0.text)" }
            .sorted()
            .joined(separator: "\u{1E}")
        return SHA256.hash(data: Data(content.utf8)).prefix(3)
            .map { String(format: "%02X", $0) }.joined()
    }
}
