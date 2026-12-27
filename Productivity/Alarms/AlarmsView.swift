import SwiftUI

struct AlarmsView: View {
    @State private var label = "Alarm test"
    @State private var date = Date.now.addingTimeInterval(15 * 60)
    @State private var errorMessage: String?
    private let service = AlarmService.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Label", text: $label)
                    Button("Ring in 1 minute") { schedule(Date.now.addingTimeInterval(60)) }
                    Button("Ring in 10 minutes") { schedule(Date.now.addingTimeInterval(600)) }
                    DatePicker("At", selection: $date, in: Date.now...)
                    Button("Ring at that time") { schedule(date) }
                } header: {
                    Text("Set an alarm")
                } footer: {
                    #if os(iOS)
                    Text("Try it locked, in Silent mode, in a Focus, and overnight.")
                    #else
                    Text("On Mac these are notifications, so a Focus can silence them. Try it with the app closed and after sleep.")
                    #endif
                }
                Section("Alarms") {
                    TimelineView(.periodic(from: .now, by: 5)) { timeline in
                        VStack(alignment: .leading, spacing: 14) {
                            if service.log.trials.isEmpty {
                                Text("No alarms yet.").foregroundStyle(.secondary)
                            }
                            ForEach(service.log.trials) { trial in
                                AlarmRow(trial: trial, now: timeline.date)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Alarms")
            .errorAlert($errorMessage)
        }
    }

    private func schedule(_ date: Date) {
        let name = label.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                try await service.schedule(label: name.isEmpty ? "Alarm" : name, at: date)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct AlarmRow: View {
    let trial: AlarmTrial
    let now: Date
    private let service = AlarmService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading) {
                    Text(trial.label)
                    Text(trial.scheduledFor, format: .dateTime.month().day().hour().minute().second())
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let verdict = trial.verdict {
                    Menu(detail(verdict)) {
                        Section("What did you see and hear?") {
                            ForEach(AlarmVerdict.allCases, id: \.self) { choice in
                                Button(choice.rawValue) { service.log.update(trial.id) { $0.reported = choice } }
                            }
                        }
                    }
                    .fixedSize()
                    .tint(verdict == .onTime ? .green : .red)
                } else if now < trial.scheduledFor {
                    Button("Cancel", role: .destructive) { service.cancel(trial) }
                }
            }
            if trial.needsReport(now: now) {
                Text(trial.stoppedAt == nil ? "How did it go?" : "You stopped it. Did it ring on time?")
                    .font(.callout)
                HStack {
                    ForEach(AlarmVerdict.allCases, id: \.self) { verdict in
                        Button(verdict.rawValue) { service.log.update(trial.id) { $0.reported = verdict } }
                    }
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detail(_ verdict: AlarmVerdict) -> String {
        guard trial.reported == nil, let delay = trial.delay else { return "\(verdict.rawValue) (you reported)" }
        return "\(verdict.rawValue) (\(max(0, delay).formatted(.number.precision(.fractionLength(1)))) s)"
    }
}
