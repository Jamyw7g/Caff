import Foundation

nonisolated struct SessionDuration {
    enum Choice: Hashable {
        case lifetime, quarterHour, hour, custom
    }

    static let maxMinutes = Int(Int32.max) / 60
    var choice: Choice = .lifetime
    var minutes = "5"

    init(timeout: Int? = nil) {
        switch timeout {
        case nil: break
        case 900: choice = .quarterHour
        case 3600: choice = .hour
        case let seconds?:
            choice = .custom
            minutes = String(seconds / 60)
        }
    }

    var timeout: Int? {
        switch choice {
        case .lifetime: return nil
        case .quarterHour: return 900
        case .hour: return 3600
        case .custom:
            let value = minutes.trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let count = Int(value), (1...Self.maxMinutes).contains(count) else { return nil }
            return count * 60
        }
    }

    var isValid: Bool { choice != .custom || timeout != nil }
}
