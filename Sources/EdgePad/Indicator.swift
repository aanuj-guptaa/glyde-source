import AppKit
import SwiftUI

/// A small picture of the pad, shown at the bottom of the screen while the hold key is down.
/// On macOS 26 every control is its own piece of Liquid Glass; older systems get frosted material.
final class Indicator {
    private let panel: NSPanel
    private let size = CGSize(width: 330, height: 250)
    private let store: LayoutStore

    init(engine: PadEngine) {
        store = engine.store
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // Above full-screen apps and videos too.
        panel.level = .screenSaver
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        // Follow you to whichever Space is showing, including another app's full-screen Space.
        // (".canJoinAllSpaces" doesn't reliably reach a full-screen Space once the panel has been
        // shown on a normal desktop.)
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let host = NSHostingView(rootView: PadView(state: engine.state))
        host.frame = CGRect(origin: .zero, size: size)
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear
        panel.contentView = host
    }

    func show() {
        let placement = store.general.indicator
        guard placement != .hidden else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        var target: CGPoint
        switch placement {
        case .pointer:
            // Just above the pointer, or below it near the top of the screen; always on screen.
            target = CGPoint(x: mouse.x - size.width / 2, y: mouse.y + 18)
            if target.y + size.height > frame.maxY { target.y = mouse.y - size.height - 18 }
            target.x = min(max(target.x, frame.minX + 8), frame.maxX - size.width - 8)
            target.y = min(max(target.y, frame.minY + 8), frame.maxY - size.height - 8)
        default:
            target = CGPoint(x: frame.midX - size.width / 2, y: frame.minY + 16)
        }
        // Take it off screen first so it reappears on the Space that's showing now.
        if panel.isVisible { panel.orderOut(nil) }
        panel.setFrameOrigin(CGPoint(x: target.x, y: target.y - 12))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrameOrigin(target)
        }
    }

    func hide() {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 0
        }, completionHandler: { [panel] in
            if panel.alphaValue == 0 { panel.orderOut(nil) }
        })
    }
}

// MARK: - Glass helpers

private enum GlassKind { case regular, clear, lit }

private extension View {
    /// Liquid Glass in the given shape on macOS 26; frosted material before that.
    @ViewBuilder
    func glass<S: Shape>(_ kind: GlassKind = .regular, in shape: S) -> some View {
        if #available(macOS 26.0, *) {
            switch kind {
            case .regular: self.glassEffect(.regular, in: shape)
            case .clear: self.glassEffect(.clear, in: shape)
            case .lit: self.glassEffect(.regular.tint(.white.opacity(0.35)), in: shape)
            }
        } else {
            self.background(kind == .lit ? AnyShapeStyle(.thickMaterial) : AnyShapeStyle(.ultraThinMaterial), in: shape)
                .overlay(shape.stroke(.white.opacity(0.18), lineWidth: 0.5))
        }
    }
}

/// Groups glass pieces so they blend into each other when close (macOS 26).
private struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: - Pad picture

struct PadView: View {
    @ObservedObject var state: PadState

    private let sliderWidth: CGFloat = 40
    private let gap: CGFloat = 8

    private var buttons: [ButtonAction] { state.layout.buttons }

    var body: some View {
        GlassGroup(spacing: 12) {
            VStack(spacing: 10) {
                readout
                HStack(spacing: gap) {
                    slider(state.layout.left, value: state.leftValue, lit: state.zone == .left)
                    VStack(spacing: gap) {
                        buttonRow
                        clickArea
                    }
                    slider(state.layout.right, value: state.rightValue, lit: state.zone == .right)
                }
                .frame(height: 150)
                .padding(8)
                .background(PadBase(cornerRadius: 30))
            }
            .padding(14)
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: state.zone)
        .animation(.spring(response: 0.22, dampingFraction: 0.75), value: state.hoveredButton)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: state.pressedButton)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: state.layout)
    }

    @ViewBuilder
    private func slider(_ action: SliderAction?, value: Float, lit: Bool) -> some View {
        if let action, action.isStepper {
            StepPill(symbol: action.symbol(for: value), lit: lit,
                     stepsUp: state.stepsUp, stepsDown: state.stepsDown)
                .frame(width: sliderWidth)
        } else if let action {
            SliderPill(value: value, symbol: action.symbol(for: value), lit: lit)
                .frame(width: sliderWidth)
        } else {
            // Edge turned off: keep the space so the picture still matches the trackpad.
            Color.clear.frame(width: sliderWidth)
        }
    }

    private var buttonRow: some View {
        GeometryReader { geo in
            let count = CGFloat(max(buttons.count, 1))
            let size = min(44, geo.size.width / count - 4)
            HStack(spacing: 0) {
                ForEach(buttons.indices, id: \.self) { i in
                    GlassButton(symbol: buttons[i].symbol, appPath: buttons[i].appPath, size: size,
                                hovered: state.hoveredButton == i,
                                pressed: state.pressedButton == i)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 44)
    }

    // The pill above the pad: what your finger is doing right now.
    private var readout: some View {
        HStack(spacing: 8) {
            Image(systemName: readoutSymbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 18)
                .contentTransition(.symbolEffect(.replace))
            Text(readoutTitle)
                .font(.system(size: 13, weight: .semibold))
                .contentTransition(.interpolate)
            if let value = readoutValue {
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(value)))
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .frame(height: 34)
        .glass(.regular, in: Capsule())
    }

    @ViewBuilder
    private var clickArea: some View {
        if state.layout.drawsShapes {
            DrawArea(stroke: state.stroke, lit: state.zone == .middle, misses: state.shapeMisses,
                     recognized: state.shapeResult != nil && state.shapeResult?.symbol != "questionmark")
        } else {
            plainClickArea
        }
    }

    private var plainClickArea: some View {
        let lit = state.zone == .middle
        return Color.clear
            .overlay(
                Image(systemName: "cursorarrow")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(lit ? 0.95 : 0.55))
                    .shadow(color: .black.opacity(0.4), radius: 3)
                    .frame(width: 34, height: 34)
                    .glass(lit ? .lit : .clear, in: Circle()))
    }

    // MARK: Text and symbols

    private func button(_ index: Int?) -> ButtonAction? {
        guard let index, buttons.indices.contains(index) else { return nil }
        return buttons[index]
    }

    private var readoutTitle: String {
        switch state.zone {
        case .left: return (state.layout.left?.title ?? "") + (state.leftAvailable ? "" : " isn't available on this Mac")
        case .right: return (state.layout.right?.title ?? "") + (state.rightAvailable ? "" : " isn't available on this Mac")
        case .top: return button(state.hoveredButton)?.title ?? "Buttons"
        case .middle: return state.layout.drawsShapes ? "Draw a shape" : "Click"
        case nil:
            if let result = state.shapeResult { return result.title }
            return button(state.pressedButton)?.title ?? state.layout.name
        }
    }

    private var readoutSymbol: String {
        switch state.zone {
        case .left: return state.layout.left?.symbol(for: state.leftValue) ?? "minus"
        case .right: return state.layout.right?.symbol(for: state.rightValue) ?? "minus"
        case .top: return button(state.hoveredButton)?.symbol ?? "hand.tap.fill"
        case .middle: return state.layout.drawsShapes ? "scribble.variable" : "cursorarrow"
        case nil:
            if let result = state.shapeResult { return result.symbol }
            if let pressed = button(state.pressedButton) { return pressed.symbol }
            return state.layout.appBundleID == nil ? "hand.point.up.left.fill" : "app.fill"
        }
    }

    private var readoutValue: Float? {
        switch state.zone {
        case .left:
            guard state.leftAvailable else { return nil }
            return state.layout.left.map { $0.isStepper ? nil : state.leftValue } ?? nil
        case .right:
            guard state.rightAvailable else { return nil }
            return state.layout.right.map { $0.isStepper ? nil : state.rightValue } ?? nil
        default: return nil
        }
    }
}

// MARK: - Parts

/// The middle of the pad when it takes shapes: your stroke, drawn as you go.
private struct DrawArea: View {
    let stroke: [CGPoint]
    let lit: Bool
    let misses: Int
    let recognized: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if stroke.isEmpty {
                    Image(systemName: "scribble.variable")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(lit ? 0.95 : 0.55))
                        .shadow(color: .black.opacity(0.4), radius: 3)
                        .frame(width: 34, height: 34)
                        .glass(lit ? .lit : .clear, in: Circle())
                }
                path(in: geo.size)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .shadow(color: recognized ? .white.opacity(0.9) : .black.opacity(0.35),
                            radius: recognized ? 6 : 2)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .modifier(Shake(amount: CGFloat(misses)))
        .animation(.easeOut(duration: 0.35), value: misses)
        .animation(.easeOut(duration: 0.2), value: recognized)
    }

    /// The stroke, mapped from the middle of the trackpad onto this area.
    private func path(in size: CGSize) -> Path {
        let left = CGFloat(PadEngine.edgeWidth), width = 1 - 2 * left
        let height = 1 - CGFloat(PadEngine.topHeight)
        var path = Path()
        for (i, p) in stroke.enumerated() {
            let x = min(max((p.x - left) / width, 0), 1) * size.width
            let y = (1 - min(max(p.y / height, 0), 1)) * size.height
            i == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
        }
        return path
    }
}

/// A quick side-to-side shake each time `amount` goes up by one.
private struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 6 * sin(amount * .pi * 4), y: 0))
    }
}

/// A vertical glass pill with a bright fill, like the sliders in Control Center.
private struct SliderPill: View {
    let value: Float
    let symbol: String
    let lit: Bool

    var body: some View {
        GeometryReader { g in
            let inset: CGFloat = 4
            let innerWidth = g.size.width - inset * 2
            let innerHeight = g.size.height - inset * 2
            let fill = max(innerWidth, innerHeight * CGFloat(value))
            ZStack(alignment: .bottom) {
                Capsule(style: .continuous)
                    .fill(.white.opacity(lit ? 0.16 : 0.10))
                Capsule(style: .continuous)
                    .fill(LinearGradient(colors: [.white, .white.opacity(0.82)], startPoint: .top, endPoint: .bottom))
                    .frame(width: innerWidth, height: fill)
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .opacity(value > 0.005 ? 1 : 0)
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(value > 0.1 ? Color.black.opacity(0.62) : Color.primary)
                    .frame(width: innerWidth, height: innerWidth)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(inset)
            .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.9), value: value)
        }
        .glass(lit ? .lit : .regular, in: Capsule(style: .continuous))
        .scaleEffect(x: lit ? 1.08 : 1, y: 1)
    }
}

/// A glass pill for scroll, zoom, tabs and undo: arrows that nudge with every step.
private struct StepPill: View {
    let symbol: String
    let lit: Bool
    let stepsUp: Int
    let stepsDown: Int

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "chevron.compact.up")
                .symbolEffect(.bounce.up, value: stepsUp)
                .opacity(lit ? 0.95 : 0.5)
            Spacer(minLength: 0)
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
            Spacer(minLength: 0)
            Image(systemName: "chevron.compact.down")
                .symbolEffect(.bounce.down, value: stepsDown)
                .opacity(lit ? 0.95 : 0.5)
        }
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(.primary)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glass(lit ? .lit : .regular, in: Capsule(style: .continuous))
        .scaleEffect(x: lit ? 1.08 : 1, y: 1)
    }
}

/// A round glass button that brightens under your finger.
private struct GlassButton: View {
    let symbol: String
    var appPath: String?
    var size: CGFloat = 44
    let hovered: Bool
    let pressed: Bool

    var body: some View {
        picture
            .frame(width: size, height: size)
            .glass(hovered || pressed ? .lit : .regular, in: Circle())
            .scaleEffect(pressed ? 0.88 : hovered ? 1.08 : 1)
    }

    @ViewBuilder
    private var picture: some View {
        if let appPath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appPath))
                .resizable()
                .frame(width: size * 0.62, height: size * 0.62)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(hovered || pressed ? .primary : .secondary)
        }
    }
}

// MARK: - Frosted base

/// The translucent slab under the controls: the desktop shows through, blurred.
private struct PadBase: View {
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            BehindWindowBlur(material: .hudWindow)
                .opacity(0.72)
                .clipShape(shape)
            shape.fill(.white.opacity(0.04))
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.08)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
    }
}

/// The system blur of whatever is behind the window.
private struct BehindWindowBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}
