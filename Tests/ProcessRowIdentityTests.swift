import AppKit
import Darwin

// From the project root, run:
// swiftc Caff/ProcessCatalog.swift Tests/ProcessRowIdentityTests.swift -o /tmp/caff-row-tests && /tmp/caff-row-tests
@main
struct ProcessRowIdentityTests {
    static func main() {
        let root = process(0, parent: 0)
        let launcher = process(1, parent: 0)
        let app = process(10, parent: 1, policy: .regular)
        let helper = process(11, parent: 10)
        precondition(helper.subtitle == "PID 11")
        let entries = [root, launcher, app, helper]
        let tree = ProcessTree(entries)

        var expanded = Set<ProcessTree.Row.ID>()
        for ancestor in [root, launcher] {
            let row = tree.rows(expanded: expanded).first { $0.process.id == ancestor.id }!
            expanded.insert(row.id)
        }
        let appRow = tree.rows(in: .applications, expanded: expanded).first!
        let allRows = tree.rows(expanded: expanded)
        let treeRow = allRows.first { $0.process.id == app.id }!
        precondition(appRow.id != treeRow.id && appRow.depth == 0 && treeRow.depth == 2)
        precondition(Set(([appRow] + allRows).map(\.id)).count == allRows.count + 1)

        expanded.insert(appRow.id)
        let refreshed = ProcessTree(entries.reversed())
        let appRows = refreshed.rows(in: .applications, expanded: expanded)
        precondition(appRows.first?.id == appRow.id && appRows.last?.process.id == helper.id)
        precondition(!refreshed.rows(expanded: expanded).contains { $0.process.id == helper.id })

        expanded.remove(appRow.id)
        expanded.insert(treeRow.id)
        precondition(refreshed.rows(expanded: expanded).contains { $0.process.id == helper.id })
        precondition(refreshed.rows(in: .applications, expanded: expanded).count == 1)

        let searchRow = refreshed.rows(query: helper.name, expanded: []).first { $0.process.id == app.id }
        precondition(searchRow?.id == treeRow.id && searchRow?.depth == 2)

        let replacement = process(10, parent: 1, policy: .regular, start: 2)
        let relaunched = ProcessTree([root, launcher, replacement, helper])
        let newRow = relaunched.rows(expanded: expanded).first { $0.process.id == replacement.id }!
        precondition(newRow.id != treeRow.id && !newRow.expanded)
        checkApplicationSearch()
    }

    private static func checkApplicationSearch() {
        let otherUID: uid_t = getuid() == 0 ? 501 : 0
        let root = process(1, parent: 0, uid: otherUID)
        let myApp = process(10, parent: 1, name: "Example", policy: .regular)
        let otherApp = process(20, parent: 1, name: "Example", uid: otherUID, policy: .regular)
        let helper = process(30, parent: 10, name: "Example Helper", policy: .accessory,
                             path: "/Applications/Example.app/Contents/Frameworks/Helper.app")
        let menuApp = process(40, parent: 1, name: "Example Menu", policy: .accessory, path: "/Applications/Menu.app")
        let tree = ProcessTree([root, otherApp, menuApp, helper, myApp])
        let query = "  eXAMple  "
        let apps = tree.rows(in: .applications, query: query, expanded: [])
        let others = tree.rows(query: query, expanded: [])
        precondition(apps.map(\.process.id) == [myApp.id, menuApp.id])
        precondition(apps.allSatisfy { $0.depth == 0 && !$0.hasChildren })
        precondition(others.map(\.process.id) == [root.id, myApp.id, helper.id, otherApp.id])
        precondition(Set((apps + others).map(\.id)).count == apps.count + others.count)
        precondition(tree.rows(query: "40", expanded: []).isEmpty)
        precondition(tree.rows(in: .applications, query: "40", expanded: []).first?.process.id == menuApp.id)
        precondition(tree.rows(in: .applications, query: "helper", expanded: []).isEmpty)
        precondition(tree.rows(in: .applications, query: "TEST", expanded: []).map(\.id) == apps.map(\.id))
        precondition(myApp.subtitle == "PID 10" && menuApp.subtitle == "PID 40")
        precondition(helper.subtitle == "PID 30")
        precondition(otherApp.subtitle == "test · PID 20" && root.subtitle == "test · PID 1")
    }

    private static func process(_ pid: pid_t, parent: pid_t, name: String? = nil, uid: uid_t = getuid(),
                                policy: NSApplication.ActivationPolicy? = nil, path: String? = nil, start: Int = 1) -> ProcessEntry {
        var record = kinfo_proc()
        record.kp_proc.p_pid = pid
        record.kp_proc.p_un.__p_starttime.tv_sec = start
        let executable = name ?? "process-\(pid)"
        return ProcessEntry(id: ProcessIdentity(record), parent: parent, name: executable, executable: executable,
                            owner: "test", ownerUID: uid, bundleURL: path.map { URL(fileURLWithPath: $0) }, activationPolicy: policy)
    }
}
