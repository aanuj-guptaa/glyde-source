import AppKit
import Carbon.HIToolbox

/// What an edge slider can control.
/// Level sliders (volume, brightness, keyboard light) set a value from 0 to 100%.
/// Step sliders (scroll, zoom, tabs, undo) do something each time your finger moves a little.
enum SliderAction: String, Codable, CaseIterable {
    case volume
    case brightness
    case keyboardLight
    case scroll
    case zoom
    case tabs
    case undo

    static let levels: [SliderAction] = [.volume, .brightness, .keyboardLight]
    static let steps: [SliderAction] = [.scroll, .zoom, .tabs, .undo]

    var title: String {
        switch self {
        case .volume: return "Volume"
        case .brightness: return "Brightness"
        case .keyboardLight: return "Keyboard Light"
        case .scroll: return "Scroll"
        case .zoom: return "Zoom"
        case .tabs: return "Switch Tabs"
        case .undo: return "Undo / Redo"
        }
    }

    /// What sliding up and down does, for Settings.
    var hint: String {
        switch self {
        case .volume, .brightness, .keyboardLight: return "Slide one finger up or down along this edge."
        case .scroll: return "Slide along this edge to scroll whatever is under the pointer."
        case .zoom: return "Slide up to zoom in, down to zoom out (⌘+ and ⌘−)."
        case .tabs: return "Slide up for the next tab, down for the one before (⌃⇥ and ⌃⇧⇥)."
        case .undo: return "Slide down to undo, up to redo, one step at a time (⌘Z and ⇧⌘Z)."
        }
    }

    /// Step sliders have no level to show.
    var isStepper: Bool { Self.steps.contains(self) }

    /// How far a finger moves (0...1 of the trackpad height) for one step.
    var stepSize: Float {
        switch self {
        case .scroll: return 0.06     // only for the haptic tick; scrolling itself is smooth
        case .zoom: return 0.10
        case .tabs: return 0.12
        case .undo: return 0.09
        default: return 1
        }
    }

    func symbol(for value: Float) -> String {
        switch self {
        case .volume:
            switch value {
            case ..<0.01: return "speaker.slash.fill"
            case ..<0.34: return "speaker.wave.1.fill"
            case ..<0.67: return "speaker.wave.2.fill"
            default: return "speaker.wave.3.fill"
            }
        case .brightness:
            return value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .keyboardLight: return value < 0.5 ? "light.min" : "light.max"
        case .scroll: return "arrow.up.and.down"
        case .zoom: return "plus.magnifyingglass"
        case .tabs: return "square.on.square"
        case .undo: return "arrow.uturn.backward"
        }
    }

    func read() -> Float? {
        switch self {
        case .volume: return SystemControls.volume()
        case .brightness: return SystemControls.brightness()
        case .keyboardLight: return SystemControls.keyboardBrightness()
        default: return nil
        }
    }

    func write(_ value: Float) {
        switch self {
        case .volume: SystemControls.setVolume(value)
        case .brightness: SystemControls.setBrightness(value)
        case .keyboardLight: SystemControls.setKeyboardBrightness(value)
        default: break
        }
    }

    /// One step of a step slider. `up` is the finger moving away from you.
    func step(up: Bool) {
        switch self {
        case .zoom: KeyCombo(keyCode: up ? 24 : 27, command: true).press()            // ⌘= / ⌘-
        case .tabs: KeyCombo(keyCode: 48, control: true, shift: !up).press()           // ⌃⇥ / ⌃⇧⇥
        case .undo: KeyCombo(keyCode: 6, command: true, shift: up).press()             // ⇧⌘Z / ⌘Z
        default: break
        }
    }
}

/// A key and its modifier keys, for actions that press a keyboard shortcut.
struct KeyCombo: Codable, Hashable {
    var keyCode: UInt16
    var command = false
    var option = false
    var control = false
    var shift = false

    var flags: CGEventFlags {
        var f = CGEventFlags()
        if command { f.insert(.maskCommand) }
        if option { f.insert(.maskAlternate) }
        if control { f.insert(.maskControl) }
        if shift { f.insert(.maskShift) }
        return f
    }

    /// A shortcut that has not been recorded yet.
    static let unsetKeyCode: UInt16 = .max
    static let unset = KeyCombo(keyCode: unsetKeyCode)
    var isSet: Bool { keyCode != Self.unsetKeyCode }

    /// Marks key presses Glyde makes itself, so its own event tap can tell them apart.
    static let marker: Int64 = 0x476C_7964   // "Glyd"

    func press() {
        guard isSet else { return }
        SystemControls.heldKeysMuddled = true
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
            event?.flags = flags
            event?.setIntegerValueField(.eventSourceUserData, value: Self.marker)
            event?.post(tap: .cghidEventTap)
        }
    }
}

extension KeyCombo {
    /// How the shortcut is written, e.g. "⌃⌥⇧⌘T".
    var display: String {
        guard isSet else { return "" }
        var text = ""
        if control { text += "⌃" }
        if option { text += "⌥" }
        if shift { text += "⇧" }
        if command { text += "⌘" }
        return text + Self.keyName(keyCode)
    }

    static func keyName(_ code: UInt16) -> String {
        let special: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 117: "⌦",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        if let name = special[code] { return name }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return "Key \(code)"
        }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return "Key \(code)" }
            var deadKeys: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length = 0
            UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &length, &chars)
            let name = String(utf16CodeUnits: chars, count: length).uppercased()
            return name.isEmpty ? "Key \(code)" : name
        }
    }
}

/// What a top-row button can do.
enum ButtonAction: Codable, Hashable {
    // Media
    case playPause, previousTrack, nextTrack, mute
    // Browser and tabs
    case back, forward, reload, newTab, closeTab, reopenTab, nextTab, previousTab
    // Editing
    case copy, paste, cut, undo, redo
    // Windows and screen
    case missionControl, appWindows, showDesktop, spotlight, fullScreen, minimize, lockScreen, sleepDisplay
    // Screenshots
    case screenshotScreen, screenshotArea, screenshotTool
    // Things you choose
    case openApp(path: String, title: String)
    case openURL(String, title: String)
    case runShortcut(String)
    /// `symbol` is the SF Symbol shown on the button; nil shows ⌘.
    case shortcut(KeyCombo, title: String, symbol: String? = nil)

    /// Built-in actions in the groups the Settings menu shows.
    static let groups: [(title: String, actions: [ButtonAction])] = [
        ("Media", [.playPause, .previousTrack, .nextTrack, .mute]),
        ("Browser and Tabs", [.back, .forward, .reload, .newTab, .closeTab, .reopenTab, .nextTab, .previousTab]),
        ("Editing", [.copy, .paste, .cut, .undo, .redo]),
        ("Windows and Screen", [.missionControl, .appWindows, .showDesktop, .spotlight, .fullScreen,
                                .minimize, .lockScreen, .sleepDisplay]),
        ("Screenshots", [.screenshotScreen, .screenshotArea, .screenshotTool]),
    ]

    static let builtIns: [ButtonAction] = groups.flatMap(\.actions)

    var isShortcut: Bool {
        if case .shortcut = self { return true }
        return false
    }

    /// The built-in key presses, for actions that are just a keyboard shortcut.
    private var keys: KeyCombo? {
        switch self {
        case .back: return KeyCombo(keyCode: 33, command: true)                  // ⌘[
        case .forward: return KeyCombo(keyCode: 30, command: true)               // ⌘]
        case .reload: return KeyCombo(keyCode: 15, command: true)                // ⌘R
        case .newTab: return KeyCombo(keyCode: 17, command: true)                // ⌘T
        case .closeTab: return KeyCombo(keyCode: 13, command: true)              // ⌘W
        case .reopenTab: return KeyCombo(keyCode: 17, command: true, shift: true) // ⇧⌘T
        case .nextTab: return KeyCombo(keyCode: 48, control: true)               // ⌃⇥
        case .previousTab: return KeyCombo(keyCode: 48, control: true, shift: true) // ⌃⇧⇥
        case .copy: return KeyCombo(keyCode: 8, command: true)                   // ⌘C
        case .paste: return KeyCombo(keyCode: 9, command: true)                  // ⌘V
        case .cut: return KeyCombo(keyCode: 7, command: true)                    // ⌘X
        case .undo: return KeyCombo(keyCode: 6, command: true)                   // ⌘Z
        case .redo: return KeyCombo(keyCode: 6, command: true, shift: true)      // ⇧⌘Z
        case .spotlight: return KeyCombo(keyCode: 49, command: true)             // ⌘Space
        case .fullScreen: return KeyCombo(keyCode: 3, command: true, control: true) // ⌃⌘F
        case .minimize: return KeyCombo(keyCode: 46, command: true)              // ⌘M
        case .screenshotScreen: return KeyCombo(keyCode: 20, command: true, shift: true) // ⇧⌘3
        case .screenshotArea: return KeyCombo(keyCode: 21, command: true, shift: true)   // ⇧⌘4
        case .screenshotTool: return KeyCombo(keyCode: 23, command: true, shift: true)   // ⇧⌘5
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .playPause: return "Play/Pause"
        case .previousTrack: return "Previous"
        case .nextTrack: return "Next"
        case .mute: return "Mute"
        case .back: return "Back"
        case .forward: return "Forward"
        case .reload: return "Reload"
        case .newTab: return "New Tab"
        case .closeTab: return "Close Tab"
        case .reopenTab: return "Reopen Closed Tab"
        case .nextTab: return "Next Tab"
        case .previousTab: return "Previous Tab"
        case .copy: return "Copy"
        case .paste: return "Paste"
        case .cut: return "Cut"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .missionControl: return "Mission Control"
        case .appWindows: return "App Windows"
        case .showDesktop: return "Show Desktop"
        case .spotlight: return "Spotlight"
        case .fullScreen: return "Full Screen"
        case .minimize: return "Minimize"
        case .lockScreen: return "Lock Screen"
        case .sleepDisplay: return "Turn Off Display"
        case .screenshotScreen: return "Screenshot"
        case .screenshotArea: return "Screenshot Area"
        case .screenshotTool: return "Screenshot Tool"
        case .openApp(_, let title): return title
        case .openURL(_, let title): return title
        case .runShortcut(let name): return name.isEmpty ? "Run Shortcut" : name
        case .shortcut(_, let title, _): return title
        }
    }

    var symbol: String {
        switch self {
        case .playPause: return "playpause.fill"
        case .previousTrack: return "backward.fill"
        case .nextTrack: return "forward.fill"
        case .mute: return "speaker.slash.fill"
        case .back: return "chevron.backward"
        case .forward: return "chevron.forward"
        case .reload: return "arrow.clockwise"
        case .newTab: return "plus.square.on.square"
        case .closeTab: return "xmark.square"
        case .reopenTab: return "arrow.uturn.backward.square"
        case .nextTab: return "arrow.right.square"
        case .previousTab: return "arrow.left.square"
        case .copy: return "doc.on.doc"
        case .paste: return "doc.on.clipboard"
        case .cut: return "scissors"
        case .undo: return "arrow.uturn.backward"
        case .redo: return "arrow.uturn.forward"
        case .missionControl: return "rectangle.3.group"
        case .appWindows: return "rectangle.stack"
        case .showDesktop: return "menubar.dock.rectangle"
        case .spotlight: return "magnifyingglass"
        case .fullScreen: return "arrow.up.left.and.arrow.down.right"
        case .minimize: return "minus.square"
        case .lockScreen: return "lock.fill"
        case .sleepDisplay: return "moon.fill"
        case .screenshotScreen: return "camera.viewfinder"
        case .screenshotArea: return "rectangle.dashed"
        case .screenshotTool: return "camera.fill"
        case .openApp: return "app.fill"
        case .openURL: return "globe"
        case .runShortcut: return "square.stack.3d.up.fill"
        case .shortcut(_, _, let symbol): return symbol ?? "command"
        }
    }

    /// The app to show as the button's picture, for Open App.
    var appPath: String? {
        if case .openApp(let path, _) = self, !path.isEmpty { return path }
        return nil
    }

    func perform() {
        if let keys { keys.press(); return }
        switch self {
        case .playPause: SystemControls.press(.playPause)
        case .nextTrack: SystemControls.press(.next)
        case .previousTrack: SystemControls.press(.previous)
        case .mute: SystemControls.toggleMute()
        case .missionControl: SystemControls.missionControl()
        case .appWindows: SystemControls.missionControl("2")
        case .showDesktop: SystemControls.missionControl("1")
        case .lockScreen: SystemControls.lockScreen()
        case .sleepDisplay: SystemControls.sleepDisplay()
        case .openApp(let path, _):
            guard !path.isEmpty else { return }
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path),
                                               configuration: NSWorkspace.OpenConfiguration())
        case .openURL(let text, _):
            if let url = Self.webAddress(text) { NSWorkspace.shared.open(url) }
        case .runShortcut(let name): SystemControls.runShortcut(name)
        case .shortcut(let combo, _, _): combo.press()
        default: break
        }
    }

    /// Turns "example.com" into "https://example.com". Nil if it isn't usable.
    static func webAddress(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("://") { return URL(string: trimmed) }
        return URL(string: "https://" + trimmed)
    }
}

// Saved as a plain word ("playPause") for built-in actions, or as an object for
// the others: {"shortcut": {...}, "title": "..."}, {"openApp": "/Applications/...", "title": "..."},
// {"openURL": "...", "title": "..."} or {"runShortcut": "..."}.
extension ButtonAction {
    private static let simple: [String: ButtonAction] = [
        "playPause": .playPause, "previousTrack": .previousTrack, "nextTrack": .nextTrack, "mute": .mute,
        "back": .back, "forward": .forward, "reload": .reload, "newTab": .newTab, "closeTab": .closeTab,
        "reopenTab": .reopenTab, "nextTab": .nextTab, "previousTab": .previousTab,
        "copy": .copy, "paste": .paste, "cut": .cut, "undo": .undo, "redo": .redo,
        "missionControl": .missionControl, "appWindows": .appWindows, "showDesktop": .showDesktop,
        "spotlight": .spotlight, "fullScreen": .fullScreen, "minimize": .minimize,
        "lockScreen": .lockScreen, "sleepDisplay": .sleepDisplay,
        "screenshotScreen": .screenshotScreen, "screenshotArea": .screenshotArea, "screenshotTool": .screenshotTool,
    ]

    private var simpleName: String? {
        Self.simple.first { $0.value == self }?.key
    }

    private enum Keys: String, CodingKey { case shortcut, openApp, openURL, runShortcut, title, symbol }

    init(from decoder: Decoder) throws {
        if let name = try? decoder.singleValueContainer().decode(String.self) {
            guard let action = Self.simple[name] else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "Unknown action \"\(name)\""))
            }
            self = action
            return
        }
        let c = try decoder.container(keyedBy: Keys.self)
        let title = try c.decodeIfPresent(String.self, forKey: .title)
        if let path = try c.decodeIfPresent(String.self, forKey: .openApp) {
            self = .openApp(path: path, title: title ?? "Open App")
        } else if let url = try c.decodeIfPresent(String.self, forKey: .openURL) {
            self = .openURL(url, title: title ?? "Website")
        } else if let name = try c.decodeIfPresent(String.self, forKey: .runShortcut) {
            self = .runShortcut(name)
        } else {
            self = .shortcut(try c.decode(KeyCombo.self, forKey: .shortcut), title: title ?? "Shortcut",
                             symbol: try c.decodeIfPresent(String.self, forKey: .symbol))
        }
    }

    func encode(to encoder: Encoder) throws {
        if let name = simpleName {
            var c = encoder.singleValueContainer()
            try c.encode(name)
            return
        }
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .shortcut(let combo, let title, let symbol):
            try c.encode(combo, forKey: .shortcut)
            try c.encode(title, forKey: .title)
            try c.encodeIfPresent(symbol, forKey: .symbol)
        case .openApp(let path, let title):
            try c.encode(path, forKey: .openApp)
            try c.encode(title, forKey: .title)
        case .openURL(let url, let title):
            try c.encode(url, forKey: .openURL)
            try c.encode(title, forKey: .title)
        case .runShortcut(let name):
            try c.encode(name, forKey: .runShortcut)
        default:
            break
        }
    }
}
