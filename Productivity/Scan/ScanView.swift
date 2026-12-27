import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import VisionKit
#endif

struct ScannedPage: Identifiable {
    let id = UUID()
    var image: Data
    var blocks: [ScannedBlock]
}

struct ScanView: View {
    @State private var photos: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var scanning = false
    @State private var reading = false
    @State private var pages: [ScannedPage] = []
    @State private var errorMessage: String?
    private let log = ScanLog.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    #if os(iOS)
                    if VNDocumentCameraViewController.isSupported {
                        Button("Scan with camera", systemImage: "camera") { scanning = true }
                    }
                    #endif
                    PhotosPicker("Choose photos", selection: $photos, matching: .images)
                    Button("Choose image files", systemImage: "folder") { importing = true }
                    if reading { ProgressView("Reading…") }
                } header: {
                    Text("Add pages")
                } footer: {
                    Text("Pages are read on this device. You check the text before anything is saved.")
                }
                .disabled(reading)

                Section("Pages tested: \(log.trials.count)") {
                    ForEach(log.trials) { trial in
                        LabeledContent(trial.date.formatted(date: .abbreviated, time: .shortened)) {
                            Text("\(trial.errorRate.formatted(.percent.precision(.fractionLength(1)))) corrected, \(Int(trial.reviewSeconds)) s vs \(Int(trial.retypeSeconds)) s typing")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Scan")
            .onChange(of: photos) { _, items in
                guard !items.isEmpty else { return }
                photos = []
                read {
                    var images: [Data] = []
                    for item in items {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw CocoaError(.fileReadCorruptFile)
                        }
                        images.append(data)
                    }
                    return images
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
                read {
                    try result.get().map { url in
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        return try Data(contentsOf: url)
                    }
                }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $scanning) {
                DocumentCamera { result in
                    scanning = false
                    read { try result.get() }
                }
                .ignoresSafeArea()
            }
            #endif
            .sheet(item: Binding(get: { pages.first }, set: { if $0 == nil { pages = Array(pages.dropFirst()) } })) { page in
                ReviewView(page: page).id(page.id)
            }
            .errorAlert($errorMessage)
        }
    }

    private func read(_ load: @escaping () async throws -> [Data]) {
        reading = true
        Task {
            defer { reading = false }
            do {
                var loaded: [ScannedPage] = []
                for image in try await load() {
                    let lines = try await PageReader.lines(in: image)
                    loaded.append(ScannedPage(image: image, blocks: ScannedBlock.split(lines, reference: .now)))
                }
                pages = loaded
            } catch {
                errorMessage = "Couldn't read that page. \(error.localizedDescription)"
            }
        }
    }
}

enum ScanLog {
    static let shared = TrialLog<ScanTrial>(key: "scanTrials")
}

private struct ReviewView: View {
    private struct Draft: Identifiable {
        let block: ScannedBlock
        var text: String
        var date: Date
        var id: UUID { block.id }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let page: ScannedPage
    @State private var drafts: [Draft]
    @State private var startedAt = Date.now
    @State private var errorMessage: String?

    init(page: ScannedPage) {
        self.page = page
        let blocks = page.blocks.isEmpty ? [ScannedBlock(recognizedText: "")] : page.blocks
        _drafts = State(initialValue: blocks.map {
            Draft(block: $0, text: $0.recognizedText, date: $0.detectedDate ?? .now)
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PageImage(data: page.image)
                        .frame(maxWidth: .infinity, maxHeight: 320)
                    if page.blocks.isEmpty {
                        Text("No writing was found. Type it below or skip this page.")
                    }
                }
                ForEach($drafts) { $draft in
                    Section {
                        DatePicker("Date", selection: $draft.date, displayedComponents: .date)
                        if draft.block.detectedDate == nil {
                            Label("No date found. Today's date is a guess.", systemImage: "questionmark.circle")
                                .font(.callout).foregroundStyle(.orange)
                        }
                        ForEach(draft.block.doubts, id: \.self) { doubt in
                            Label(doubt.rawValue, systemImage: "questionmark.circle")
                                .font(.callout).foregroundStyle(.orange)
                        }
                        TextEditor(text: $draft.text).frame(minHeight: 120)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Check this page")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Skip page") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .errorAlert($errorMessage)
        }
        .interactiveDismissDisabled()
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 640)
        #endif
    }

    private func save() {
        let seconds = Date.now.timeIntervalSince(startedAt)
        let kept = drafts.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        do {
            for draft in kept {
                try NoteStore.create(text: draft.text, entryDate: draft.date, scanImage: page.image, in: context)
            }
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let corrected = drafts.map(\.text).joined(separator: "\n")
        ScanLog.shared.add(ScanTrial(
            characters: corrected.count,
            errorRate: ScanTrial.errorRate(
                recognized: drafts.map(\.block.recognizedText).joined(separator: "\n"), corrected: corrected),
            reviewSeconds: seconds,
            blocks: drafts.count,
            datesCorrect: drafts.count { draft in
                draft.block.detectedDate.map { Calendar.current.isDate($0, inSameDayAs: draft.date) } ?? false
            }))
        dismiss()
    }
}

private struct PageImage: View {
    let data: Data

    var body: some View {
        #if os(iOS)
        if let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Scanned page") }
        #else
        if let image = NSImage(data: data) { Image(nsImage: image).resizable().scaledToFit().accessibilityLabel("Scanned page") }
        #endif
    }
}

#if os(iOS)
private struct DocumentCamera: UIViewControllerRepresentable {
    let finish: (Result<[Data], Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let finish: (Result<[Data], Error>) -> Void
        init(finish: @escaping (Result<[Data], Error>) -> Void) { self.finish = finish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            finish(.success((0..<scan.pageCount).compactMap {
                scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.8)
            }))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            finish(.success([]))
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            finish(.failure(error))
        }
    }
}
#endif
