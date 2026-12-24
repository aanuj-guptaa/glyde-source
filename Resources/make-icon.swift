// Draws the app icon and writes Resources/AppIcon.icns. Run: swift Resources/make-icon.swift
import SwiftUI
import AppKit

struct Icon: View {
    var body: some View {
        ZStack {
            // macOS icon grid: an 824-point rounded square in a 1024 canvas, with a soft shadow.
            RoundedRectangle(cornerRadius: 186, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.13, green: 0.17, blue: 0.40),
                                              Color(red: 0.04, green: 0.06, blue: 0.16)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    ZStack {
                        RadialGradient(colors: [Color(red: 0.35, green: 0.47, blue: 1).opacity(0.75), .clear],
                                       center: UnitPoint(x: 0.82, y: 0.18), startRadius: 0, endRadius: 520)
                        RadialGradient(colors: [Color(red: 1, green: 0.47, blue: 0.35).opacity(0.45), .clear],
                                       center: UnitPoint(x: 0.12, y: 1.0), startRadius: 0, endRadius: 460)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 186, style: .continuous)))
                .overlay(RoundedRectangle(cornerRadius: 186, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.05)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 4))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 24, y: 14)

            // The glass trackpad.
            ZStack {
                RoundedRectangle(cornerRadius: 64, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.10)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 64, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.18)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 5))
                HStack(spacing: 26) {
                    pill(level: 0.62)
                    VStack(spacing: 22) {
                        HStack(spacing: 30) {
                            ForEach(0..<3, id: \.self) { _ in
                                Circle().fill(.white.opacity(0.85)).frame(width: 40, height: 40)
                            }
                        }
                        .frame(height: 70)
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .fill(.white.opacity(0.08))
                    }
                    pill(level: 0.82, glow: true)
                }
                .padding(34)
            }
            .frame(width: 660, height: 440)
            .offset(y: 10)
        }
        .frame(width: 1024, height: 1024)
    }

    private func pill(level: CGFloat, glow: Bool = false) -> some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                Capsule().fill(.white.opacity(0.16))
                Capsule()
                    .fill(LinearGradient(colors: glow ? [Color(red: 1, green: 0.62, blue: 0.48), Color(red: 1, green: 0.42, blue: 0.29)]
                                                      : [.white, .white.opacity(0.85)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(height: g.size.height * level)
                    .shadow(color: glow ? Color(red: 1, green: 0.42, blue: 0.29).opacity(0.9) : .clear, radius: 22)
            }
        }
        .frame(width: 70)
    }
}

@MainActor func render(_ size: Int) -> Data {
    let renderer = ImageRenderer(content: Icon())
    renderer.scale = CGFloat(size) / 1024
    let image = renderer.nsImage!
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
let iconset = dir.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
MainActor.assumeIsolated {
    for base in [16, 32, 128, 256, 512] {
        try! render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
        try! render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
    }
    try! render(1024).write(to: dir.appendingPathComponent("AppIcon-1024.png"))
}
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", dir.appendingPathComponent("AppIcon.icns").path]
try! task.run(); task.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
print(task.terminationStatus == 0 ? "Wrote AppIcon.icns" : "iconutil failed")
