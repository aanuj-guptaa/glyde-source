import AppKit
import CoreAudio
import AudioToolbox

/// Volume, screen brightness and media keys.
enum SystemControls {
    /// True after Glyde sends a scroll or key event of its own: those carry their own modifier flags,
    /// so macOS's record of which keys are held can't be trusted until a real modifier key changes.
    static var heldKeysMuddled = false


    // MARK: Volume (CoreAudio, default output device)

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }

    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    static func volume() -> Float? {
        guard let device = defaultOutputDevice() else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    static func setVolume(_ newValue: Float) {
        guard let device = defaultOutputDevice() else { return }
        var value = Float32(min(max(newValue, 0), 1))
        AudioObjectSetPropertyData(device, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        setMuted(value == 0, device: device)
    }

    private static func setMuted(_ muted: Bool, device: AudioDeviceID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(device, &address) else { return }
        var flag = UInt32(muted ? 1 : 0)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &flag)
    }

    // MARK: Brightness (built-in display, private DisplayServices framework)

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getBrightnessFn: GetBrightness? = {
        guard let h = displayServices, let s = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(s, to: GetBrightness.self)
    }()
    private static let setBrightnessFn: SetBrightness? = {
        guard let h = displayServices, let s = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(s, to: SetBrightness.self)
    }()

    private static func builtInDisplay() -> CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count = UInt32(0)
        CGGetOnlineDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }) ?? CGMainDisplayID()
    }

    static func brightness() -> Float? {
        guard let get = getBrightnessFn else { return nil }
        var value = Float(0)
        return get(builtInDisplay(), &value) == 0 ? value : nil
    }

    static func setBrightness(_ newValue: Float) {
        _ = setBrightnessFn?(builtInDisplay(), min(max(newValue, 0), 1))
    }

    // MARK: Media keys

    enum MediaKey: Int32 {
        case playPause = 16   // NX_KEYTYPE_PLAY
        case next = 17        // NX_KEYTYPE_NEXT
        case previous = 18    // NX_KEYTYPE_PREVIOUS
    }

    static func press(_ key: MediaKey) {
        pressSystemKey(key.rawValue)
    }

    private static func pressSystemKey(_ code: Int32) {
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((code << 16) | ((down ? 0xa : 0xb) << 8))
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                           timestamp: 0, windowNumber: 0, context: nil,
                                           subtype: 8, data1: data1, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    static func toggleMute() {
        pressSystemKey(7)   // NX_KEYTYPE_MUTE, shows the system volume picture too
    }

    // MARK: Keyboard backlight (private CoreBrightness framework)

    private typealias GetKeyboard = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetKeyboard = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private static let keyboardClient: (client: NSObject, id: UInt64)? = {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        guard let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        let client = type.init()
        let idsSel = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard client.responds(to: idsSel),
              let ids = client.perform(idsSel)?.takeRetainedValue() as? [NSNumber],
              let first = ids.first else { return nil }
        return (client, first.uint64Value)
    }()

    private static func keyboardMethod<T>(_ name: String, as type: T.Type) -> T? {
        guard let kb = keyboardClient,
              let method = class_getInstanceMethod(object_getClass(kb.client), NSSelectorFromString(name)) else { return nil }
        return unsafeBitCast(method_getImplementation(method), to: type)
    }

    static func keyboardBrightness() -> Float? {
        guard let kb = keyboardClient,
              let get = keyboardMethod("brightnessForKeyboard:", as: GetKeyboard.self) else { return nil }
        return get(kb.client, NSSelectorFromString("brightnessForKeyboard:"), kb.id)
    }

    static func setKeyboardBrightness(_ value: Float) {
        guard let kb = keyboardClient,
              let set = keyboardMethod("setBrightness:forKeyboard:", as: SetKeyboard.self) else { return }
        _ = set(kb.client, NSSelectorFromString("setBrightness:forKeyboard:"), min(max(value, 0), 1), kb.id)
    }

    // MARK: Scrolling

    /// Scrolls whatever is under the pointer. Positive moves toward the top of the page.
    static func scroll(pixels: Int32) {
        guard pixels != 0,
              let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                  wheel1: pixels, wheel2: 0, wheel3: 0) else { return }
        event.flags = []   // so the held key doesn't turn the scroll into a zoom
        heldKeysMuddled = true
        event.post(tap: .cghidEventTap)
    }

    /// True when "Natural scrolling" is on (the macOS default).
    static var naturalScrolling: Bool {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["com.apple.swipescrolldirection"] as? Bool ?? true
    }

    // MARK: Screen and windows

    private static let missionControlApp = "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"

    /// No argument: Mission Control. "1": show the desktop. "2": windows of the app in front.
    static func missionControl(_ argument: String? = nil) {
        run(missionControlApp, argument.map { [$0] } ?? [])
    }

    static func lockScreen() {
        typealias Lock = @convention(c) () -> Int32
        if let h = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW),
           let s = dlsym(h, "SACLockScreenImmediate") {
            _ = unsafeBitCast(s, to: Lock.self)()
        } else {
            KeyCombo(keyCode: 12, command: true, control: true).press()   // ⌃⌘Q
        }
    }

    static func sleepDisplay() {
        run("/usr/bin/pmset", ["displaysleepnow"])
    }

    static func runShortcut(_ name: String) {
        guard !name.isEmpty else { return }
        run("/usr/bin/shortcuts", ["run", name])
    }

    /// The names of the person's shortcuts in the Shortcuts app.
    static func shortcutNames() -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["list"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func run(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    // MARK: System keyboard shortcuts

    /// While paused, keys like ⇧⌘4 reach EdgePad instead of taking a screenshot,
    /// so they can be recorded. They come back on their own if EdgePad quits.
    static func pauseSystemShortcuts(_ paused: Bool) {
        typealias Connection = @convention(c) () -> Int32
        typealias SetMode = @convention(c) (Int32, Int32) -> Int32
        guard let h = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let c = dlsym(h, "CGSMainConnectionID"),
              let m = dlsym(h, "CGSSetGlobalHotKeyOperatingMode") else { return }
        let connection = unsafeBitCast(c, to: Connection.self)()
        _ = unsafeBitCast(m, to: SetMode.self)(connection, paused ? 1 : 0)   // 1 = off, 0 = on
    }

    // MARK: Haptics

    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}
