import AppKit
import SwiftUI
import ServiceManagement

/// The window shown the first time the app opens: what it does, the one permission, a quick try.
final class WelcomeWindow {
    private var window: NSWindow?
    private let engine: PadEngine
    private let openSettings: () -> Void

    static let doneKey = "welcomeDone"
    static var isDone: Bool {
        get { UserDefaults.standard.bool(forKey: doneKey) }
        set { UserDefaults.standard.set(newValue, forKey: doneKey) }
    }

    init(engine: PadEngine, openSettings: @escaping () -> Void) {
        self.engine = engine
        self.openSettings = openSettings
    }

    private var closeObserver: NSObjectProtocol?

    func show() {
        // A fresh view each time, so the guide always starts at the beginning.
        let view = WelcomeView(state: engine.state, store: engine.store) { [weak self] openSettings in
            self?.window?.close()
            if openSettings { self?.openSettings() }
        }
        if let window {
            window.contentViewController = NSHostingController(rootView: view)
        } else {
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Welcome to \(Brand.name)"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
            // Closing the window any way at all counts as having seen it: don't show it at every launch.
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
                WelcomeWindow.isDone = true
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct WelcomeView: View {
    @ObservedObject var state: PadState
    @ObservedObject var store: LayoutStore
    let finish: (_ openSettings: Bool) -> Void

    @State private var page = 0
    @State private var allowed = AXIsProcessTrusted()
    @State private var triedIt = false
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var holdKey: String { store.general.holdKey.title }

    private var pictureWhere: String {
        switch store.general.indicator {
        case .bottom: return "A glass picture of the pad appears at the bottom of your screen."
        case .pointer: return "A glass picture of the pad appears next to the pointer."
        case .hidden: return "(The picture of the pad is turned off in Settings, so watch this page.)"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: intro
                case 1: permission
                case 2: tryIt
                default: done
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 44)
            .padding(.top, 34)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))

            HStack {
                HStack(spacing: 7) {
                    ForEach(0..<4) { i in
                        Circle().fill(i == page ? Color.primary : Color.primary.opacity(0.2))
                            .frame(width: 7, height: 7)
                    }
                }
                Spacer()
                if page > 0 && page < 3 {
                    Button("Back") { go(page - 1) }
                }
                primaryButton
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 22)
        }
        .frame(width: 560, height: 500)
        .onReceive(recheck) { _ in allowed = AXIsProcessTrusted() }
        .onChange(of: state.active) { _, on in
            if on, page == 2 { withAnimation(.spring) { triedIt = true } }
        }
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch page {
        case 1:
            Button(allowed ? "Continue" : "Skip for Now") { go(2) }
                .keyboardShortcut(.defaultAction)
        case 2:
            Button(triedIt ? "Continue" : "Skip") { go(3) }
                .keyboardShortcut(.defaultAction)
        case 3:
            Button("Start Using \(Brand.name)") { finish(false) }
                .keyboardShortcut(.defaultAction)
        default:
            Button("Continue") { go(page + 1) }
                .keyboardShortcut(.defaultAction)
        }
    }

    private func go(_ next: Int) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) { page = next }
    }

    // MARK: Pages

    private var intro: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 104, height: 104)
            Text("Welcome to \(Brand.name)").font(.system(size: 28, weight: .bold))
            Text("Hold \(holdKey) and your trackpad becomes a control pad. Slide the edges for volume and brightness, tap along the top for music. Let go, and it's a normal trackpad again.")
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            MiniPad(left: store.everything.left, right: store.everything.right, buttons: store.everything.buttons)
                .frame(width: 300)
                .padding(.top, 6)
        }
    }

    private var permission: some View {
        VStack(spacing: 18) {
            StepIcon(symbol: "hand.raised.fill", done: allowed)
            Text("One permission").font(.system(size: 26, weight: .bold))
            Text("\(Brand.name) needs Accessibility permission to keep the pointer still while you use the edges, and to press keys for your buttons. Nothing you do is recorded or sent anywhere.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if allowed {
                Label("Allowed. You're all set.", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                    .padding(.top, 6)
            } else {
                Button {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                    _ = AXIsProcessTrustedWithOptions(options)
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                } label: {
                    Text("Open System Settings").padding(.horizontal, 8)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .padding(.top, 6)
                Text("Turn on \(Brand.name) in the list, then come back here. If it's already on (after an update), select it, remove it with −, and add it again.")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var tryIt: some View {
        VStack(spacing: 18) {
            StepIcon(symbol: "command", done: triedIt)
            Text(triedIt ? "That's it" : "Try it now").font(.system(size: 26, weight: .bold))
            Text(triedIt
                 ? "While the key is down, slide a finger up the right edge of your trackpad to change the volume. Let go of the key when you're done."
                 : "Hold \(holdKey). \(pictureWhere)")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !allowed {
                Label("This needs the permission from the last step.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var done: some View {
        VStack(spacing: 18) {
            StepIcon(symbol: "sparkles", done: true)
            Text("You're ready").font(.system(size: 26, weight: .bold))
            Text("\(Brand.name) lives in the menu bar. Open Settings to change what each part of the pad does, add layouts for your apps, or draw shapes.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Open \(Brand.name) when you log in", isOn: Binding(get: { openAtLogin }, set: { on in
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {}
                openAtLogin = SMAppService.mainApp.status == .enabled
            }))
            .toggleStyle(.switch)
            .padding(.top, 4)
            Button("Open Settings") { finish(true) }
                .buttonStyle(.link)
        }
    }
}

/// A big round symbol at the top of a page; turns into a green tick when the step is done.
private struct StepIcon: View {
    let symbol: String
    let done: Bool

    var body: some View {
        Image(systemName: done ? "checkmark" : symbol)
            .font(.system(size: 34, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 84, height: 84)
            .background(Circle().fill(done ? AnyShapeStyle(Color.green.gradient) : AnyShapeStyle(Color.accentColor.gradient)))
            .contentTransition(.symbolEffect(.replace))
            .animation(.spring, value: done)
    }
}
