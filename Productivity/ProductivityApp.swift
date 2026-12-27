import SwiftData
import SwiftUI

@main
struct ProductivityApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let container: ModelContainer

    init() {
        do {
            container = try NoteStore.makeContainer()
        } catch {
            // Never fall back to an empty store: that would look like data loss.
            fatalError("Could not open the notes store: \(error)")
        }
        SyncMonitor.shared.start()
        AlarmService.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .onChange(of: scenePhase, initial: true) { _, phase in
                    AppActivity.shared.update(isActive: phase == .active)
                    if phase == .active {
                        Task { await AlarmService.shared.refresh() }
                    }
                }
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            Tab("Notes", systemImage: "note.text") { NotesView() }
            Tab("Scan", systemImage: "doc.viewfinder") { ScanView() }
            Tab("Alarms", systemImage: "alarm") { AlarmsView() }
            Tab("Results", systemImage: "checklist") { ResultsView() }
        }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 520)
        #endif
    }
}
