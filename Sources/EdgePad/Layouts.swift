import AppKit
import Combine

/// What the pad does: one slider per edge and a row of buttons along the top.
struct Layout: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// The app this layout is for. `nil` means the "Everything" layout, used for all other apps.
    var appBundleID: String?
    /// `nil` turns that edge off, so it works like a normal trackpad.
    var left: SliderAction?
    var right: SliderAction?
    var buttons: [ButtonAction]
    /// Shapes drawn in the middle, and what each does. Empty means the middle is a normal trackpad.
    var shapes: [ShapeKind: ButtonAction] = [:]

    var drawsShapes: Bool { !shapes.isEmpty }

    static let everything = Layout(name: "Everything", appBundleID: nil,
                                   left: .volume, right: .brightness,
                                   buttons: [.previousTrack, .playPause, .nextTrack])

    static let safari = Layout(name: "Safari", appBundleID: "com.apple.Safari",
                               left: .volume, right: .brightness,
                               buttons: [.back, .reload, .forward])
}

// Layouts written by hand or by a newer version still load: a missing id gets a new one,
// and a button this version doesn't know is left out instead of failing the whole layout.
extension Layout {
    private enum Keys: String, CodingKey { case id, name, appBundleID, left, right, buttons, shapes }

    private struct LenientButton: Decodable {
        let action: ButtonAction?
        init(from decoder: Decoder) throws { action = try? ButtonAction(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Layout"
        appBundleID = try c.decodeIfPresent(String.self, forKey: .appBundleID)
        left = try? c.decodeIfPresent(SliderAction.self, forKey: .left)
        right = try? c.decodeIfPresent(SliderAction.self, forKey: .right)
        buttons = Array((try c.decodeIfPresent([LenientButton].self, forKey: .buttons) ?? [])
            .compactMap(\.action).prefix(Layout.maxButtons))
        var shapes: [ShapeKind: ButtonAction] = [:]
        for (key, value) in (try? c.decodeIfPresent([String: LenientButton].self, forKey: .shapes)) ?? [:] {
            if let kind = ShapeKind(rawValue: key), let action = value.action { shapes[kind] = action }
        }
        self.shapes = shapes
    }

    static let maxButtons = 8

    /// Decodes a list of layouts, leaving out any that can't be read instead of failing them all.
    struct Lenient: Decodable {
        let layout: Layout?
        init(from decoder: Decoder) throws { layout = try? Layout(from: decoder) }
    }
}

/// A shared layout file (.glyde): one or more layouts.
struct LayoutFile: Codable {
    var format = "Glyde layouts"
    var version = 1
    var layouts: [Layout]

    static let fileExtension = "glyde"

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func read(from url: URL) throws -> [Layout] {
        let data = try Data(contentsOf: url)
        // Also accept a bare layout, or a whole settings file.
        if let file = try? JSONDecoder().decode(LayoutFile.self, from: data), !file.layouts.isEmpty { return file.layouts }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           object["name"] is String, object["buttons"] is [Any],
           let one = try? JSONDecoder().decode(Layout.self, from: data) { return [one] }
        // A whole settings file (it has no "format" marker; a layout file whose layouts were all unreadable does).
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard object?["format"] == nil else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No usable layouts in the file"))
        }
        return try JSONDecoder().decode(SettingsFile.self, from: data).layouts
    }
}

extension LayoutFile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(String.self, forKey: .format)
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        layouts = try c.decode([Layout.Lenient].self, forKey: .layouts).compactMap(\.layout)
    }
}

/// Everything Glyde saves to disk.
struct SettingsFile: Codable, Equatable {
    var version = 1
    var layouts: [Layout]
    var general = GeneralSettings()

    static let defaults = SettingsFile(layouts: [.everything, .safari])
}

extension SettingsFile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        layouts = try c.decode([Layout.Lenient].self, forKey: .layouts).compactMap(\.layout)
        // There must always be an "Everything" layout.
        if !layouts.contains(where: { $0.appBundleID == nil }) { layouts.insert(.everything, at: 0) }
        general = (try? c.decodeIfPresent(GeneralSettings.self, forKey: .general)) ?? GeneralSettings()
    }
}

/// Loads and saves layouts, and picks the right one for the app in front.
final class LayoutStore: ObservableObject {
    /// Changes are saved to disk shortly after they happen.
    @Published var settings: SettingsFile {
        didSet { if settings != oldValue { scheduleSave() } }
    }
    private var pendingSave: DispatchWorkItem?
    /// Asks the Settings window to show this layout (after an import, say).
    @Published var focus: UUID?

    var general: GeneralSettings { settings.general }

    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Glyde", isDirectory: true).appendingPathComponent("settings.json")
    }

    /// Before the app was called Glyde its settings lived in an "EdgePad" folder: move them over once.
    private static func moveOldSettings() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = base.appendingPathComponent("EdgePad", isDirectory: true)
        let new = fileURL.deletingLastPathComponent()
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        try? fm.moveItem(at: old, to: new)
    }

    init() {
        settings = Self.load()
    }

    var everything: Layout {
        settings.layouts.first { $0.appBundleID == nil } ?? .everything
    }

    func layout(for bundleID: String?) -> Layout {
        guard let bundleID else { return everything }
        return settings.layouts.first { $0.appBundleID == bundleID } ?? everything
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    // MARK: Editing

    func layout(id: UUID) -> Layout? {
        settings.layouts.first { $0.id == id }
    }

    func update(_ layout: Layout) {
        guard let i = settings.layouts.firstIndex(where: { $0.id == layout.id }) else { return }
        settings.layouts[i] = layout
    }

    /// Adds a layout for an app: its ready-made layout if there is one, otherwise a copy of "Everything".
    /// Returns the existing one if the app already has a layout.
    @discardableResult
    func addLayout(bundleID: String, name: String) -> Layout {
        if let existing = settings.layouts.first(where: { $0.appBundleID == bundleID }) { return existing }
        var layout: Layout
        if let template = Templates.forApp(bundleID) {
            layout = template.makeLayout()
        } else {
            layout = everything
            layout.id = UUID()
            layout.appBundleID = bundleID
        }
        layout.name = name
        settings.layouts.append(layout)
        return layout
    }

    /// The layout already used for this app (nil = Everything), if any.
    func existingLayout(for bundleID: String?) -> Layout? {
        settings.layouts.first { $0.appBundleID == bundleID }
    }

    /// Puts a layout in: replaces the one for the same app, keeping its place, or adds it.
    @discardableResult
    func put(_ incoming: Layout) -> Layout {
        var layout = incoming
        layout.buttons = Array(layout.buttons.prefix(Layout.maxButtons))
        if let i = settings.layouts.firstIndex(where: { $0.appBundleID == incoming.appBundleID }) {
            layout.id = settings.layouts[i].id
            if layout.appBundleID == nil { layout.name = "Everything" }
            settings.layouts[i] = layout
        } else {
            layout.id = UUID()
            settings.layouts.append(layout)
        }
        return layout
    }

    func removeLayout(id: UUID) {
        settings.layouts.removeAll { $0.id == id && $0.appBundleID != nil }
    }

    func save() {
        pendingSave?.cancel()
        do {
            let url = Self.fileURL
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(settings).write(to: url, options: .atomic)
        } catch {
            NSLog("Glyde: could not save settings: \(error)")
        }
    }

    private static func load() -> SettingsFile {
        moveOldSettings()
        let url = fileURL
        guard let data = try? Data(contentsOf: url) else {
            // First launch: write the defaults so there is a file to look at.
            let store = SettingsFile.defaults
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? encoder.encode(store).write(to: url, options: .atomic)
            return store
        }
        do {
            return try JSONDecoder().decode(SettingsFile.self, from: data)
        } catch {
            // Keep the unreadable file instead of overwriting it, and start from the defaults.
            let backup = url.deletingLastPathComponent().appendingPathComponent("settings.unreadable.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: url, to: backup)
            NSLog("Glyde: settings file was unreadable (\(error)); kept it as \(backup.lastPathComponent)")
            return .defaults
        }
    }
}
