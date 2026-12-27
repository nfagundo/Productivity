import SwiftData
import SwiftUI

struct NotesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Note.entryDate, order: .reverse) private var notes: [Note]
    @State private var search = ""
    @State private var path: [Note] = []
    @State private var errorMessage: String?
    private let sync = SyncMonitor.shared

    private var visible: [Note] {
        search.isEmpty ? notes : notes.filter { $0.text.localizedStandardContains(search) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Sync") {
                    LabeledContent("Status", value: sync.status)
                    if let error = sync.lastError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                    LabeledContent("Match code") {
                        Text(NoteStore.fingerprint(of: notes)).monospaced()
                    }
                    Button("Add timed test note", systemImage: "stopwatch") {
                        create("Sync test from \(Device.name) at \(Date.now.formatted(date: .omitted, time: .standard))")
                    }
                }
                Section("Notes") {
                    ForEach(visible) { note in
                        NavigationLink(value: note) { NoteRow(note: note) }
                    }
                    .onDelete(perform: delete)
                    if visible.isEmpty {
                        Text(search.isEmpty ? "No notes yet." : "No matches.").foregroundStyle(.secondary)
                    }
                }
            }
            .searchable(text: $search)
            .navigationTitle("Notes")
            .navigationDestination(for: Note.self) { NoteEditor(note: $0) }
            .toolbar {
                Button("New note", systemImage: "square.and.pencil") {
                    if let note = create("") { path = [note] }
                }
            }
            .onChange(of: notes.map(\.id), initial: true) { sync.observe(notes) }
            .errorAlert($errorMessage)
        }
    }

    @discardableResult
    private func create(_ text: String) -> Note? {
        do {
            return try NoteStore.create(text: text, in: context)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func delete(at offsets: IndexSet) {
        let doomed = offsets.map { visible[$0] }
        doomed.forEach(context.delete)
        do { try context.save() } catch { errorMessage = error.localizedDescription }
    }
}

private struct NoteRow: View {
    let note: Note

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(note.title).lineLimit(1)
            HStack {
                Text(note.entryDate, format: .dateTime.year().month().day())
                Text(note.originDeviceName)
                if note.scanImage != nil { Image(systemName: "doc.viewfinder").accessibilityLabel("Scanned") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

struct NoteEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var note: Note
    @State private var draft = ""
    /// The text this draft was based on. If the note no longer matches it,
    /// another device changed the note while it was open here.
    @State private var base = ""
    @State private var showingHistory = false
    @State private var errorMessage: String?

    private var changedElsewhere: Bool { note.text != base }

    var body: some View {
        VStack(alignment: .leading) {
            if changedElsewhere {
                HStack {
                    Text("This note changed on another device.")
                    Spacer()
                    Button("Load that version") { load() }
                }
                .font(.callout)
                .padding(.horizontal)
            }
            DatePicker("Date", selection: $note.entryDate, displayedComponents: .date)
                .padding(.horizontal)
            TextEditor(text: $draft)
                .font(.body)
                .padding(.horizontal, 12)
        }
        .padding(.top, 8)
        .navigationTitle(note.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            Button("History", systemImage: "clock.arrow.circlepath") {
                save()
                showingHistory = true
            }
        }
        .sheet(isPresented: $showingHistory) {
            RevisionList(note: note) { restored in
                draft = restored
                save()
            }
        }
        .onAppear(perform: load)
        .onDisappear(perform: save)
        .onChange(of: scenePhase) { _, phase in if phase != .active { save() } }
        .errorAlert($errorMessage)
    }

    private func load() {
        draft = note.text
        base = note.text
    }

    private func save() {
        guard !note.isDeleted, note.modelContext != nil else { return }
        // Untouched here: accept whatever arrived rather than overwriting it.
        guard draft != base else { return load() }
        do {
            try NoteStore.save(text: draft, to: note, in: context)
            base = draft
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct RevisionList: View {
    @Environment(\.dismiss) private var dismiss
    let note: Note
    let restore: (String) -> Void

    var body: some View {
        NavigationStack {
            List((note.revisions ?? []).sorted { $0.savedAt > $1.savedAt }) { revision in
                VStack(alignment: .leading, spacing: 6) {
                    Text(revision.text.isEmpty ? "(empty)" : revision.text).lineLimit(6)
                    HStack {
                        Text("\(revision.deviceName), \(revision.savedAt.formatted(date: .abbreviated, time: .standard))")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Restore") {
                            restore(revision.text)
                            dismiss()
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("History")
            .toolbar { Button("Done") { dismiss() } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Something went wrong", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
