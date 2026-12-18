// swiftc Caff/SessionDuration.swift Tests/SessionDurationTests.swift -o /tmp/caff-duration-tests && /tmp/caff-duration-tests
@main
struct SessionDurationTests {
    static func main() {
        var duration = SessionDuration()
        precondition(duration.choice == .lifetime && duration.isValid && duration.timeout == nil)
        duration.choice = .custom
        precondition(duration.minutes == "5" && duration.timeout == 300)

        let maxMinutes = Int(Int32.max) / 60
        for (input, seconds) in [("1", 60), (" 07 ", 420), ("15", 900), ("60", 3600),
                                 (String(maxMinutes), maxMinutes * 60)] {
            duration.minutes = input
            precondition(duration.isValid && duration.timeout == seconds)
            precondition(SessionDuration(timeout: seconds).timeout == seconds)
        }
        precondition(SessionDuration(timeout: 420).minutes == "7")
        precondition(SessionDuration(timeout: 900).choice == .quarterHour)
        precondition(SessionDuration(timeout: 3600).choice == .hour)

        for input in ["", " ", "0", "-1", "+2", "1.5", "1e2", "1 2", "5m",
                      String(maxMinutes + 1), String(Int.max), String(repeating: "9", count: 80)] {
            duration.minutes = input
            precondition(!duration.isValid && duration.timeout == nil)
        }
        duration.choice = .quarterHour
        precondition(duration.isValid && duration.timeout == 900)
        duration.choice = .hour
        precondition(duration.isValid && duration.timeout == 3600)
        duration.choice = .lifetime
        precondition(duration.isValid && duration.timeout == nil)
    }
}
