import SwiftUI

private enum DurationChoice: Hashable {
    case lifetime, quarterHour, hour, custom
}

struct SessionEditor: View {
    let process: ProcessEntry
    @ObservedObject var sessions: WakeSessions
    let hasExited: Bool
    let goBack: () -> Void
    @State private var modes: Set<WakeMode> = [.idle]
    @State private var choice: DurationChoice = .lifetime
    @State private var seconds = "300"
    @State private var failure: String?

    private var session: WakeSession? { sessions.active[process.id] }
    private var timeout: Int? {
        switch choice {
        case .lifetime: nil
        case .quarterHour: 900
        case .hour: 3600
        case .custom: Int(seconds)
        }
    }
    private var validDuration: Bool {
        choice != .custom || (1...Int(Int32.max)).contains(timeout ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: goBack) {
                Label("Back", systemImage: "chevron.left")
            }
            .buttonStyle(.link)
            HStack(spacing: 10) {
                ProcessIcon(process: process, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: process.name).font(.headline).lineLimit(2)
                    Text(verbatim: process.subtitle)
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Keep awake options").font(.subheadline.weight(.semibold))
                    ForEach(WakeMode.allCases) { mode in
                        Toggle(isOn: Binding(get: { modes.contains(mode) }, set: { enabled in
                            if enabled { modes.insert(mode) } else { modes.remove(mode) }
                        })) {
                            HStack {
                                Text(verbatim: mode.title)
                                Spacer()
                                Text(verbatim: mode.flag)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                    Divider()
                    Picker("Duration", selection: $choice) {
                        Text("Until process exits").tag(DurationChoice.lifetime)
                        Text("15 minutes").tag(DurationChoice.quarterHour)
                        Text("1 hour").tag(DurationChoice.hour)
                        Text("Custom…").tag(DurationChoice.custom)
                    }
                    if choice == .custom {
                        HStack {
                            TextField("Seconds", text: $seconds)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 96)
                            Text("seconds")
                        }
                        if !validDuration {
                            Text("Enter a positive number of seconds.").foregroundStyle(.red).font(.caption)
                        }
                    }
                    if choice == .lifetime && modes.contains(.activity) {
                        Text("Without a time limit, user activity lasts 5 seconds.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
                .disabled(session != nil || hasExited)
            }
            .fittedPanelHeight(limit: 300)
            if let failure {
                Text(verbatim: failure).font(.caption).foregroundStyle(.red)
            } else if hasExited {
                Text("This process has exited.").font(.caption).foregroundStyle(.secondary)
            } else if let endDate = session?.endDate {
                HStack {
                    Text("Time remaining")
                    Spacer()
                    Text(timerInterval: min(Date.now, endDate)...endDate, countsDown: true)
                        .monospacedDigit().multilineTextAlignment(.trailing)
                }
                .font(.caption).foregroundStyle(.secondary)
            } else if session == nil, let end = sessions.lastEnd, end.process.id == process.id {
                Text(verbatim: end.reason.title).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                if session != nil {
                    Button("Stop session") { sessions.stop(process.id) }
                } else {
                    Button("Start session") {
                        do {
                            try sessions.start(for: process, modes: modes, timeout: timeout)
                            failure = nil
                        } catch {
                            failure = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(modes.isEmpty || !validDuration || hasExited)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .onAppear {
            guard let session else { return }
            modes = session.modes
            switch session.timeout {
            case nil: choice = .lifetime
            case 900: choice = .quarterHour
            case 3600: choice = .hour
            case let value?:
                choice = .custom
                seconds = String(value)
            }
        }
    }
}
