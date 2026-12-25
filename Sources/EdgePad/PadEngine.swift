import AppKit
import Combine
import CMultitouch

enum Zone { case left, right, top, middle }

/// What the on-screen indicator shows.
final class PadState: ObservableObject {
    @Published var active = false
    @Published var layout = Layout.everything
    @Published var zone: Zone?
    @Published var hoveredButton: Int?
    @Published var pressedButton: Int?
    @Published var leftValue: Float = 0.5
    @Published var rightValue: Float = 0.5
    /// False when this Mac can't control what the slider is set to (brightness on a desktop Mac, say).
    @Published var leftAvailable = true
    @Published var rightAvailable = true
    /// Counts steps made by a step slider (scroll, zoom, tabs, undo), so the picture can react.
    @Published var stepsUp = 0
    @Published var stepsDown = 0
    /// The shape being drawn in the middle, in trackpad coordinates (0...1, y = 1 at the top).
    @Published var stroke: [CGPoint] = []
    /// What the last drawn shape did, shown for a moment after you lift your finger.
    @Published var shapeResult: (title: String, symbol: String)?
    /// Goes up each time a drawing isn't recognized, so the picture can shake.
    @Published var shapeMisses = 0
}

/// Turns raw trackpad touches into slider and button actions while the hold key is down.
/// Everything here runs on the main thread.
final class PadEngine {
    let state = PadState()
    let store = LayoutStore()

    // Layout of the trackpad, in 0...1 coordinates (y = 0 is the edge nearest you).
    static let edgeWidth: Float = 0.18
    static let topHeight: Float = 0.24
    static let tickSteps: Float = 16

    private struct Gesture {
        let zone: Zone
        let cursorAtStart: CGPoint
        var lastY: Float
        /// Finger travel not yet turned into a step, for step sliders.
        var carry: Float = 0
        /// Scroll distance not yet sent, in pixels.
        var scrollCarry: Float = 0
        /// Read once per touch: is "Natural scrolling" on?
        let natural = SystemControls.naturalScrolling
        /// The path drawn in the middle, and how far the finger has travelled.
        var points: [CGPoint] = []
        var drawn: Float = 0
    }

    /// Below this much finger travel a touch in the middle is a tap, not a drawing.
    private static let drawThreshold: Float = 0.04

    private var gesture: Gesture?
    private var multiFinger = false
    private var framesSinceCheck = 0
    private var keyCheckTimer: Timer?
    private var lastEdgeGestureEnd = Date.distantPast

    var onActiveChanged: ((Bool) -> Void)?
    private var storeWatch: AnyCancellable?

    var layout: Layout { state.layout }

    init() {
        state.layout = store.layout(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.useLayout(for: app?.bundleIdentifier)
        }
        // Edits in Settings show up on the pad right away.
        storeWatch = store.$settings.receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.useLayout(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        }
    }

    private func tick() {
        if store.general.haptics { SystemControls.tick() }
    }

    // MARK: Layout for the app in front

    private func useLayout(for bundleID: String?) {
        let next = store.layout(for: bundleID)
        guard next != state.layout else { return }
        endGesture(trigger: false)
        state.layout = next
        readSliderValues()
    }

    private func readSliderValues() {
        if let left = layout.left, !left.isStepper {
            let value = left.read()
            state.leftAvailable = value != nil
            if let value { state.leftValue = value }
        } else {
            state.leftAvailable = true
        }
        if let right = layout.right, !right.isStepper {
            let value = right.read()
            state.rightAvailable = value != nil
            if let value { state.rightValue = value }
        } else {
            state.rightAvailable = true
        }
    }

    // MARK: Hold key

    func setActive(_ on: Bool) {
        guard on != state.active else { return }
        state.active = on
        if on {
            useLayout(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            readSliderValues()
        } else {
            // Letting go of the key while a finger is on a top button presses it, as if the finger lifted.
            endGesture(trigger: gesture?.zone == .top)
            multiFinger = false
        }
        keyCheckTimer?.invalidate()
        keyCheckTimer = on ? Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.recheckHoldKey()
        } : nil
        onActiveChanged?(on)
    }

    /// Turns the pad off if the hold key isn't actually down (a key-up the event tap missed).
    func recheckHoldKey() {
        guard state.active else { return }
        // After Glyde scrolls or presses keys itself, the held-keys record is muddled by those events
        // until a real modifier key changes. A real key release arrives as its own event anyway.
        if SystemControls.heldKeysMuddled { return }
        // Ask the keyboard itself, not the session: the session's modifier flags change whenever
        // Glyde sends its own events (a scroll or ⌃⇥ carries no ⌘), which used to switch the pad
        // off a moment into scrolling or switching tabs.
        let key = store.general.holdKey
        let held = CGEventSource.keyState(.hidSystemState, key: CGKeyCode(key.keyCode))
            || key.isDown(in: CGEventSource.flagsState(.hidSystemState))
        if !held {
            NSLog("Glyde: pad off (safety check: hold key not down)")
            setActive(false)
        }
    }

    // MARK: Questions from the event tap

    /// The pointer stays still while a finger works a slider or the button row.
    var blocksPointer: Bool {
        guard let g = gesture else { return false }
        return g.zone != .middle || layout.drawsShapes
    }

    /// Clicks are swallowed when they come from a slider or button touch.
    var blocksClicks: Bool {
        guard state.active else { return false }
        if let g = gesture {
            if g.zone != .middle { return true }
            // A click while drawing would be an accident; a click after a tap is a click.
            if layout.drawsShapes, g.drawn > Self.drawThreshold { return true }
        }
        return Date().timeIntervalSince(lastEdgeGestureEnd) < 0.35
    }

    // MARK: Touches

    func handle(_ touches: [EPTouch]) {
        let down = touches.filter { $0.state == 3 || $0.state == 4 }

        guard state.active else { return }
        // Cheap safety net, a few times a second: is the key still really held?
        framesSinceCheck += 1
        if framesSinceCheck >= 20 {
            framesSinceCheck = 0
            recheckHoldKey()
            guard state.active else { return }
        }

        if down.isEmpty {
            endGesture(trigger: true)
            multiFinger = false
            return
        }
        if down.count > 1 || multiFinger {
            // Two or more fingers belong to macOS (scroll, pinch, swipe).
            multiFinger = true
            endGesture(trigger: false)
            return
        }

        let t = down[0]
        if gesture == nil {
            let zone = zone(x: t.x, y: t.y)
            gesture = Gesture(zone: zone, cursorAtStart: currentCursor(), lastY: t.y)
            if !state.stroke.isEmpty || state.shapeResult != nil {
                clearStroke?.cancel()
                state.stroke = []
                state.shapeResult = nil
            }
            state.zone = zone
        }
        guard var g = gesture else { return }

        switch g.zone {
        case .left:
            if let action = layout.left {
                if action.isStepper {
                    stepSlide(action, dy: t.y - g.lastY, gesture: &g)
                } else {
                    state.leftValue = slide(state.leftValue, by: t.y - g.lastY)
                    action.write(state.leftValue)
                }
            }
        case .right:
            if let action = layout.right {
                if action.isStepper {
                    stepSlide(action, dy: t.y - g.lastY, gesture: &g)
                } else {
                    state.rightValue = slide(state.rightValue, by: t.y - g.lastY)
                    action.write(state.rightValue)
                }
            }
        case .top:
            let index = buttonIndex(x: t.x)
            if index != state.hoveredButton {
                state.hoveredButton = index
                tick()
            }
        case .middle:
            if layout.drawsShapes {
                let point = CGPoint(x: CGFloat(t.x), y: CGFloat(t.y))
                if let last = g.points.last {
                    g.drawn += Float(hypot(point.x - last.x, point.y - last.y))
                }
                if g.points.count < 800 { g.points.append(point) }
                if g.drawn > Self.drawThreshold { state.stroke = g.points }
            }
        }
        g.lastY = t.y
        gesture = g
    }

    private func slide(_ value: Float, by dy: Float) -> Float {
        let new = min(max(value + dy * store.general.sliderSpeed, 0), 1)
        if Int(new * Self.tickSteps) != Int(value * Self.tickSteps) { tick() }
        return new
    }

    /// Scroll, zoom, tabs and undo: one action for every bit of finger travel.
    private func stepSlide(_ action: SliderAction, dy: Float, gesture g: inout Gesture) {
        let moved = dy * store.general.sliderSpeed
        if action == .scroll {
            // Natural scrolling: the page follows the finger.
            g.scrollCarry += moved * 2600 * (g.natural ? -1 : 1)
            let pixels = Int32(g.scrollCarry)
            if pixels != 0 {
                SystemControls.scroll(pixels: pixels)
                g.scrollCarry -= Float(pixels)
            }
        }
        g.carry += moved
        while abs(g.carry) >= action.stepSize {
            let up = g.carry > 0
            g.carry -= up ? action.stepSize : -action.stepSize
            if action != .scroll { action.step(up: up) }
            if up { state.stepsUp += 1 } else { state.stepsDown += 1 }
            tick()
        }
    }

    private func endGesture(trigger: Bool) {
        guard let g = gesture else { return }
        gesture = nil
        let drew = g.zone == .middle && layout.drawsShapes && g.drawn > Self.drawThreshold
        if g.zone != .middle || drew {
            lastEdgeGestureEnd = Date()
            // Put the pointer back where it was, in case a little movement slipped through.
            CGWarpMouseCursorPosition(g.cursorAtStart)
        }
        if drew { finishDrawing(g.points, trigger: trigger) }
        if trigger, g.zone == .top, let i = state.hoveredButton, layout.buttons.indices.contains(i) {
            layout.buttons[i].perform()
            tick()
            state.pressedButton = i
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [state] in
                if state.pressedButton == i { state.pressedButton = nil }
            }
        }
        state.zone = nil
        state.hoveredButton = nil
    }

    private var clearStroke: DispatchWorkItem?

    private func finishDrawing(_ points: [CGPoint], trigger: Bool) {
        if trigger {
            let kinds = Set(layout.shapes.keys)
            if let kind = ShapeRecognizer.recognize(points, among: kinds), let action = layout.shapes[kind] {
                action.perform()
                tick()
                state.shapeResult = (kind.title + " → " + action.title, action.symbol)
            } else {
                state.shapeMisses += 1
                state.shapeResult = ("Not one of your shapes", "questionmark")
            }
        }
        // Let the stroke and the result linger a moment, then clear them.
        clearStroke?.cancel()
        let work = DispatchWorkItem { [state] in
            state.stroke = []
            state.shapeResult = nil
        }
        clearStroke = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: work)
    }

    /// Which part of the pad a touch starts in. A part that is turned off counts as the middle,
    /// so it behaves like a normal trackpad.
    private func zone(x: Float, y: Float) -> Zone {
        if x < Self.edgeWidth { return layout.left == nil ? .middle : .left }
        if x > 1 - Self.edgeWidth { return layout.right == nil ? .middle : .right }
        if y > 1 - Self.topHeight { return layout.buttons.isEmpty ? .middle : .top }
        return .middle
    }

    private func buttonIndex(x: Float) -> Int {
        let count = max(layout.buttons.count, 1)
        let inner = (x - Self.edgeWidth) / (1 - 2 * Self.edgeWidth)
        return min(max(Int(inner * Float(count)), 0), count - 1)
    }

    private func currentCursor() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }
}
