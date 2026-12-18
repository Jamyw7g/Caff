import SwiftUI

struct SessionEditor: View {
    let process: ProcessEntry
    @ObservedObject var sessions: WakeSessions
    let hasExited: Bool
    let goBack: () -> Void
    @State private var modes: Set<WakeMode> = [.idle]
    @State private var duration = SessionDuration()
    @FocusState private var minutesFocused: Bool
    @State private var failure: String?

    private var session: WakeSession? { sessions.active[process.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: goBack) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").accessibilityHidden(true)
                    Text("Back")
                }
                .contentShape(Rectangle())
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
                }
                .padding(.vertical, 2)
            }
            .fittedPanelHeight(limit: 300)
            .disabled(session != nil || hasExited)
            Divider()
            durationControls
                .disabled(session != nil || hasExited)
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
                        guard duration.isValid else { return }
                        do {
                            try sessions.start(for: process, modes: modes, timeout: duration.timeout)
                            failure = nil
                        } catch {
                            failure = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(modes.isEmpty || !duration.isValid || hasExited)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .onAppear {
            guard let session else { return }
            modes = session.modes
            duration = SessionDuration(timeout: session.timeout)
        }
    }

    @ViewBuilder private var durationControls: some View {
        Picker("Duration", selection: $duration.choice) {
            Text("Until process exits").tag(SessionDuration.Choice.lifetime)
            Text("15 minutes").tag(SessionDuration.Choice.quarterHour)
            Text("1 hour").tag(SessionDuration.Choice.hour)
            Text("Custom…").tag(SessionDuration.Choice.custom)
        }
        .onChange(of: duration.choice) { _, choice in
            minutesFocused = choice == .custom && session == nil && !hasExited
        }
        if duration.choice == .custom {
            HStack {
                TextField("Minutes", text: $duration.minutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 96)
                    .focused($minutesFocused)
                Text("minutes")
            }
            if !duration.isValid {
                Text("Enter a whole number of minutes from 1 to \(SessionDuration.maxMinutes).")
                    .foregroundStyle(.red).font(.caption)
            }
        } else if duration.choice == .lifetime && modes.contains(.activity) {
            Text("Without a time limit, user activity lasts 5 seconds.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
