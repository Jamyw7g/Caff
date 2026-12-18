import AppKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var sessions: WakeSessions
    let presentation: PanelPresentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    @State private var contentHeight: CGFloat = 0
    @State private var reservedHeight: CGFloat = 0
    @State private var resizeID = 0

    private var pageAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.20)
    }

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
            ZStack(alignment: .top) {
                if let selected {
                    SessionEditor(process: selected, sessions: sessions,
                                  hasExited: !loading && loadError == nil && tree.byPID[selected.id.pid]?.id != selected.id,
                                  goBack: { select(nil) })
                        .id(selected.id)
                        .transition(.opacity)
                } else {
                    VStack(spacing: 0) {
                        viewPicker
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                        ZStack(alignment: .top) {
                            if showingSessions {
                                sessionList.transition(.opacity)
                            } else {
                                processBrowser.transition(.opacity)
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resize(to: $0) }
        .modifier(PanelSurface(height: contentHeight, reservedHeight: reservedHeight, footer: footer))
        .scaleEffect(presentation.isExpanded || reduceMotion ? 1 : 0.10, anchor: presentation.anchor)
        .offset(y: presentation.isExpanded || reduceMotion ? 0 : -16)
        .opacity(presentation.isExpanded ? 1 : 0)
        .onChange(of: presentation.isExpanded, initial: true) { _, isExpanded in
            guard isExpanded else { return }
            showingSessions = !sessions.active.isEmpty
            selected = nil
        }
        // The panel keeps its hosting view when hidden. Only poll while it is open.
        .task(id: presentation.isExpanded ? refreshID : nil) {
            while presentation.isExpanded && !Task.isCancelled {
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

    private var footer: some View {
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

    private func resize(to height: CGFloat) {
        guard height > 0, height != contentHeight else { return }
        resizeID += 1
        guard contentHeight > 0, presentation.isExpanded, let pageAnimation else {
            contentHeight = height
            reservedHeight = height
            return
        }
        // Grow the backing window before stretching, shrink it only after the content settles.
        reservedHeight = max(reservedHeight, height)
        withAnimation(pageAnimation, completionCriteria: .removed) {
            contentHeight = height
        } completion: { [resizeID] in
            guard self.resizeID == resizeID else { return }
            reservedHeight = height
        }
    }

    private func select(_ process: ProcessEntry?) {
        withAnimation(pageAnimation) { selected = process }
    }

    @ViewBuilder private var viewPicker: some View {
        if #available(macOS 26.0, *) {
            HStack(spacing: 2) {
                tabButton("Processes", symbol: "list.bullet", sessionsTab: false)
                tabButton("Sessions (\(sessions.active.count))", symbol: "cup.and.saucer", sessionsTab: true)
            }
            .padding(3)
            .background(.primary.opacity(0.07), in: Capsule())
            .accessibilityElement(children: .contain)
            .accessibilityLabel("View")
        } else {
            Picker("View", selection: $showingSessions.animation(pageAnimation)) {
                Text("Processes").tag(false)
                Text("Sessions (\(sessions.active.count))").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func tabButton(_ title: LocalizedStringKey, symbol: String, sessionsTab: Bool) -> some View {
        let selected = showingSessions == sessionsTab
        return Button { withAnimation(pageAnimation) { showingSessions = sessionsTab } } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                // Keep the centered picker the same width when selection changes.
                .font(.body.weight(.semibold))
                .foregroundStyle(selected ? .primary : .secondary)
                .padding(.horizontal, 12)
                .frame(minWidth: 94, minHeight: 28)
                .background {
                    if selected {
                        Capsule()
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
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
                   }, select: { select(row.process) })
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
                        ProcessRow(process: session.process, active: true, select: { select(session.process) })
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

extension ScrollView {
    func fittedPanelHeight(limit: CGFloat = 360) -> some View {
        scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: limit)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PanelSurface<Footer: View>: ViewModifier, Animatable {
    @Environment(\.displayScale) private var displayScale
    var height: CGFloat
    let reservedHeight: CGFloat
    let footer: Footer

    nonisolated var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        let visible = (height * displayScale).rounded(.up) / displayScale
        let reserved = (reservedHeight * displayScale).rounded(.up) / displayScale
        VStack(spacing: 0) {
            content
                .frame(height: visible > 0 ? visible : nil, alignment: .top)
                .clipped()
            Divider()
            footer
        }
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(PanelGlass())
        // Transparent space outside the glass keeps AppKit out of the per-frame layout loop.
        .padding(.bottom, max(0, reserved - visible))
    }
}

private struct PanelGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content.background {
            ZStack {
                if reduceTransparency {
                    Color(nsColor: .windowBackgroundColor)
                } else {
                    DesktopBackdrop()
                    if #available(macOS 26.0, *) {
                        Color.clear.glassEffect(.regular, in: shape)
                    }
                }
            }
            .clipShape(shape)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

private struct DesktopBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .popover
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
