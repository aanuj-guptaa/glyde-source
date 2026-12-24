import AppKit

/// The key you hold to turn the trackpad into the pad.
enum HoldKey: String, Codable, CaseIterable, Identifiable {
    case rightCommand, leftCommand
    case rightOption, leftOption
    case rightControl, leftControl
    case rightShift, leftShift
    case fn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rightCommand: return "Right ⌘ Command"
        case .leftCommand: return "Left ⌘ Command"
        case .rightOption: return "Right ⌥ Option"
        case .leftOption: return "Left ⌥ Option"
        case .rightControl: return "Right ⌃ Control"
        case .leftControl: return "Left ⌃ Control"
        case .rightShift: return "Right ⇧ Shift"
        case .leftShift: return "Left ⇧ Shift"
        case .fn: return "fn / 🌐 Globe"
        }
    }

    var shortTitle: String {
        switch self {
        case .rightCommand: return "Right ⌘"
        case .leftCommand: return "Left ⌘"
        case .rightOption: return "Right ⌥"
        case .leftOption: return "Left ⌥"
        case .rightControl: return "Right ⌃"
        case .leftControl: return "Left ⌃"
        case .rightShift: return "Right ⇧"
        case .leftShift: return "Left ⇧"
        case .fn: return "fn"
        }
    }

    /// Virtual key code reported in flagsChanged events.
    var keyCode: Int64 {
        switch self {
        case .rightCommand: return 54
        case .leftCommand: return 55
        case .rightOption: return 61
        case .leftOption: return 58
        case .rightControl: return 62
        case .leftControl: return 59
        case .rightShift: return 60
        case .leftShift: return 56
        case .fn: return 63
        }
    }

    /// Whether this exact key (left or right) is down, from an event's flags.
    func isDown(in flags: CGEventFlags) -> Bool {
        let raw = flags.rawValue
        switch self {
        case .rightCommand: return raw & 0x10 != 0     // NX_DEVICERCMDKEYMASK
        case .leftCommand: return raw & 0x08 != 0      // NX_DEVICELCMDKEYMASK
        case .rightOption: return raw & 0x40 != 0      // NX_DEVICERALTKEYMASK
        case .leftOption: return raw & 0x20 != 0       // NX_DEVICELALTKEYMASK
        case .rightControl: return raw & 0x2000 != 0   // NX_DEVICERCTLKEYMASK
        case .leftControl: return raw & 0x01 != 0      // NX_DEVICELCTLKEYMASK
        case .rightShift: return raw & 0x04 != 0       // NX_DEVICERSHIFTKEYMASK
        case .leftShift: return raw & 0x02 != 0        // NX_DEVICELSHIFTKEYMASK
        case .fn: return flags.contains(.maskSecondaryFn)
        }
    }

    /// The modifier flag to strip from a plain click in the middle of the pad.
    var modifierFlag: CGEventFlags {
        switch self {
        case .rightCommand, .leftCommand: return .maskCommand
        case .rightOption, .leftOption: return .maskAlternate
        case .rightControl, .leftControl: return .maskControl
        case .rightShift, .leftShift: return .maskShift
        case .fn: return .maskSecondaryFn
        }
    }
}

/// Where the picture of the pad appears while you hold the key.
enum IndicatorPlacement: String, Codable, CaseIterable, Identifiable {
    case bottom, pointer, hidden
    var id: String { rawValue }

    var title: String {
        switch self {
        case .bottom: return "Bottom of the screen"
        case .pointer: return "Next to the pointer"
        case .hidden: return "Don't show"
        }
    }
}

struct GeneralSettings: Codable, Equatable {
    var holdKey: HoldKey = .rightCommand
    var sliderSpeed: Float = 1.3
    var haptics = true
    var indicator: IndicatorPlacement = .bottom

    init() {}

    // Settings missing from an older file keep their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GeneralSettings()
        holdKey = (try? c.decode(HoldKey.self, forKey: .holdKey)) ?? d.holdKey
        sliderSpeed = (try? c.decode(Float.self, forKey: .sliderSpeed)) ?? d.sliderSpeed
        haptics = (try? c.decode(Bool.self, forKey: .haptics)) ?? d.haptics
        indicator = (try? c.decode(IndicatorPlacement.self, forKey: .indicator)) ?? d.indicator
    }
}
