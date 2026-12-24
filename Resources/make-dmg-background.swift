// Draws the background of the download window (an arrow from Glyde to Applications).
// Run: swift Resources/make-dmg-background.swift   → writes Resources/dmg-background.tiff
// The window is 600 × 380 points; release.sh puts the icons at x 160 and 440, y 180.
import SwiftUI
import AppKit

struct Background: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.97, green: 0.97, blue: 0.99),
                                    Color(red: 0.92, green: 0.93, blue: 0.97)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(red: 0.35, green: 0.47, blue: 1).opacity(0.10), .clear],
                           center: UnitPoint(x: 0.85, y: 0.1), startRadius: 0, endRadius: 320)
            RadialGradient(colors: [Color(red: 1, green: 0.47, blue: 0.35).opacity(0.08), .clear],
                           center: UnitPoint(x: 0.1, y: 1.0), startRadius: 0, endRadius: 300)

            // The arrow between the two icons.
            Arrow()
                .stroke(Color(red: 0.36, green: 0.40, blue: 0.55).opacity(0.55),
                        style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round, dash: [0.1, 9]))
                .frame(width: 120, height: 24)
                .position(x: 300, y: 172)
            ArrowHead()
                .stroke(Color(red: 0.36, green: 0.40, blue: 0.55).opacity(0.55),
                        style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                .frame(width: 14, height: 24)
                .position(x: 357, y: 172)

            Text("Drag Glyde into Applications")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(red: 0.36, green: 0.40, blue: 0.55))
                .position(x: 300, y: 318)
        }
        .frame(width: 600, height: 380)
    }
}

struct Arrow: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX - 6, y: r.midY))
        return p
    }
}

struct ArrowHead: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        return p
    }
}

@MainActor func png(scale: CGFloat, to url: URL) {
    let renderer = ImageRenderer(content: Background())
    renderer.scale = scale
    guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff), let data = rep.representation(using: .png, properties: [:])
    else { fatalError("couldn't draw the background") }
    try! data.write(to: url)
}

let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let tmp = FileManager.default.temporaryDirectory
let one = tmp.appendingPathComponent("dmg-bg.png"), two = tmp.appendingPathComponent("dmg-bg@2x.png")
MainActor.assumeIsolated {
    png(scale: 1, to: one)
    png(scale: 2, to: two)
}
// One file with both sizes, so the window looks sharp on Retina screens.
let out = dir.appendingPathComponent("dmg-background.tiff").path
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
task.arguments = ["-cathidpicheck", one.path, two.path, "-out", out]
try task.run(); task.waitUntilExit()
print("Wrote \(out)")
