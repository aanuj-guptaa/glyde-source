import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A shared layout file, "Name.glyde" (declared in the app's Info.plist; older files end in .edgepad).
    static let edgepadLayout = UTType(exportedAs: (Bundle.main.bundleIdentifier ?? "io.github.aanuj-guptaa.glyde") + ".layout",
                                      conformingTo: .json)
}

// MARK: - Import and export

/// Saving layouts to a file and opening layout files, with the questions that come with it.
enum LayoutTransfer {

    /// Asks where to save, then writes the layouts to a .glyde file.
    static func export(_ layouts: [Layout], suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.edgepadLayout]
        panel.nameFieldStringValue = suggestedName + "." + LayoutFile.fileExtension
        panel.message = layouts.count == 1
            ? "Save this layout as a file you can send to someone or keep as a backup."
            : "Save all your layouts as one file."
        panel.prompt = "Export"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try LayoutFile(layouts: layouts).data().write(to: url, options: .atomic)
        } catch {
            show(error: "\(Brand.name) couldn't save the file.", detail: error.localizedDescription)
        }
    }

    /// Asks for files, then imports them.
    static func chooseAndImport(into store: LayoutStore) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.edgepadLayout, .json]
        panel.allowsMultipleSelection = true
        panel.message = "Choose a \(Brand.name) layout file."
        panel.prompt = "Import"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        importFiles(panel.urls, into: store)
    }

    /// Reads layout files and adds their layouts. If an app already has a layout,
    /// asks before replacing it. Shows the last imported layout in Settings.
    static func importFiles(_ urls: [URL], into store: LayoutStore) {
        var incoming: [Layout] = []
        for url in urls {
            do {
                incoming += try LayoutFile.read(from: url)
            } catch {
                show(error: "“\(url.lastPathComponent)” isn't a \(Brand.name) layout.",
                     detail: "\(Brand.name) can open .glyde layout files exported from \(Brand.name).")
            }
        }
        guard !incoming.isEmpty else { return }

        // One layout per app: the last one in the files wins.
        var byApp: [String: Layout] = [:]
        var order: [String] = []
        for layout in incoming {
            let key = layout.appBundleID ?? ""
            if byApp[key] == nil { order.append(key) }
            byApp[key] = layout
        }
        let layouts = order.compactMap { byApp[$0] }

        let clashes = layouts.filter { store.existingLayout(for: $0.appBundleID) != nil }
        var replace = true
        if !clashes.isEmpty {
            let alert = NSAlert()
            if clashes.count == 1, let one = clashes.first {
                alert.messageText = "Replace your layout for \(one.name)?"
                alert.informativeText = "You already have a layout for \(one.name). The one in the file will take its place."
            } else {
                alert.messageText = "Replace \(clashes.count) of your layouts?"
                alert.informativeText = "You already have layouts for "
                    + ListFormatter.localizedString(byJoining: clashes.map(\.name))
                    + ". The ones in the file will take their place."
            }
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: layouts.count > clashes.count ? "Keep Mine, Add the Rest" : "Keep Mine")
            NSApp.activate(ignoringOtherApps: true)
            replace = alert.runModal() == .alertFirstButtonReturn
        }

        var last: Layout?
        for layout in layouts {
            if !replace, store.existingLayout(for: layout.appBundleID) != nil { continue }
            last = store.put(layout)
        }
        if let last { store.focus = last.id }
    }

    private static func show(error message: String, detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

// MARK: - Ready-made layouts

/// Ready-made layouts for popular apps, shown in the Settings window. Apps on this Mac come first.
struct TemplateGallery: View {
    @ObservedObject var store: LayoutStore
    /// Shows a layout in the editor.
    let open: (UUID) -> Void
    @State private var category = "All"

    private func installed(_ t: Template) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: t.bundleID) != nil
    }

    private var shown: [Template] {
        Templates.all.filter { category == "All" || $0.category == category }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ready-made Layouts").font(.title2.weight(.semibold))
                    Text("Start from a layout made for the app, then change anything you like.")
                        .foregroundStyle(.secondary)
                }
                Picker("Category", selection: $category) {
                    Text("All").tag("All")
                    ForEach(Templates.categories, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.top, 16)
                .padding(.bottom, 20)

                let onMac = shown.filter(installed)
                let others = shown.filter { !installed($0) }
                VStack(alignment: .leading, spacing: 24) {
                    if !onMac.isEmpty { section("On this Mac", onMac) }
                    if !others.isEmpty { section("Other apps", others) }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
        }
        .navigationTitle("Ready-made Layouts")
        .onAppear {
            // Developer preview: `--gallery-category Code` opens on one category.
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--gallery-category"), i + 1 < args.count { category = args[i + 1] }
        }
    }

    private func section(_ title: String, _ templates: [Template]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                ForEach(templates) { template in
                    TemplateCard(template: template,
                                 existing: store.existingLayout(for: template.bundleID)?.id,
                                 add: { add(template) },
                                 open: open)
                }
            }
        }
    }

    private func add(_ template: Template) {
        if store.existingLayout(for: template.bundleID) != nil {
            let alert = NSAlert()
            alert.messageText = "Replace your layout for \(template.name)?"
            alert.informativeText = "Your changes to it will be lost."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        store.put(template.makeLayout())
    }
}

private struct TemplateCard: View {
    let template: Template
    let existing: UUID?
    let add: () -> Void
    let open: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AppIcon(bundleID: template.bundleID, name: template.name, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(template.name).font(.headline).lineLimit(1)
                    Text(template.category).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            MiniPad(left: template.left, right: template.right, buttons: template.buttons)
            Text(template.blurb)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            HStack {
                if let existing {
                    Label("Added", systemImage: "checkmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Replace", action: add).help("Start over from the ready-made layout")
                    Button("Edit") { open(existing) }
                } else {
                    Spacer()
                    Button("Add", action: add).buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.background.secondary))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator))
    }
}

/// Stands in for an app's icon when the app isn't installed: its first letter on its colour.
struct LetterTile: View {
    let bundleID: String
    let name: String
    let size: CGFloat

    /// Each app's main colour, close to its own icon.
    private static let colors: [String: UInt32] = [
        "com.apple.Safari": 0x1E8BF0, "com.google.Chrome": 0x4285F4, "company.thebrowser.Browser": 0xFF4F6D,
        "org.mozilla.firefox": 0xFF7139, "com.microsoft.edgemac": 0x0FA3B1, "com.brave.Browser": 0xFB542B,
        "com.apple.Music": 0xFA2D48, "com.spotify.client": 0x1DB954,
        "us.zoom.xos": 0x2D8CFF, "com.microsoft.teams2": 0x5B5FC7,
        "com.apple.finder": 0x1E90FF, "com.apple.mail": 0x1A8CFF, "com.tinyspeck.slackmacgap": 0x611F69,
        "notion.id": 0x2F2F2F, "com.apple.Notes": 0xE9B500, "com.apple.iWork.Keynote": 0x1F7AE0,
        "com.apple.Preview": 0x3A8DDE,
        "com.microsoft.VSCode": 0x007ACC, "com.todesktop.230313mzl4w4u92": 0x1C1C1C,
        "com.apple.dt.Xcode": 0x1575F9, "com.apple.Terminal": 0x2B2B2B,
        "com.figma.Desktop": 0xA259FF, "com.apple.Photos": 0xF5A623,
    ]

    private static let fallback: [UInt32] = [0x5E6AD2, 0x2F9E8F, 0xD9534F, 0xE58E26, 0x7A5AF8, 0x3B82F6]

    private var color: Color {
        let hex = Self.colors[bundleID]
            ?? Self.fallback[Int(bundleID.unicodeScalars.reduce(0) { $0 &+ $1.value } % UInt32(Self.fallback.count))]
        return Color(red: Double((hex >> 16) & 0xFF) / 255,
                     green: Double((hex >> 8) & 0xFF) / 255,
                     blue: Double(hex & 0xFF) / 255)
    }

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(color)
            .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom)))
            .overlay(
                Text(name.first.map { String($0).uppercased() } ?? "?")
                    .font(.system(size: size * 0.52, weight: .bold, design: .rounded))
                    .foregroundStyle(.white))
            .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .frame(width: size, height: size)
    }
}

/// A tiny picture of a layout: the two edges and the row of buttons.
struct MiniPad: View {
    let left: SliderAction?
    let right: SliderAction?
    let buttons: [ButtonAction]

    var body: some View {
        HStack(spacing: 5) {
            edge(left)
            VStack(spacing: 5) {
                HStack(spacing: 0) {
                    ForEach(buttons.indices, id: \.self) { i in
                        Group {
                            if let path = buttons[i].appPath {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 14, height: 14)
                            } else {
                                Image(systemName: buttons[i].symbol).font(.system(size: 10, weight: .semibold))
                            }
                        }
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(.quaternary))
                        .frame(maxWidth: .infinity)
                        .help(buttons[i].title)
                    }
                }
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.5)))
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.35))
            }
            edge(right)
        }
        .padding(6)
        .frame(height: 96)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary.opacity(0.4)))
    }

    private func edge(_ action: SliderAction?) -> some View {
        VStack(spacing: 4) {
            if let action {
                Image(systemName: action.symbol(for: 0.8)).font(.system(size: 10, weight: .semibold))
                // Each word on its own line, shrunk to fit rather than broken in the middle.
                Text(action.title.replacingOccurrences(of: " / ", with: "/").replacingOccurrences(of: " ", with: "\n"))
                    .font(.system(size: 8, weight: .medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 2)
            }
        }
        .foregroundStyle(.secondary)
        .frame(width: 38)
        .frame(maxHeight: .infinity)
        .background(Capsule().fill(.quaternary.opacity(action == nil ? 0.25 : 0.6)))
        .help(action?.title ?? "Off")
    }
}
