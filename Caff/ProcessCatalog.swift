import AppKit
import Darwin

nonisolated struct ProcessIdentity: Hashable, Sendable {
    let pid: pid_t
    let seconds: Int
    let microseconds: Int32

    init(_ record: kinfo_proc) {
        let start = record.kp_proc.p_un.__p_starttime
        pid = record.kp_proc.p_pid
        seconds = start.tv_sec
        microseconds = start.tv_usec
    }

    func isRunning() throws -> Bool {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var record = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &record, &size, nil, 0) == 0 else {
            if errno == ESRCH { return false }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return size == MemoryLayout<kinfo_proc>.stride && record.kp_proc.p_stat != SZOMB
            && ProcessIdentity(record) == self
    }
}

nonisolated struct ProcessEntry: Identifiable, Sendable {
    let id: ProcessIdentity
    let parent: pid_t
    let name: String
    let executable: String
    let owner: String
    let ownerUID: uid_t
    let bundleURL: URL?
    let activationPolicy: NSApplication.ActivationPolicy?

    var isCurrentUserApplication: Bool {
        guard let activationPolicy, ownerUID == getuid() else { return false }
        if activationPolicy == .regular { return true }
        // Include standalone menu bar apps, but keep embedded helper apps with their processes.
        guard activationPolicy == .accessory, let bundleURL, bundleURL.pathExtension.lowercased() == "app" else { return false }
        return !bundleURL.deletingLastPathComponent().pathComponents.contains { $0.lowercased().hasSuffix(".app") }
    }

    var subtitle: String {
        let pidLabel = "PID \(id.pid)"
        return ownerUID == getuid() ? pidLabel : "\(owner) · \(pidLabel)"
    }

    func matches(_ query: String) -> Bool {
        name.localizedCaseInsensitiveContains(query)
            || (executable != name && executable.localizedCaseInsensitiveContains(query))
            || owner.localizedCaseInsensitiveContains(query)
            || String(id.pid).localizedCaseInsensitiveContains(query)
    }
}

nonisolated struct ProcessTree: Sendable {
    enum Section: Hashable { case applications, allProcesses }

    struct Row: Identifiable {
        // The same process can be visible at different depths in the two sections.
        struct ID: Hashable {
            let section: Section
            let process: ProcessIdentity
        }

        let id: ID
        let process: ProcessEntry
        let depth: Int
        let hasChildren: Bool
        let expanded: Bool
    }

    let byPID: [pid_t: ProcessEntry]
    private let applications: [ProcessEntry]
    private let currentUserApplications: [ProcessEntry]
    private let roots: [ProcessEntry]
    private let children: [pid_t: [ProcessEntry]]

    init(_ entries: [ProcessEntry] = []) {
        byPID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id.pid, $0) })
        let sorted = entries.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id.pid < $1.id.pid : order == .orderedAscending
        }
        applications = sorted.filter { $0.activationPolicy == .regular }
        currentUserApplications = sorted.filter(\.isCurrentUserApplication)
        let pids = byPID.keys
        let isRoot: (ProcessEntry) -> Bool = { $0.parent == $0.id.pid || !pids.contains($0.parent) }
        roots = sorted.filter(isRoot)
        children = Dictionary(grouping: sorted.filter { !isRoot($0) }, by: \.parent)
    }

    func rows(in section: Section = .allProcesses, query: String = "", expanded: Set<Row.ID>) -> [Row] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if section == .applications && !term.isEmpty {
            return currentUserApplications.filter { $0.matches(term) }.map { app in
                Row(id: Row.ID(section: section, process: app.id), process: app,
                    depth: 0, hasChildren: false, expanded: false)
            }
        }

        var visible = Set<pid_t>()
        if !term.isEmpty {
            // A promoted app still appears in a tree path if another match needs it as an ancestor.
            for entry in byPID.values where entry.matches(term) && !entry.isCurrentUserApplication {
                var ancestor: ProcessEntry? = entry
                while let current = ancestor, visible.insert(current.id.pid).inserted {
                    ancestor = byPID[current.parent]
                }
            }
        }

        var result: [Row] = []
        func append(_ entry: ProcessEntry, depth: Int) {
            guard term.isEmpty || visible.contains(entry.id.pid) else { return }
            let childrenOfEntry = children[entry.id.pid] ?? []
            // Each running app already has its own top-level row in this section.
            let descendants = section == .applications ? childrenOfEntry.filter { $0.activationPolicy != .regular } : childrenOfEntry
            let id = Row.ID(section: section, process: entry.id)
            let open = !term.isEmpty || expanded.contains(id)
            let hasChildren = term.isEmpty ? !descendants.isEmpty : descendants.contains { visible.contains($0.id.pid) }
            result.append(Row(id: id, process: entry, depth: depth, hasChildren: hasChildren, expanded: open))
            if open {
                for child in descendants { append(child, depth: depth + 1) }
            }
        }
        for root in section == .applications ? applications : roots { append(root, depth: 0) }
        return result
    }
}

nonisolated struct RunningAppInfo: Sendable {
    let name: String?
    let bundleURL: URL?
    let activationPolicy: NSApplication.ActivationPolicy

    @MainActor static func current() -> [pid_t: Self] {
        var apps: [pid_t: Self] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            apps[app.processIdentifier] = Self(name: app.localizedName, bundleURL: app.bundleURL,
                                                activationPolicy: app.activationPolicy)
        }
        return apps
    }
}

actor ProcessCatalog {
    private struct ExecutableInfo {
        let executable: String
        let name: String
        let bundleURL: URL?
    }

    private var executables: [String: ExecutableInfo] = [:]
    private var owners: [uid_t: String] = [:]

    func snapshot(apps: [pid_t: RunningAppInfo]) throws -> ProcessTree {
        try Task.checkCancellation()
        let records = try processTable()
        var entries: [ProcessEntry] = []
        entries.reserveCapacity(records.count)
        var currentExecutables: [String: ExecutableInfo] = [:]
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        // Exited children can remain in the kernel table until their parent reaps them.
        for var record in records where record.kp_proc.p_stat != SZOMB {
            try Task.checkCancellation()
            let id = ProcessIdentity(record)
            let app = apps[id.pid]
            let executable: String
            var info: ExecutableInfo?
            if proc_pidpath(id.pid, &pathBuffer, UInt32(pathBuffer.count)) > 0 {
                let path = String(cString: pathBuffer)
                let resolved = currentExecutables[path] ?? executables[path]
                    ?? resolve(URL(fileURLWithPath: path, isDirectory: false))
                currentExecutables[path] = resolved
                executable = resolved.executable
                info = resolved
            } else if proc_name(id.pid, &pathBuffer, UInt32(pathBuffer.count)) > 0 {
                executable = String(cString: pathBuffer)
            } else {
                executable = withUnsafeBytes(of: &record.kp_proc.p_comm) {
                    String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
                }
            }
            let uid = record.kp_eproc.e_ucred.cr_uid
            if owners[uid] == nil { owners[uid] = ownerName(uid) }
            let name = [app?.name, info?.name, executable].compactMap { $0 }.first { !$0.isEmpty }
            entries.append(ProcessEntry(id: id, parent: record.kp_eproc.e_ppid,
                                        name: name ?? "PID \(id.pid)", executable: executable,
                                        owner: owners[uid] ?? String(uid), ownerUID: uid,
                                        bundleURL: app?.bundleURL ?? info?.bundleURL, activationPolicy: app?.activationPolicy))
        }
        executables = currentExecutables
        return ProcessTree(entries)
    }

    private func ownerName(_ uid: uid_t) -> String {
        var record = passwd()
        var entry: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: max(4096, sysconf(_SC_GETPW_R_SIZE_MAX)))
        return buffer.withUnsafeMutableBufferPointer { bytes in
            guard getpwuid_r(uid, &record, bytes.baseAddress!, bytes.count, &entry) == 0,
                  let name = entry?.pointee.pw_name else { return String(uid) }
            return String(cString: name)
        }
    }

    // Size and fetch are separate sysctl calls. A fork between them can grow the table.
    private func processTable() throws -> [kinfo_proc] {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        let stride = MemoryLayout<kinfo_proc>.stride
        for _ in 0..<4 {
            var size = 0
            guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { break }
            var records = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
            size = records.count * stride
            if sysctl(&mib, 4, &records, &size, nil, 0) == 0 {
                return Array(records.prefix(size / stride))
            }
            if errno != ENOMEM { break }
        }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }

    private func resolve(_ executable: URL) -> ExecutableInfo {
        let filename = executable.lastPathComponent
        var directory = executable.deletingLastPathComponent()
        while directory.path != "/" && !directory.path.isEmpty {
            if ["app", "appex", "xpc"].contains(directory.pathExtension.lowercased()) {
                // A tool inside an app can share its icon, but has its own executable name.
                if let bundle = Bundle(url: directory), bundle.executableURL?.standardizedFileURL == executable.standardizedFileURL {
                    let finderName = FileManager.default.displayName(atPath: directory.path)
                    let names = [bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String,
                                 bundle.localizedInfoDictionary?["CFBundleName"] as? String,
                                 bundle.infoDictionary?["CFBundleDisplayName"] as? String,
                                 finderName == directory.lastPathComponent ? nil : finderName,
                                 bundle.infoDictionary?["CFBundleName"] as? String]
                    if let name = names.compactMap({ $0 }).first(where: { !$0.isEmpty }) {
                        return ExecutableInfo(executable: filename, name: name, bundleURL: directory)
                    }
                }
                return ExecutableInfo(executable: filename, name: filename, bundleURL: directory)
            }
            directory.deleteLastPathComponent()
        }
        return ExecutableInfo(executable: filename, name: filename, bundleURL: nil)
    }
}
