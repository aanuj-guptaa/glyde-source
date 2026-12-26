import AppKit
import SwiftUI
import UserNotifications

/// Tells people when a new version is out, and installs it for them.
///
/// It asks GitHub for the latest release of the repository in Info.plist (GlydeUpdatesRepo, set
/// from config.sh). A newer version shows a notification; clicking it opens a window with the
/// release notes and an Update button, which downloads Glyde.dmg, swaps the app and reopens it.
/// That one request to GitHub is the only time Glyde goes online, and it can be turned off.
final class Updater: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Updater()

    struct Release {
        let version: String
        let notes: String
        let download: URL
        let page: URL
    }

    private let repo: String
    private var timer: Timer?
    private var window: NSWindow?
    private(set) var latest: Release?

    var isAvailable: Bool { !repo.isEmpty }

    var checksAutomatically: Bool {
        get { UserDefaults.standard.object(forKey: "checksForUpdates") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "checksForUpdates")
            scheduleChecks()
        }
    }

    private override init() {
        repo = (Bundle.main.object(forInfoDictionaryKey: "GlydeUpdatesRepo") as? String) ?? ""
        super.init()
    }

    /// Called once at launch.
    func start() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().delegate = self
        scheduleChecks()
    }

    private func scheduleChecks() {
        timer?.invalidate()
        timer = nil
        guard isAvailable, checksAutomatically else { return }
        // A little after launch, then every 6 hours.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.checksAutomatically else { return }
            self.check(userAsked: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.check(userAsked: false)
        }
    }

    /// "Check for Updates…" in the menu and in Settings.
    func checkNow() {
        check(userAsked: true)
    }

    // MARK: Asking GitHub

    private func check(userAsked: Bool) {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Glyde/\(Brand.version)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            let release = data.flatMap(Self.parse)
            DispatchQueue.main.async {
                self?.finishCheck(release, failed: release == nil, error: error, userAsked: userAsked)
            }
        }.resume()
    }

    private static func parse(_ data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = json["assets"] as? [[String: Any]],
              let dmg = assets.first(where: { ($0["name"] as? String)?.hasSuffix(".dmg") == true }),
              let download = (dmg["browser_download_url"] as? String).flatMap(URL.init(string:))
        else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return Release(version: version, notes: (json["body"] as? String) ?? "", download: download, page: page)
    }

    private func finishCheck(_ release: Release?, failed: Bool, error: Error?, userAsked: Bool) {
        guard let release else {
            if userAsked {
                alert("Couldn't check for updates",
                      "Check your internet connection and try again." + (error.map { "\n\n\($0.localizedDescription)" } ?? ""))
            }
            return
        }
        guard Self.isNewer(release.version, than: Brand.version) else {
            if userAsked { alert("You're up to date", "\(Brand.name) \(Brand.version) is the newest version.") }
            return
        }
        latest = release
        if userAsked {
            showWindow(for: release)
            if CommandLine.arguments.contains("--install-now") { install(release) }   // for testing
        } else if UserDefaults.standard.string(forKey: "notifiedVersion") != release.version {
            UserDefaults.standard.set(release.version, forKey: "notifiedVersion")
            notify(about: release)
        }
    }

    /// "0.10.0" is newer than "0.9.1".
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    // MARK: Telling people

    private func notify(about release: Release) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                guard granted else {
                    // Notifications are off for Glyde: show the window instead, once per version.
                    self.showWindow(for: release)
                    return
                }
                let content = UNMutableNotificationContent()
                content.title = "\(Brand.name) \(release.version) is available"
                content.body = Self.summary(of: release.notes)
                content.sound = .default
                center.add(UNNotificationRequest(identifier: "update-\(release.version)", content: content, trigger: nil))
            }
        }
    }

    /// The first few lines of the release notes, as plain text.
    static func summary(of notes: String) -> String {
        let lines = plainLines(notes).prefix(3).joined(separator: " ")
        let text = lines.isEmpty ? "Click to see what's new." : lines
        return text.count > 180 ? String(text.prefix(177)) + "…" : text
    }

    /// Release notes without Markdown code blocks, headings marks or bullets.
    static func plainLines(_ notes: String) -> [String] {
        var inCode = false
        return notes.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inCode.toggle(); return nil }
            if inCode || line.isEmpty { return nil }
            var text = line
            while text.hasPrefix("#") { text.removeFirst() }
            if text.hasPrefix("- ") || text.hasPrefix("* ") { text = "• " + text.dropFirst(2) }
            return text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        DispatchQueue.main.async { [weak self] in
            if let self, let release = self.latest { self.showWindow(for: release) }
            done()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    // MARK: The update window

    func showWindow(for release: Release) {
        window?.close()
        let view = UpdateView(release: release,
                              onUpdate: { [weak self] in self?.install(release) },
                              onLater: { [weak self] in self?.window?.close() })
        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 460, height: 420),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: view)
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    // MARK: Installing

    private func install(_ release: Release) {
        let app = Bundle.main.bundleURL
        let folder = app.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: folder.path) else {
            NSWorkspace.shared.open(release.page)   // can't replace it here: let them download it
            return
        }
        UpdateProgress.shared.state = .downloading
        URLSession.shared.downloadTask(with: release.download) { [weak self] file, _, error in
            guard let file else {
                DispatchQueue.main.async {
                    UpdateProgress.shared.state = .idle
                    self?.alert("Couldn't download the update", error?.localizedDescription ?? "Try again later.")
                }
                return
            }
            let dmg = FileManager.default.temporaryDirectory.appendingPathComponent("Glyde-\(release.version).dmg")
            try? FileManager.default.removeItem(at: dmg)
            do { try FileManager.default.moveItem(at: file, to: dmg) } catch {
                DispatchQueue.main.async { UpdateProgress.shared.state = .idle }
                return
            }
            DispatchQueue.main.async { self?.swapAndRelaunch(app: app, dmg: dmg) }
        }.resume()
    }

    /// A tiny script waits for Glyde to quit, puts the new copy in its place, and opens it.
    private func swapAndRelaunch(app: URL, dmg: URL) {
        UpdateProgress.shared.state = .installing
        let script = """
        PID="$1"; DMG="$2"; APP="$3"
        while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
        MNT="$(mktemp -d)"
        if hdiutil attach -nobrowse -quiet -mountpoint "$MNT" "$DMG"; then
          NEW="$(ls -d "$MNT"/*.app | head -1)"
          rm -rf "$APP.old"
          if mv "$APP" "$APP.old" && ditto "$NEW" "$APP"; then
            rm -rf "$APP.old"
          else
            rm -rf "$APP"; mv "$APP.old" "$APP"
          fi
          xattr -cr "$APP" 2>/dev/null
          hdiutil detach -quiet "$MNT"
        fi
        rm -f "$DMG"
        open "$APP"
        """
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", script, "glyde-update", String(ProcessInfo.processInfo.processIdentifier), dmg.path, app.path]
        do {
            try task.run()
        } catch {
            UpdateProgress.shared.state = .idle
            alert("Couldn't install the update", error.localizedDescription)
            return
        }
        NSApp.terminate(nil)
    }
}

/// What the Update button is doing, for the window.
final class UpdateProgress: ObservableObject {
    static let shared = UpdateProgress()
    enum State { case idle, downloading, installing }
    @Published var state = State.idle
}

private struct UpdateView: View {
    let release: Updater.Release
    let onUpdate: () -> Void
    let onLater: () -> Void
    @ObservedObject private var progress = UpdateProgress.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(Brand.name) \(release.version) is here").font(.system(size: 19, weight: .semibold))
                    Text("You have \(Brand.version).").foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("What's new").font(.headline)
                    let lines = Updater.plainLines(release.notes)
                    if lines.isEmpty {
                        Text("Fixes and improvements.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text((try? AttributedString(markdown: line)) ?? AttributedString(line))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.5)))
            .padding(.horizontal, 24)

            Text("After updating, switch \(Brand.name) off and on again in System Settings → Privacy & Security → Accessibility.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24).padding(.top, 12)

            HStack {
                Button("Later", action: onLater).keyboardShortcut(.cancelAction)
                Spacer()
                switch progress.state {
                case .idle:
                    Button("Update and Reopen", action: onUpdate)
                        .keyboardShortcut(.defaultAction)
                        .controlSize(.large)
                case .downloading:
                    ProgressView().controlSize(.small)
                    Text("Downloading…").foregroundStyle(.secondary)
                case .installing:
                    ProgressView().controlSize(.small)
                    Text("Installing…").foregroundStyle(.secondary)
                }
            }
            .padding(24)
        }
        .frame(width: 460, height: 420)
    }
}
