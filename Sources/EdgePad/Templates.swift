import Foundation

/// A ready-made layout for a popular app. Adding one makes an ordinary layout you can then change.
struct Template: Identifiable {
    var id: String { bundleID }
    let bundleID: String
    let name: String
    let category: String
    let blurb: String
    let left: SliderAction?
    let right: SliderAction?
    let buttons: [ButtonAction]

    /// A fresh layout made from this template.
    func makeLayout() -> Layout {
        Layout(name: name, appBundleID: bundleID, left: left, right: right, buttons: buttons)
    }
}

enum Templates {
    static func forApp(_ bundleID: String?) -> Template? {
        guard let bundleID else { return nil }
        return all.first { $0.bundleID == bundleID }
    }

    static let categories = ["Browsers", "Music", "Calls", "Work", "Code", "Creative"]

    static let all: [Template] = browsers + music + calls + work + code + creative

    // MARK: Browsers

    private static let browserButtons: [ButtonAction] = [.back, .forward, .reload, .newTab, .closeTab]
    private static let browserBlurb = "Slide the left edge through your tabs and the right edge to scroll."

    private static let browsers: [Template] = [
        ("com.apple.Safari", "Safari"),
        ("com.google.Chrome", "Google Chrome"),
        ("company.thebrowser.Browser", "Arc"),
        ("org.mozilla.firefox", "Firefox"),
        ("com.microsoft.edgemac", "Microsoft Edge"),
        ("com.brave.Browser", "Brave"),
    ].map { id, name in
        Template(bundleID: id, name: name, category: "Browsers", blurb: browserBlurb,
                 left: .tabs, right: .scroll, buttons: browserButtons)
    }

    // MARK: Music

    private static let music: [Template] = [
        ("com.apple.Music", "Music"),
        ("com.spotify.client", "Spotify"),
    ].map { id, name in
        Template(bundleID: id, name: name, category: "Music",
                 blurb: "Song controls along the top, brightness and volume on the edges.",
                 left: .brightness, right: .volume,
                 buttons: [.previousTrack, .playPause, .nextTrack, .mute])
    }

    // MARK: Calls

    private static let calls: [Template] = [
        Template(bundleID: "us.zoom.xos", name: "Zoom", category: "Calls",
                 blurb: "Microphone, camera, screen sharing and raise hand, without finding the buttons.",
                 left: .brightness, right: .volume,
                 buttons: [key("Microphone", 0, "⇧⌘"), key("Camera", 9, "⇧⌘"),
                           key("Share Screen", 1, "⇧⌘"), key("Raise Hand", 16, "⌥")]),
        Template(bundleID: "com.microsoft.teams2", name: "Microsoft Teams", category: "Calls",
                 blurb: "Microphone, camera, screen sharing and raise hand, without finding the buttons.",
                 left: .brightness, right: .volume,
                 buttons: [key("Microphone", 46, "⇧⌘"), key("Camera", 31, "⇧⌘"),
                           key("Share Screen", 14, "⇧⌘"), key("Raise Hand", 40, "⇧⌘")]),
    ]

    // MARK: Work

    private static let work: [Template] = [
        Template(bundleID: "com.apple.finder", name: "Finder", category: "Work",
                 blurb: "Back and forward, a new folder, Quick Look and Get Info.",
                 left: .brightness, right: .volume,
                 buttons: [.back, .forward, key("New Folder", 45, "⇧⌘"), key("Quick Look", 49),
                           key("Get Info", 34, "⌘")]),
        Template(bundleID: "com.apple.mail", name: "Mail", category: "Work",
                 blurb: "Write, reply, archive and delete. The right edge scrolls.",
                 left: .brightness, right: .scroll,
                 buttons: [key("New Message", 45, "⌘"), key("Reply", 15, "⌘"), key("Reply All", 15, "⇧⌘"),
                           key("Archive", 0, "⌃⌘"), key("Delete", 51, "⌘")]),
        Template(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", category: "Work",
                 blurb: "Jump to a conversation, see what's unread, open threads. The right edge scrolls.",
                 left: .brightness, right: .scroll,
                 buttons: [key("Jump To", 40, "⌘"), key("Unreads", 0, "⇧⌘"), key("Threads", 17, "⇧⌘"),
                           .back, .forward]),
        Template(bundleID: "notion.id", name: "Notion", category: "Work",
                 blurb: "New page, search, back and forward, and the sidebar.",
                 left: .undo, right: .scroll,
                 buttons: [key("New Page", 45, "⌘"), key("Search", 35, "⌘"), .back, .forward,
                           key("Sidebar", 42, "⌘")]),
        Template(bundleID: "com.apple.Notes", name: "Notes", category: "Work",
                 blurb: "New note, checklist and table. Slide the left edge to undo.",
                 left: .undo, right: .scroll,
                 buttons: [key("New Note", 45, "⌘"), key("Checklist", 37, "⇧⌘"), key("Table", 17, "⌥⌘")]),
        Template(bundleID: "com.apple.iWork.Keynote", name: "Keynote", category: "Work",
                 blurb: "Play the show and step through slides. Zoom and undo on the edges.",
                 left: .zoom, right: .undo,
                 buttons: [key("Play", 35, "⌥⌘"), key("Previous Slide", 123), key("Next Slide", 124),
                           key("New Slide", 45, "⇧⌘")]),
        Template(bundleID: "com.apple.Preview", name: "Preview", category: "Work",
                 blurb: "Rotate, mark up and copy. Zoom and scroll on the edges.",
                 left: .zoom, right: .scroll,
                 buttons: [key("Rotate Left", 37, "⌘"), key("Rotate Right", 15, "⌘"),
                           key("Markup", 0, "⇧⌘"), .copy]),
    ]

    // MARK: Code

    private static let editorButtons: [ButtonAction] = [
        key("Commands", 35, "⇧⌘"), key("Go to File", 35, "⌘"), key("Sidebar", 11, "⌘"),
        key("Terminal", 50, "⌃"), key("Save", 1, "⌘"),
    ]
    private static let editorBlurb = "Command palette, files, sidebar and terminal. Slide the left edge to undo."

    private static let code: [Template] = [
        Template(bundleID: "com.microsoft.VSCode", name: "Visual Studio Code", category: "Code",
                 blurb: editorBlurb, left: .undo, right: .scroll, buttons: editorButtons),
        Template(bundleID: "com.todesktop.230313mzl4w4u92", name: "Cursor", category: "Code",
                 blurb: editorBlurb, left: .undo, right: .scroll, buttons: editorButtons),
        Template(bundleID: "com.apple.dt.Xcode", name: "Xcode", category: "Code",
                 blurb: "Build, run and stop, plus the navigator and debug area.",
                 left: .undo, right: .scroll,
                 buttons: [key("Run", 15, "⌘"), key("Stop", 47, "⌘"), key("Build", 11, "⌘"),
                           key("Navigator", 29, "⌘"), key("Debug Area", 16, "⇧⌘")]),
        Template(bundleID: "com.apple.Terminal", name: "Terminal", category: "Code",
                 blurb: "Tabs on the left edge, scroll on the right, and a button to clear the screen.",
                 left: .tabs, right: .scroll,
                 buttons: [.newTab, .previousTab, .nextTab, key("Clear", 40, "⌘"), .closeTab]),
    ]

    // MARK: Creative

    private static let creative: [Template] = [
        Template(bundleID: "com.figma.Desktop", name: "Figma", category: "Creative",
                 blurb: "Your most used tools along the top. Zoom and undo on the edges.",
                 left: .zoom, right: .undo,
                 buttons: [key("Move", 9), key("Frame", 3), key("Text", 17), key("Comment", 8),
                           key("Zoom to Fit", 18, "⇧")]),
        Template(bundleID: "com.apple.Photos", name: "Photos", category: "Creative",
                 blurb: "Favorite, rotate, edit and info. Zoom and scroll on the edges.",
                 left: .zoom, right: .scroll,
                 buttons: [key("Favorite", 47), key("Rotate", 15, "⌘"), key("Edit", 36),
                           key("Info", 34, "⌘")]),
    ]

    /// A keyboard-shortcut button. `modifiers` is written like "⇧⌘".
    private static func key(_ title: String, _ code: UInt16, _ modifiers: String = "") -> ButtonAction {
        .shortcut(KeyCombo(keyCode: code,
                           command: modifiers.contains("⌘"),
                           option: modifiers.contains("⌥"),
                           control: modifiers.contains("⌃"),
                           shift: modifiers.contains("⇧")),
                  title: title, symbol: icons[title])
    }

    /// The picture on each shortcut button, by its name.
    private static let icons: [String: String] = [
        "Microphone": "mic.fill", "Camera": "video.fill", "Share Screen": "rectangle.on.rectangle",
        "Raise Hand": "hand.raised.fill",
        "New Folder": "folder.badge.plus", "Quick Look": "eye", "Get Info": "info.circle",
        "New Message": "square.and.pencil", "Reply": "arrowshape.turn.up.left",
        "Reply All": "arrowshape.turn.up.left.2", "Archive": "archivebox", "Delete": "trash",
        "Jump To": "magnifyingglass", "Unreads": "tray.full", "Threads": "bubble.left.and.bubble.right",
        "New Page": "doc.badge.plus", "Search": "magnifyingglass", "Sidebar": "sidebar.left",
        "New Note": "square.and.pencil", "Checklist": "checklist", "Table": "tablecells",
        "Play": "play.fill", "Previous Slide": "chevron.left", "Next Slide": "chevron.right",
        "New Slide": "plus.rectangle",
        "Rotate Left": "rotate.left", "Rotate Right": "rotate.right", "Markup": "pencil.tip.crop.circle",
        "Commands": "command", "Go to File": "doc.text.magnifyingglass", "Terminal": "terminal",
        "Save": "square.and.arrow.down",
        "Run": "play.fill", "Stop": "stop.fill", "Build": "hammer.fill", "Navigator": "sidebar.left",
        "Debug Area": "rectangle.bottomthird.inset.filled", "Clear": "eraser",
        "Move": "cursorarrow", "Frame": "number", "Text": "textformat", "Comment": "bubble.left",
        "Zoom to Fit": "arrow.up.left.and.down.right.magnifyingglass",
        "Favorite": "heart", "Rotate": "rotate.right", "Edit": "slider.horizontal.3", "Info": "info.circle",
    ]

    /// Pictures you can pick for a keyboard-shortcut button in Settings.
    static let pickableSymbols: [String] = [
        "command", "star.fill", "heart.fill", "bolt.fill", "flag.fill", "bookmark.fill",
        "magnifyingglass", "square.and.pencil", "trash", "archivebox", "folder", "doc",
        "doc.on.doc", "square.and.arrow.down", "square.and.arrow.up", "paperplane.fill", "envelope",
        "bubble.left", "mic.fill", "video.fill", "hand.raised.fill", "phone.fill",
        "play.fill", "pause.fill", "stop.fill", "record.circle", "camera.fill", "photo",
        "pencil", "eraser", "scissors", "textformat", "list.bullet", "checklist", "tablecells",
        "sidebar.left", "terminal", "hammer.fill", "wrench.and.screwdriver", "gearshape",
        "eye", "info.circle", "questionmark.circle", "plus", "minus", "xmark",
        "chevron.left", "chevron.right", "arrow.clockwise", "rotate.right", "house.fill", "globe",
        "lightbulb.fill", "moon.fill", "sun.max.fill", "music.note", "gamecontroller.fill", "sparkles",
    ]
}
