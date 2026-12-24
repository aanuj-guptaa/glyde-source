import AppKit

/// The menu bar picture: a small trackpad with two slider bars. A template image,
/// so macOS colours it for light and dark menu bars.
enum MenuBarIcon {
    static func make() -> NSImage {
        let size = NSSize(width: 22, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let pad = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 2.25, width: 18.5, height: 11.5), xRadius: 3, yRadius: 3)
            pad.lineWidth = 1.5
            pad.stroke()
            // Left slider lower, right slider higher, like the app icon.
            NSBezierPath(roundedRect: NSRect(x: 4.5, y: 4.75, width: 2.2, height: 4), xRadius: 1.1, yRadius: 1.1).fill()
            NSBezierPath(roundedRect: NSRect(x: 15.3, y: 4.75, width: 2.2, height: 6.5), xRadius: 1.1, yRadius: 1.1).fill()
            // Three dots for the button row.
            for x in [8.6, 11.0, 13.4] {
                NSBezierPath(ovalIn: NSRect(x: x - 0.9, y: 9.6, width: 1.8, height: 1.8)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = Brand.name
        return image
    }
}
