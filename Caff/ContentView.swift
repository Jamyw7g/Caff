import AppKit
import Combine
import SwiftUI

struct ContentView: View {
    @ObservedObject var sessions: WakeSessions
    @State private var catalog = ProcessCatalog()
    @State private var tree = ProcessTree()
    @State private var expanded = Set<ProcessTree.Row.ID>()
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var selected: ProcessEntry?
    @State private var showingSessions = false
    @State private var loading = true
    @State private var loadError: String?
    @State private var refreshID = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "cup.and.saucer.fill")
                    .foregroundStyle(.tint)
                    .font(.title2)
                Text(verbatim: "Caff").font(.title2.weight(.semibold))
                Spacer()
                Label(sessions.status.title, systemImage: sessions.status.symbol)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(sessions.active.isEmpty ? Color.secondary : Color.accentColor)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()
            if let selected {
                SessionEditor(process: selected, sessions: sessions,
                              hasExited: !loading && loadError == nil && tree.byPID[selected.id.pid]?.id != selected.id,
                              goBack: { self.selected = nil })
                    .id(selected.id)
            } else {
                viewPicker
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                if showingSessions {
                    sessionList
                } else {
                    processBrowser
                }
            }
            Divider()
            HStack {
                if !loading && loadError == nil {
                    Text("\(tree.byPID.count) processes").monospacedDigit()
                }
                Spacer()
                Button("Quit Caff") { NSApp.terminate(nil) }
                    .buttonStyle(.link)
                    .keyboardShortcut("q")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .frame(height: 33)
        }
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(PanelGlass())
        .background {
            PanelOpenObserver {
                showingSessions = !sessions.active.isEmpty
                selected = nil
            }
            .frame(width: 0, height: 0)
        }
        .task(id: refreshID) {
            while !Task.isCancelled {
                do {
                    let fresh = try await catalog.snapshot(apps: RunningAppInfo.current())
                    try Task.checkCancellation()
                    tree = fresh
                    expanded = expanded.filter { fresh.byPID[$0.process.pid]?.id == $0.process }
                    loadError = nil
                } catch {
                    guard !Task.isCancelled else { return }
                    loadError = error.localizedDescription
                }
                loading = false
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }

    @ViewBuilder private var viewPicker: some View {
        if #available(macOS 26.0, *) {
            HStack(spacing: 2) {
                tabButton("Processes", symbol: "list.bullet", sessionsTab: false)
                tabButton("Sessions (\(sessions.active.count))", symbol: "cup.and.saucer", sessionsTab: true)
            }
            .padding(3)
            .modifier(ToolbarCapsule())
            .accessibilityElement(children: .contain)
            .accessibilityLabel("View")
        } else {
            Picker("View", selection: $showingSessions) {
                Text("Processes").tag(false)
                Text("Sessions (\(sessions.active.count))").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func tabButton(_ title: LocalizedStringKey, symbol: String, sessionsTab: Bool) -> some View {
        let selected = showingSessions == sessionsTab
        return Button { showingSessions = sessionsTab } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .font(.body.weight(selected ? .semibold : .medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .frame(minWidth: 94, minHeight: 28)
                .background {
                    if selected {
                        Capsule().fill(.primary.opacity(0.13))
                            .overlay { Capsule().strokeBorder(.primary.opacity(0.22), lineWidth: 1) }
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var processBrowser: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .accessibilityHidden(true)
                TextField("Search name, PID or user", text: $query,
                          prompt: Text("Search name, PID or user").foregroundColor(.primary.opacity(0.76)))
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                if !query.isEmpty {
                    Button {
                        query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .modifier(ToolbarCapsule(focused: searchFocused))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            if let loadError {
                ContentUnavailableView {
                    Label("Couldn’t read processes", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(verbatim: loadError)
                } actions: {
                    Button("Retry") { refreshID += 1 }
                }
            } else if loading {
                ProgressView()
                    .controlSize(.small)
                    .padding(.vertical, 16)
            } else {
                let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let applicationRows = tree.rows(in: .applications, query: query, expanded: expanded)
                let processRows = tree.rows(query: query, expanded: expanded)
                if applicationRows.isEmpty && processRows.isEmpty {
                    ContentUnavailableView("No matching processes", systemImage: "magnifyingglass")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            if !applicationRows.isEmpty {
                                sectionLabel(searching ? String(localized: "My applications") : String(localized: "Running applications"))
                                ForEach(applicationRows) { row in
                                    treeRow(row, searching: searching)
                                }
                            }
                            if !processRows.isEmpty {
                                sectionLabel(searching ? String(localized: "Search results") : String(localized: "All users · Process tree"))
                                ForEach(processRows) { row in
                                    treeRow(row, searching: searching)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                    }
                    .fittedPanelHeight()
                }
            }
        }
    }

    private func treeRow(_ row: ProcessTree.Row, searching: Bool = false) -> some View {
        ProcessRow(process: row.process, depth: row.depth,
                   disclosure: row.hasChildren ? row.expanded : nil,
                   searching: searching, active: sessions.active[row.process.id] != nil,
                   toggle: {
                       if !expanded.insert(row.id).inserted { expanded.remove(row.id) }
                   }, select: { selected = row.process })
    }

    @ViewBuilder private var sessionList: some View {
        if sessions.active.isEmpty {
            ContentUnavailableView {
                Label("No active sessions", systemImage: sessions.status.symbol)
            } description: {
                if let end = sessions.lastEnd {
                    Text(verbatim: "\(end.process.name) · \(end.reason.title)")
                } else {
                    Text("Choose a process to keep your Mac awake.")
                }
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(sessions.active.values.sorted { $0.id.pid < $1.id.pid }) { session in
                        ProcessRow(process: session.process, active: true, select: { selected = session.process })
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .fittedPanelHeight()
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 9)
            .padding(.top, 8)
            .padding(.bottom, 3)
    }
}

private struct PanelOpenObserver: NSViewRepresentable {
    let onOpen: () -> Void

    func makeNSView(context: Context) -> ObserverView { ObserverView() }

    func updateNSView(_ view: ObserverView, context: Context) {
        view.onOpen = onOpen
    }

    final class ObserverView: NSView {
        var onOpen: (() -> Void)?
        private var observation: AnyCancellable?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // MenuBarExtra can order the same window out and back in with its view still attached.
            observation = window?.publisher(for: \.isVisible, options: [.initial, .new])
                .removeDuplicates()
                .filter { $0 }
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.onOpen?() }
        }
    }
}

extension ScrollView {
    func fittedPanelHeight(limit: CGFloat = 360) -> some View {
        scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: limit)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PanelGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if #available(macOS 26.0, *) {
            content
                .background {
                    ZStack {
                        DesktopBackdrop().opacity(reduceTransparency ? 1 : 0.25)
                        Color.clear.glassEffect(.clear, in: shape)
                    }
                    .clipShape(shape)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .containerBackground(.clear, for: .window)
                .presentationBackground(.clear)
        } else {
            content.background(.regularMaterial, in: shape)
        }
    }
}

private struct DesktopBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .underWindowBackground
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct ToolbarCapsule: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var focused = false

    func body(content: Content) -> some View {
        content
            .background {
                let fill = Color(nsColor: .windowBackgroundColor)
                if #available(macOS 26.0, *), !reduceTransparency {
                    Capsule().fill(fill.opacity(0.70))
                        .overlay { Color.clear.glassEffect(.regular, in: Capsule()) }
                } else {
                    Capsule().fill(fill)
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(focused ? Color.accentColor : Color.primary.opacity(contrast == .increased ? 0.50 : 0.24),
                                  lineWidth: focused ? 2 : 1)
                    .allowsHitTesting(false)
            }
    }
}

struct ProcessIcon: View {
    let process: ProcessEntry
    var size: CGFloat = 26
    private static let cache = NSCache<NSURL, NSImage>()

    var body: some View {
        Group {
            if let url = process.bundleURL {
                Image(nsImage: Self.icon(for: url)).resizable()
            } else {
                Image(systemName: "terminal")
                    .resizable().scaledToFit()
                    .padding(size * 0.13)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static func icon(for url: URL) -> NSImage {
        if let image = cache.object(forKey: url as NSURL) { return image }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

private struct ProcessRow: View {
    let process: ProcessEntry
    var depth = 0
    var disclosure: Bool?
    var searching = false
    var active = false
    var toggle: () -> Void = {}
    let select: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 2) {
            ZStack {
                if let disclosure {
                    Button(action: toggle) {
                        Image(systemName: disclosure ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 20, height: 30)
                            .contentShape(Rectangle())
                    }
                    .disabled(searching)
                    .accessibilityLabel(disclosure ? Text("Collapse children") : Text("Expand children"))
                }
            }
            .frame(width: 20)
            Button(action: select) {
                HStack(spacing: 8) {
                    ProcessIcon(process: process)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: process.name).lineLimit(1)
                        Text(verbatim: process.subtitle)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if active {
                        Image(systemName: WakeStatus.active.symbol).foregroundStyle(.tint)
                            .accessibilityLabel("Keeping awake")
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                .padding(.trailing, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(ProcessRowButtonStyle())
        .padding(.leading, CGFloat(min(depth, 8)) * 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 38)
        .background(hovering ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .onHover { hovering = $0 }
        .help(process.executable)
    }
}

private struct ProcessRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}
