import AppKit
import CMultitouch

/// While the Settings shortcut recorder is listening, key presses come here first,
/// before macOS can act on them (so ⇧⌘4 is recorded instead of taking a screenshot).
enum ShortcutCapture {
    /// Gets the key code and modifier flags. Return true to swallow the key.
    static var handler: ((UInt16, CGEventFlags) -> Bool)?
}

/// Reads trackpad touches and watches keyboard and mouse events.
final class Input {
    private let engine: PadEngine
    private var tap: CFMachPort?
    private var swallowKeyUp = false
    /// Mouse-downs that were swallowed; only their matching mouse-ups are swallowed too,
    /// so a click that got through is never left stuck down.
    private var swallowedDowns: Set<CGEventType.RawValue> = []

    init(engine: PadEngine) {
        self.engine = engine
    }

    // MARK: Trackpad

    @discardableResult
    func startTrackpad() -> Int32 {
        let context = Unmanaged.passUnretained(engine).toOpaque()
        return ep_multitouch_start({ context, _, touches, count, _ in
            guard let context, let touches else { return }
            let frame = Array(UnsafeBufferPointer(start: touches, count: Int(count)))
            let engine = Unmanaged<PadEngine>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { engine.handle(frame) }
        }, context)
    }

    // MARK: Event tap (needs Accessibility permission)

    func startEventTap() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp, .mouseMoved, .leftMouseDragged,
                                    .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                let me = Unmanaged<Input>.fromOpaque(refcon!).takeUnretainedValue()
                return me.handle(type: type, event: event)
            },
            userInfo: refcon) else { return false }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            NSLog("Glyde: event tap was paused by macOS (%d)", type.rawValue)
            // A key-up may have been missed while the tap was off.
            engine.recheckHoldKey()
            return Unmanaged.passUnretained(event)

        case .flagsChanged:
            let key = engine.store.general.holdKey
            if event.getIntegerValueField(.eventSourceUserData) != KeyCombo.marker {
                SystemControls.heldKeysMuddled = false   // a real modifier change: the record is right again
            }
            if event.getIntegerValueField(.keyboardEventKeycode) == key.keyCode {
                let down = key.isDown(in: event.flags)
                if !down, engine.state.active {
                    NSLog("Glyde: pad off (key released; flags 0x%llx, from Glyde: %d)", event.flags.rawValue,
                          event.getIntegerValueField(.eventSourceUserData) == KeyCombo.marker ? 1 : 0)
                }
                engine.setActive(down)
            }
            return Unmanaged.passUnretained(event)

        case .keyDown:
            if let handler = ShortcutCapture.handler,
               handler(UInt16(event.getIntegerValueField(.keyboardEventKeycode)), event.flags) {
                swallowKeyUp = true
                return nil
            }
            // Holding the key and typing another one (⌘C with Right ⌘, say) is a normal shortcut:
            // put the pad away. Keys Glyde presses itself are marked and don't count.
            if engine.state.active, event.getIntegerValueField(.eventSourceUserData) != KeyCombo.marker {
                NSLog("Glyde: pad off (another key pressed: %lld)", event.getIntegerValueField(.keyboardEventKeycode))
                engine.setActive(false)
            }
            return Unmanaged.passUnretained(event)

        case .keyUp:
            if swallowKeyUp {
                swallowKeyUp = false
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .mouseMoved, .leftMouseDragged:
            return engine.blocksPointer ? nil : Unmanaged.passUnretained(event)

        case .leftMouseDown, .rightMouseDown:
            if engine.blocksClicks {
                swallowedDowns.insert(type.rawValue)
                return nil
            }
            swallowedDowns.remove(type.rawValue)   // forget a stale one whose up never came
            if engine.state.active {
                // A click in the middle of the pad is a plain click, not ⌘-click.
                event.flags.remove(engine.store.general.holdKey.modifierFlag)
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseUp, .rightMouseUp:
            let down: CGEventType = type == .leftMouseUp ? .leftMouseDown : .rightMouseDown
            if swallowedDowns.remove(down.rawValue) != nil { return nil }
            if engine.state.active {
                // A click in the middle of the pad is a plain click, not ⌘-click.
                event.flags.remove(engine.store.general.holdKey.modifierFlag)
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }
}
