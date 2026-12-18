import AppKit
import Darwin

// Run separately from the synthetic tree tests. This test reads the macOS process table.
// swiftc Caff/ProcessCatalog.swift Tests/ProcessCatalogTests.swift -o /tmp/caff-catalog-tests && /tmp/caff-catalog-tests
@main
struct ProcessCatalogTests {
    static func main() async throws {
        let catalog = ProcessCatalog()
        let pid = getpid()
        let initial = try await catalog.snapshot(apps: [:])
        guard let current = initial.byPID[pid] else { fatalError("Missing live test process") }
        let running = try current.id.isRunning()
        precondition(running)

        // Leave an exited child in the kernel table until after the second snapshot.
        var child: pid_t = 0
        var args = [strdup("/usr/bin/true"), nil]
        defer { free(args[0]) }
        guard posix_spawn(&child, "/usr/bin/true", nil, nil, &args, nil) == 0 else {
            fatalError("Could not create test child")
        }
        defer { waitpid(child, nil, 0) }
        var status = siginfo_t()
        guard waitid(P_PID, id_t(child), &status, WEXITED | WNOWAIT) == 0 else {
            fatalError("Could not observe child exit")
        }

        let app = RunningAppInfo(name: "测试应用", bundleURL: nil, activationPolicy: .regular)
        let refreshed = try await catalog.snapshot(apps: [pid: app])
        precondition(refreshed.byPID[child] == nil, "Exited children cannot start a wake session")
        guard let updated = refreshed.byPID[pid] else { fatalError("Lost live test process") }
        precondition(updated.id == current.id && updated.executable == current.executable)
        precondition(updated.name == app.name && updated.matches("测试"))
        precondition(updated.matches(current.executable.uppercased()))
    }
}
