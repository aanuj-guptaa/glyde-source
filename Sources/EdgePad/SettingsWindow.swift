import AppKit
import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

/// The Settings window: layouts on the left, a picture of the pad to edit on the right.
final class SettingsWindow {
    private let store: LayoutStore
    private var window: NSWindow?

    init(store: LayoutStore) {
        self.store = store
    }

    func show() {
        if window == nil {
            let controller = NSHostingController(rootView: SettingsView(store: store))
            let window = NSWindow(contentViewController: controller)
            window.title = "\(Brand.name) Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            // A toolbar gives the split view its proper title-bar area, so nothing sits under it.
            window.toolbar = NSToolbar(identifier: "EdgePadSettings")
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 900, height: 700))
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Root

private enum SidebarItem: Hashable {
    case gallery
    case layout(UUID)
    case general
}

struct SettingsView: View {
    @ObservedObject var store: LayoutStore
    @State private var selection: SidebarItem?

    private var orderedLayouts: [Layout] {
        let all = store.settings.layouts
        return all.filter { $0.appBundleID == nil } +
            all.filter { $0.appBundleID != nil }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Label {
                    Text("Ready-made Layouts")
                } icon: {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.white)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(LinearGradient(colors: [.purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)))
                }
                .padding(.vertical, 2)
                .tag(SidebarItem.gallery)

                Section("Layouts") {
                    ForEach(orderedLayouts) { layout in
                        LayoutRow(layout: layout).tag(SidebarItem.layout(layout.id))
                    }
                }
                Section(Brand.name) {
                    Label("General", systemImage: "gearshape").tag(SidebarItem.general)
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 300)
            .safeAreaInset(edge: .bottom) { sidebarButtons }
        } detail: {
            switch selection {
            case .layout(let id) where store.layout(id: id) != nil:
                LayoutEditor(store: store, layoutID: id).id(id)
            case .general:
                GeneralPane(store: store)
            case .gallery:
                TemplateGallery(store: store) { id in selection = .layout(id) }
            default:
                ContentUnavailableView("Choose a layout", systemImage: "hand.point.up.left")
            }
        }
        .frame(minWidth: 800, minHeight: 620)
        .onAppear {
            // Developer preview: `EdgePad --settings --gallery` opens the ready-made layouts.
            if CommandLine.arguments.contains("--gallery") { selection = .gallery; return }
            if CommandLine.arguments.contains("--general") { selection = .general; return }
            if let id = store.focus {
                selection = .layout(id)
                store.focus = nil
            } else if selection == nil {
                selection = .layout(store.everything.id)
            }
        }
        .onReceive(store.$focus.compactMap { $0 }) { id in
            selection = .layout(id)
            DispatchQueue.main.async { store.focus = nil }
        }
    }

    // + and – under the sidebar.
    private var sidebarButtons: some View {
        HStack(spacing: 2) {
            Menu {
                Button("Ready-made Layouts") { selection = .gallery }
                Divider()
                let running = runningApps()
                if !running.isEmpty {
                    Section("Open apps") {
                        ForEach(running, id: \.bundleIdentifier) { app in
                            Button {
                                add(bundleID: app.bundleIdentifier!, name: app.localizedName ?? "App")
                            } label: {
                                Label { Text(app.localizedName ?? "App") } icon: { Image(nsImage: app.icon ?? NSImage()) }
                            }
                        }
                    }
                }
                Button("Choose an App…") { chooseApp() }
                Divider()
                Button("Import Layout File…") { LayoutTransfer.chooseAndImport(into: store) }
            } label: {
                Image(systemName: "plus").frame(width: 22, height: 18)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Add a layout for an app")

            Button {
                if case .layout(let id) = selection {
                    store.removeLayout(id: id)
                    selection = .layout(store.everything.id)
                }
            } label: {
                Image(systemName: "minus").frame(width: 22, height: 18)
            }
            .buttonStyle(.borderless)
            .disabled(!canRemoveSelection)
            .help("Remove this app's layout")

            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var canRemoveSelection: Bool {
        guard case .layout(let id) = selection, let layout = store.layout(id: id) else { return false }
        return layout.appBundleID != nil
    }

    private func runningApps() -> [NSRunningApplication] {
        let taken = Set(store.settings.layouts.compactMap(\.appBundleID))
        let mine = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .filter { app in
                guard let id = app.bundleIdentifier, id != mine, !taken.contains(id) else { return false }
                return seen.insert(id).inserted
            }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        panel.prompt = "Add Layout"
        guard panel.runModal() == .OK, let url = panel.url,
              let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        add(bundleID: bundleID, name: name)
    }

    private func add(bundleID: String, name: String) {
        let layout = store.addLayout(bundleID: bundleID, name: name)
        selection = .layout(layout.id)
    }
}

// MARK: - Sidebar row

private struct LayoutRow: View {
    let layout: Layout

    var body: some View {
        HStack(spacing: 8) {
            AppIcon(bundleID: layout.appBundleID, name: layout.name, size: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(layout.name)
                if layout.appBundleID == nil {
                    Text("All other apps").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// An app's own icon when it's installed. Otherwise a tile in the app's colour with its first letter
/// (we don't ship other companies' logos).
struct AppIcon: View {
    let bundleID: String?
    var name: String?
    let size: CGFloat

    var body: some View {
        if let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: size, height: size)
        } else if let bundleID {
            LetterTile(bundleID: bundleID, name: name ?? Templates.forApp(bundleID)?.name ?? "", size: size)
        } else {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(LinearGradient(colors: [.accentColor.opacity(0.9), .accentColor.opacity(0.65)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: size, height: size)
                .overlay(Image(systemName: "hand.point.up.left.fill")
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white))
        }
    }
}

// MARK: - Layout editor

enum PadPart: Hashable { case left, right, top, middle }

private struct LayoutEditor: View {
    @ObservedObject var store: LayoutStore
    let layoutID: UUID
    // Developer preview: `--edit-middle` opens on the middle of the pad.
    @State private var part: PadPart = CommandLine.arguments.contains("--edit-middle") ? .middle : .top

    private var layout: Binding<Layout> {
        Binding(get: { store.layout(id: layoutID) ?? .everything },
                set: { store.update($0) })
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 28)
                .padding(.top, 22)
            PadPicture(layout: layout.wrappedValue, selected: $part)
                .frame(maxWidth: 440)
                .padding(.horizontal, 28)
                .padding(.top, 18)
            Text("Click a part of the pad to change it.")
                .font(.callout)
                .foregroundStyle(.tertiary)
                .padding(.top, 8)
            Form { inspector }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
        }
        .navigationTitle(layout.wrappedValue.name)
    }

    private var header: some View {
        HStack(spacing: 12) {
            AppIcon(bundleID: layout.wrappedValue.appBundleID, name: layout.wrappedValue.name, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(layout.wrappedValue.name).font(.title2.weight(.semibold))
                Text(layout.wrappedValue.appBundleID == nil
                     ? "Used in every app that doesn't have its own layout."
                     : "Used while \(layout.wrappedValue.name) is the app in front.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Menu {
                Button("Export Layout…") {
                    LayoutTransfer.export([layout.wrappedValue], suggestedName: layout.wrappedValue.name)
                }
                if let template = Templates.forApp(layout.wrappedValue.appBundleID) {
                    Button("Use Ready-made Layout") { useTemplate(template) }
                } else if layout.wrappedValue.appBundleID == nil {
                    Button("Reset to Default") { resetEverything() }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 17))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Export or reset this layout")
        }
    }

    private func confirm(_ message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = "Your changes to this layout will be lost."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func useTemplate(_ template: Template) {
        guard confirm("Replace this layout with the ready-made one for \(template.name)?") else { return }
        var fresh = template.makeLayout()
        fresh.name = layout.wrappedValue.name
        store.put(fresh)
    }

    private func resetEverything() {
        guard confirm("Reset Everything to how it started?") else { return }
        store.put(.everything)
    }

    @ViewBuilder
    private var inspector: some View {
        switch part {
        case .left:
            edgeSection("Left edge", action: layout.left)
        case .right:
            edgeSection("Right edge", action: layout.right)
        case .top:
            buttonsSection
        case .middle:
            shapesSection
        }
    }

    private var shapesSection: some View {
        Section {
            ForEach(ShapeKind.allCases, id: \.self) { kind in
                HStack(spacing: 12) {
                    ShapeGlyph(kind: kind)
                        .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(kind.title)
                        Text(kind.hint).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(width: 150, alignment: .leading)
                    if layout.wrappedValue.shapes[kind] != nil {
                        ButtonRow(action: Binding(
                                    get: { layout.wrappedValue.shapes[kind] ?? .missionControl },
                                    set: { layout.wrappedValue.shapes[kind] = $0 }),
                                  showsMove: false,
                                  remove: { layout.wrappedValue.shapes[kind] = nil })
                    } else {
                        Spacer()
                        Button("Set Action") { layout.wrappedValue.shapes[kind] = .missionControl }
                    }
                }
            }
        } header: {
            Text("Shapes")
        } footer: {
            Text(layout.wrappedValue.drawsShapes
                 ? "Hold the key and draw with one finger in the middle. The pointer stays still while you draw; a tap is still a click."
                 : "Give a shape an action to draw it in the middle. Until then, the middle is a normal trackpad.")
                .foregroundStyle(.secondary)
        }
    }

    private func edgeSection(_ title: String, action: Binding<SliderAction?>) -> some View {
        Section {
            Picker("Slider", selection: action) {
                Text("Off (normal trackpad)").tag(SliderAction?.none)
                Section("Levels") {
                    ForEach(SliderAction.levels, id: \.self) { slider in
                        Label(slider.title, systemImage: slider.symbol(for: 0.8)).tag(SliderAction?.some(slider))
                    }
                }
                Section("Steps") {
                    ForEach(SliderAction.steps, id: \.self) { slider in
                        Label(slider.title, systemImage: slider.symbol(for: 0.8)).tag(SliderAction?.some(slider))
                    }
                }
            }
        } header: {
            Text(title)
        } footer: {
            Text(action.wrappedValue?.hint ?? "This edge works like a normal trackpad.")
                .foregroundStyle(.secondary)
        }
    }

    private var buttonsSection: some View {
        Section {
            ForEach(Array(layout.wrappedValue.buttons.enumerated()), id: \.offset) { index, _ in
                ButtonRow(action: Binding(get: { layout.wrappedValue.buttons[safe: index] ?? .playPause },
                                          set: { new in
                                              // A late write after a row was removed must not go out of range.
                                              if layout.wrappedValue.buttons.indices.contains(index) {
                                                  layout.wrappedValue.buttons[index] = new
                                              }
                                          }),
                          canMoveLeft: index > 0,
                          canMoveRight: index < layout.wrappedValue.buttons.count - 1,
                          move: { offset in
                              layout.wrappedValue.buttons.swapAt(index, index + offset)
                          },
                          remove: { layout.wrappedValue.buttons.remove(at: index) })
            }
            if layout.wrappedValue.buttons.isEmpty {
                Text("No buttons. The top of the trackpad works normally.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button {
                    layout.wrappedValue.buttons.append(.playPause)
                } label: {
                    Label("Add Button", systemImage: "plus")
                }
                .disabled(layout.wrappedValue.buttons.count >= 8)
            }
        } header: {
            Text("Top buttons")
        } footer: {
            Text("Up to 8, left to right. Tap one, or slide along the row and let go on the one you want.")
                .foregroundStyle(.secondary)
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - One button in the list

private struct ButtonRow: View {
    @Binding var action: ButtonAction
    var canMoveLeft = false
    var canMoveRight = false
    /// Shapes have no order, so their rows hide the ‹ › buttons.
    var showsMove = true
    var move: (Int) -> Void = { _ in }
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if case .shortcut(let combo, let title, let symbol) = action {
                // A shortcut button can show any picture: click it to choose.
                Button { pickingSymbol = true } label: {
                    Image(systemName: symbol ?? "command").font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(.quaternary))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Choose the picture for this button")
                .popover(isPresented: $pickingSymbol, arrowEdge: .bottom) {
                    SymbolGrid(selected: symbol ?? "command") { name in
                        action = .shortcut(combo, title: title, symbol: name)
                        pickingSymbol = false
                    }
                }
            } else {
                icon
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(.quaternary))
            }

            Menu {
                ForEach(ButtonAction.groups, id: \.title) { group in
                    Menu(group.title) {
                        ForEach(group.actions, id: \.self) { item in
                            Button { action = item } label: { Label(item.title, systemImage: item.symbol) }
                        }
                    }
                }
                Divider()
                Button { chooseApp() } label: { Label("Open App…", systemImage: "app") }
                Button {
                    action = .openURL("", title: "Website")
                } label: {
                    Label("Open Website…", systemImage: "globe")
                }
                Menu {
                    if shortcutNames.isEmpty {
                        Text("No shortcuts yet. Make one in the Shortcuts app.")
                    }
                    ForEach(shortcutNames, id: \.self) { name in
                        Button(name) { action = .runShortcut(name) }
                    }
                } label: {
                    Label("Run Shortcut", systemImage: "square.stack.3d.up")
                }
                Button {
                    action = .shortcut(.unset, title: "Shortcut")
                } label: {
                    Label("Keyboard Shortcut…", systemImage: "command")
                }
            } label: {
                Text(menuTitle)
            }
            .fixedSize()
            .task { shortcutNames = await Self.loadShortcutNames() }

            if case .openApp(let path, let title) = action {
                Text(path.isEmpty ? "No app chosen" : title)
                    .foregroundStyle(path.isEmpty ? .secondary : .primary)
                Button("Change…") { chooseApp() }
            }

            if case .openURL(let url, let title) = action {
                TextField("example.com", text: Binding(
                    get: { url },
                    set: { action = .openURL($0, title: title == "Website" || title == Self.siteName(url) ? Self.siteName($0) : title) }))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 170)
                TextField("Name", text: Binding(
                    get: { title },
                    set: { action = .openURL(url, title: $0) }))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 110)
            }

            if case .shortcut(let combo, let title, let symbol) = action {
                ShortcutRecorder(combo: combo) { recorded in
                    // Name it after the keys unless the person already gave it a name.
                    let named = title != "Shortcut" && title != combo.display
                    action = .shortcut(recorded, title: named ? title : recorded.display, symbol: symbol)
                }
                TextField("Name", text: Binding(
                    get: { title },
                    set: { action = .shortcut(combo, title: $0, symbol: symbol) }))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 140)
            }

            Spacer()

            HStack(spacing: 10) {
                if showsMove {
                    Button { move(-1) } label: { Image(systemName: "chevron.left") }
                        .disabled(!canMoveLeft).help("Move left")
                    Button { move(1) } label: { Image(systemName: "chevron.right") }
                        .disabled(!canMoveRight).help("Move right")
                }
                Button(role: .destructive) { remove() } label: { Image(systemName: "minus.circle") }
                    .help("Remove")
            }
            .buttonStyle(.borderless)
        }
    }

    @State private var shortcutNames: [String] = []
    @State private var pickingSymbol = false

    @ViewBuilder
    private var icon: some View {
        if let path = action.appPath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().padding(3)
        } else {
            Image(systemName: action.symbol).font(.system(size: 13, weight: .semibold))
        }
    }

    private var menuTitle: String {
        switch action {
        case .shortcut: return "Keyboard Shortcut"
        case .openApp: return "Open App"
        case .openURL: return "Open Website"
        case .runShortcut(let name): return "Shortcut: \(name)"
        default: return action.title
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Choose"
        panel.message = "Choose the app this button opens."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        action = .openApp(path: url.path, title: FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: ""))
    }

    /// "https://www.youtube.com/watch" → "youtube.com", used as the button's name until you type one.
    static func siteName(_ text: String) -> String {
        guard let host = ButtonAction.webAddress(text)?.host() else { return "Website" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static func loadShortcutNames() async -> [String] {
        await Task.detached { SystemControls.shortcutNames() }.value
    }
}

/// A grid of pictures to choose from for a shortcut button.
private struct SymbolGrid: View {
    let selected: String
    let choose: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Button picture").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 6), count: 10), spacing: 6) {
                ForEach(Templates.pickableSymbols, id: \.self) { name in
                    Button { choose(name) } label: {
                        Image(systemName: name)
                            .font(.system(size: 14, weight: .medium))
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(name == selected ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.05)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
    }
}

/// Click, then press the keys: records a keyboard shortcut. Esc cancels.
private struct ShortcutRecorder: View {
    let combo: KeyCombo
    let onRecord: (KeyCombo) -> Void
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(recording ? "Press keys…" : (combo.isSet ? combo.display : "Record"))
                .monospaced(combo.isSet && !recording)
                .frame(minWidth: 80)
        }
        .buttonStyle(.bordered)
        .tint(recording ? .accentColor : nil)
        .onDisappear { stop() }
        // Don't keep system shortcuts paused while you work in another app.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        recording = true
        // Otherwise keys like ⇧⌘4 take a screenshot instead of being recorded.
        SystemControls.pauseSystemShortcuts(true)
        ShortcutCapture.handler = { code, flags in
            DispatchQueue.main.async { record(code: code, command: flags.contains(.maskCommand),
                                              option: flags.contains(.maskAlternate),
                                              control: flags.contains(.maskControl),
                                              shift: flags.contains(.maskShift)) }
            return true
        }
        // Backup for when EdgePad doesn't have Accessibility permission yet.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            record(code: event.keyCode, command: mods.contains(.command), option: mods.contains(.option),
                   control: mods.contains(.control), shift: mods.contains(.shift))
            return nil
        }
    }

    private func record(code: UInt16, command: Bool, option: Bool, control: Bool, shift: Bool) {
        guard recording else { return }
        let noModifiers = !(command || option || control || shift)
        if code == 53, noModifiers {   // Esc alone cancels
            stop()
            return
        }
        onRecord(KeyCombo(keyCode: code, command: command, option: option, control: control, shift: shift))
        stop()
    }

    private func stop() {
        if recording { SystemControls.pauseSystemShortcuts(false) }
        ShortcutCapture.handler = nil
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// A small drawing of a shape, with a dot where you start.
private struct ShapeGlyph: View {
    let kind: ShapeKind

    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 7
            let points = kind.drawing.map {
                CGPoint(x: inset + $0.x * (size.width - 2 * inset),
                        y: inset + (1 - $0.y) * (size.height - 2 * inset))
            }
            var path = Path()
            path.addLines(points)
            context.stroke(path, with: .color(.primary),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let start = points.first {
                context.fill(Path(ellipseIn: CGRect(x: start.x - 3, y: start.y - 3, width: 6, height: 6)),
                             with: .color(.accentColor))
            }
        }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.6)))
    }
}

// MARK: - Clickable picture of the pad

private struct PadPicture: View {
    let layout: Layout
    @Binding var selected: PadPart

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 8
            let edge = geo.size.width * CGFloat(PadEngine.edgeWidth)
            let top = geo.size.height * CGFloat(PadEngine.topHeight)
            HStack(spacing: gap) {
                edgeTile(.left, action: layout.left).frame(width: edge - gap)
                VStack(spacing: gap) {
                    buttonsTile.frame(height: top)
                    middleTile
                }
                edgeTile(.right, action: layout.right).frame(width: edge - gap)
            }
            .padding(10)
        }
        .aspectRatio(1.6, contentMode: .fit)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(.background.secondary)
                .shadow(color: .black.opacity(0.08), radius: 10, y: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.separator, lineWidth: 1))
    }

    private func tile<Content: View>(_ part: PadPart, @ViewBuilder content: () -> Content) -> some View {
        let isSelected = selected == part
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { selected = part } label: {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(shape.fill(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.16))
                                                  : AnyShapeStyle(.quaternary.opacity(0.6))))
                .overlay(shape.strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .animation(.easeOut(duration: 0.15), value: isSelected)
    }

    private func edgeTile(_ part: PadPart, action: SliderAction?) -> some View {
        tile(part) {
            VStack(spacing: 8) {
                Image(systemName: action?.symbol(for: 0.8) ?? "minus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(action == nil ? .tertiary : .primary)
                Text(action?.title ?? "Off")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .opacity(action == nil ? 0 : 1)
            }
            .padding(4)
        }
    }

    private var buttonsTile: some View {
        tile(.top) {
            if layout.buttons.isEmpty {
                Text("No buttons").font(.caption).foregroundStyle(.tertiary)
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(layout.buttons.enumerated()), id: \.offset) { _, action in
                        Image(systemName: action.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(.background))
                            .frame(maxWidth: .infinity)
                            .help(action.title)
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private var middleTile: some View {
        tile(.middle) {
            VStack(spacing: 6) {
                Image(systemName: layout.drawsShapes ? "scribble.variable" : "cursorarrow.click")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(layout.drawsShapes
                     ? "Draw shapes · \(layout.shapes.count) set"
                     : "Click · draw shapes")
                    .font(.caption.weight(.medium)).foregroundStyle(.tertiary)
            }
        }
    }
}

// MARK: - General

private struct GeneralPane: View {
    @ObservedObject var store: LayoutStore
    @State private var accessibilityAllowed = AXIsProcessTrusted()
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginMessage: String?

    private let recheck = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Picker("Hold this key", selection: $store.settings.general.holdKey) {
                    ForEach(HoldKey.allCases) { key in Text(key.title).tag(key) }
                }
            } header: {
                Text("Turning the pad on")
            } footer: {
                Text(store.settings.general.holdKey == .fn
                     ? "Tip: so fn doesn't also open emoji or dictation, set System Settings → Keyboard → “Press 🌐 key to” → Do Nothing."
                     : "While you hold it, one finger works the pad. Let go and your trackpad is back to normal. Shortcuts with this key still work; for ⌘-click, use the other ⌘ key.")
                    .foregroundStyle(.secondary)
            }

            Section("Feel") {
                LabeledContent("Slider speed") {
                    HStack {
                        Text("Slow").font(.caption).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { Double(store.settings.general.sliderSpeed) },
                                              set: { store.settings.general.sliderSpeed = Float($0) }),
                               in: 0.5...2.5)
                        Text("Fast").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 260)
                }
                Toggle("Tick in the trackpad as sliders move", isOn: $store.settings.general.haptics)
            }

            Section("Picture of the pad") {
                Picker("Show it", selection: $store.settings.general.indicator) {
                    ForEach(IndicatorPlacement.allCases) { p in Text(p.title).tag(p) }
                }
            }

            Section {
                Toggle("Open \(Brand.name) when you log in", isOn: Binding(get: { openAtLogin }, set: setOpenAtLogin))
                if let loginMessage {
                    Text(loginMessage).font(.callout).foregroundStyle(.secondary)
                }
            } header: {
                Text("Startup")
            }

            Section("Permission") {
                HStack {
                    Label(accessibilityAllowed ? "Accessibility is allowed" : "Accessibility is not allowed",
                          systemImage: accessibilityAllowed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(accessibilityAllowed ? Color.green : Color.orange)
                    Spacer()
                    Button("Open Privacy Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
            }

            Section {
                LabeledContent("Layout files") {
                    HStack {
                        Button("Import…") { LayoutTransfer.chooseAndImport(into: store) }
                        Button("Export All…") {
                            LayoutTransfer.export(store.settings.layouts, suggestedName: "My \(Brand.name) Layouts")
                        }
                    }
                }
            } header: {
                Text("Layouts")
            } footer: {
                Text("A layout file (.glyde) can be sent to a friend or kept as a backup. Double-click one to add it.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Version", value: Brand.version)
                if Updater.shared.isAvailable {
                    Toggle("Check for updates automatically", isOn: Binding(
                        get: { Updater.shared.checksAutomatically },
                        set: { Updater.shared.checksAutomatically = $0 }))
                    LabeledContent("Updates") {
                        Button("Check Now") { Updater.shared.checkNow() }
                    }
                }
                LabeledContent("Settings file") {
                    Button("Show in Finder") {
                        store.save()
                        NSWorkspace.shared.activateFileViewerSelecting([LayoutStore.fileURL])
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("General")
        .onReceive(recheck) { _ in
            accessibilityAllowed = AXIsProcessTrusted()
            openAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginMessage = SMAppService.mainApp.status == .requiresApproval
                ? "Allow \(Brand.name) in System Settings → General → Login Items."
                : nil
        } catch {
            loginMessage = "Couldn't change this: \(error.localizedDescription)"
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}
