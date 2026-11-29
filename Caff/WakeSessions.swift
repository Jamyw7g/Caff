import Combine
import Foundation
import IOKit.pwr_mgt

enum WakeMode: CaseIterable, Identifiable {
    case idle, display, disk, system, activity

    var id: Self { self }

    var flag: String {
        switch self {
        case .idle: "-i"
        case .display: "-d"
        case .disk: "-m"
        case .system: "-s"
        case .activity: "-u"
        }
    }

    var title: String {
        switch self {
        case .idle: String(localized: "Prevent idle system sleep")
        case .display: String(localized: "Keep the display awake")
        case .disk: String(localized: "Prevent disk idle sleep")
        case .system: String(localized: "Prevent system sleep on AC power")
        case .activity: String(localized: "Declare user activity")
        }
    }

    var assertionType: String {
        switch self {
        case .idle: kIOPMAssertPreventUserIdleSystemSleep
        case .display: kIOPMAssertPreventUserIdleDisplaySleep
        case .disk: kIOPMAssertPreventDiskIdle
        case .system: kIOPMAssertionTypePreventSystemSleep
        // The assertion used by caffeinate -u, with a caller-controlled timeout.
        case .activity: "UserIsActive"
        }
    }
}

enum WakeStatus {
    case idle, active, finished

    var symbol: String {
        switch self {
        case .idle, .finished: "cup.and.saucer"
        case .active: "bolt.circle.fill"
        }
    }

    var title: String {
        switch self {
        case .idle: String(localized: "Idle")
        case .active: String(localized: "Keeping awake")
        case .finished: String(localized: "Finished")
        }
    }
}

enum SessionEnd {
    case stopped, timeout, exited, unavailable

    var title: String {
        switch self {
        case .stopped: String(localized: "Stopped")
        case .timeout: String(localized: "Time elapsed")
        case .exited: String(localized: "Process exited")
        case .unavailable: String(localized: "Lost access to process")
        }
    }
}

struct WakeSession: Identifiable {
    let process: ProcessEntry
    let modes: Set<WakeMode>
    let timeout: Int?
    let endDate: Date?
    fileprivate let deadline: ContinuousClock.Instant?
    fileprivate let assertions: [IOPMAssertionID]
    var id: ProcessIdentity { process.id }
}

private enum SessionError: LocalizedError {
    case exited, invalidOptions, power(WakeMode, IOReturn)

    var errorDescription: String? {
        switch self {
        case .exited: String(localized: "This process has exited.")
        case .invalidOptions: String(localized: "Select a mode and a valid duration.")
        case let .power(mode, code):
            String(localized: "macOS could not enable \(mode.flag) (\(String(format: "0x%08x", code))).")
        }
    }
}

@MainActor final class WakeSessions: ObservableObject {
    @Published private(set) var active: [ProcessIdentity: WakeSession] = [:]
    @Published private(set) var lastEnd: (process: ProcessEntry, reason: SessionEnd)?
    private var monitor: Task<Void, Never>?

    var status: WakeStatus {
        if !active.isEmpty { return .active }
        return lastEnd == nil ? .idle : .finished
    }

    func start(for process: ProcessEntry, modes: Set<WakeMode>, timeout: Int?) throws {
        guard active[process.id] == nil else { return }
        guard !modes.isEmpty, timeout.map({ $0 > 0 }) ?? true else { throw SessionError.invalidOptions }
        guard try process.id.isRunning() else { throw SessionError.exited }

        let reason = "Caff · \(process.name) (PID \(process.id.pid))" as CFString
        var assertions: [IOPMAssertionID] = []
        do {
            for mode in WakeMode.allCases where modes.contains(mode) {
                let seconds = timeout ?? (mode == .activity ? 5 : 0)
                var assertion: IOPMAssertionID = 0
                let result = IOPMAssertionCreateWithDescription(mode.assertionType as CFString, reason,
                    nil, nil, nil, Double(seconds), kIOPMAssertionTimeoutActionTurnOff as CFString, &assertion)
                guard result == kIOReturnSuccess else { throw SessionError.power(mode, result) }
                assertions.append(assertion)
            }
            guard try process.id.isRunning() else { throw SessionError.exited }
        } catch {
            for assertion in assertions { IOPMAssertionRelease(assertion) }
            throw error
        }

        let duration = timeout ?? (modes == [.activity] ? 5 : nil)
        active[process.id] = WakeSession(process: process, modes: modes, timeout: timeout,
            endDate: duration.map { Date.now.addingTimeInterval(Double($0)) },
            deadline: duration.map { ContinuousClock.now.advanced(by: .seconds($0)) }, assertions: assertions)
        if monitor == nil {
            monitor = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self else { return }
                    self.checkSessions()
                }
            }
        }
    }

    func stop(_ id: ProcessIdentity, reason: SessionEnd = .stopped) {
        guard let session = active.removeValue(forKey: id) else { return }
        for assertion in session.assertions { IOPMAssertionRelease(assertion) }
        lastEnd = (session.process, reason)
        if active.isEmpty {
            monitor?.cancel()
            monitor = nil
        }
    }

    private func checkSessions() {
        for (id, session) in active {
            if let deadline = session.deadline, deadline <= .now {
                stop(id, reason: .timeout)
                continue
            }
            do {
                if try !id.isRunning() { stop(id, reason: .exited) }
            } catch {
                stop(id, reason: .unavailable)
            }
        }
    }
}
