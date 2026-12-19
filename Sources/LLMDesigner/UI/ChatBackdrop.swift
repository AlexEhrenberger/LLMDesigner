import AppKit
import SwiftUI

/// A coloured chat's background: soft light in the chat's colour that wanders slowly behind the messages, like the
/// violet on the start page. Core Animation moves it in the render server, so the app computes nothing per frame and
/// long chats scroll and stream as before. With "Bewegung reduzieren" it stands still.
struct ChatBackdrop: NSViewRepresentable {
    let color: FolderColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> ChatBackdropView { ChatBackdropView(color: color) }

    func updateNSView(_ view: ChatBackdropView, context: Context) {
        view.color = color
        view.isStill = reduceMotion
    }
}

final class ChatBackdropView: NSView {
    var color: FolderColor {
        didSet { if color != oldValue { applyColors(fading: true) } }
    }
    var isStill = false {
        didSet { if isStill != oldValue { drift() } }
    }

    /// One patch of light: where it rests and how far it wanders (shares of the view), how many seconds it takes from one
    /// side to the other, its radius as a share of the longer side. The times share no divisor, so the picture never
    /// visibly repeats.
    private struct Glow {
        let shade: FolderColor.Glow
        let center: CGPoint
        let sway: CGSize
        let seconds: (x: Double, y: Double, size: Double)
        let radius: CGFloat
    }

    private static let glows: [Glow] = [
        Glow(shade: .deep, center: CGPoint(x: 0.16, y: 0.88), sway: CGSize(width: 0.16, height: 0.12), seconds: (17, 13, 19), radius: 0.74),
        Glow(shade: .bright, center: CGPoint(x: 0.84, y: 0.64), sway: CGSize(width: 0.14, height: 0.20), seconds: (14, 19, 11), radius: 0.60),
        Glow(shade: .neighbour, center: CGPoint(x: 0.48, y: 0.10), sway: CGSize(width: 0.24, height: 0.10), seconds: (21, 16, 13), radius: 0.66),
    ]

    private let patches = glows.map { _ in CAGradientLayer() }

    init(color: FolderColor) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        for patch in patches {
            patch.type = .radial
            patch.startPoint = CGPoint(x: 0.5, y: 0.5)
            patch.endPoint = CGPoint(x: 1, y: 1)
            layer?.addSublayer(patch)
        }
        applyColors(fading: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Only a backdrop: clicks go to the views above, dragging the window to the bar behind the buttons.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors(fading: false)
    }

    override func layout() {
        super.layout()
        let longer = max(bounds.width, bounds.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (patch, glow) in zip(patches, Self.glows) {
            patch.bounds = CGRect(x: 0, y: 0, width: longer * glow.radius * 2, height: longer * glow.radius * 2)
            patch.position = CGPoint(x: bounds.width * glow.center.x, y: bounds.height * glow.center.y)
        }
        CATransaction.commit()
        drift()
    }

    private func applyColors(fading: Bool) {
        let isLight = Theme.isLight(effectiveAppearance)
        CATransaction.begin()
        CATransaction.setDisableActions(!fading)
        CATransaction.setAnimationDuration(0.6)
        for (patch, glow) in zip(patches, Self.glows) {
            let shade = color.glow(glow.shade, isLight: isLight)
            patch.colors = [shade.cgColor, shade.withAlphaComponent(0).cgColor]
        }
        CATransaction.commit()
    }

    private func drift() {
        for (patch, glow) in zip(patches, Self.glows) {
            guard !isStill, bounds.width > 0 else {
                patch.removeAllAnimations()
                continue
            }
            let x = bounds.width * glow.center.x, dx = bounds.width * glow.sway.width
            let y = bounds.height * glow.center.y, dy = bounds.height * glow.sway.height
            patch.add(Self.swing("position.x", from: x - dx, to: x + dx, seconds: glow.seconds.x), forKey: "x")
            patch.add(Self.swing("position.y", from: y + dy, to: y - dy, seconds: glow.seconds.y), forKey: "y")
            patch.add(Self.swing("transform.scale", from: 0.9, to: 1.12, seconds: glow.seconds.size), forKey: "size")
        }
    }

    private static func swing(_ keyPath: String, from: CGFloat, to: CGFloat, seconds: Double) -> CABasicAnimation {
        let swing = CABasicAnimation(keyPath: keyPath)
        swing.fromValue = from
        swing.toValue = to
        swing.duration = seconds
        swing.autoreverses = true
        swing.repeatCount = .infinity
        swing.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        // Counted from a fixed moment long ago: added again with a new size, the light goes on where it was.
        swing.beginTime = 1
        swing.isRemovedOnCompletion = false
        return swing
    }
}

extension FolderColor {
    /// The shades a chat's background mixes: the colour itself, a deeper one and its neighbour on the colour wheel.
    enum Glow { case deep, bright, neighbour }

    /// Translucent, so the window's glass still shows and text stays readable: stronger in the dark design, paler in the
    /// light one, like the start page's violet.
    func glow(_ glow: Glow, isLight: Bool) -> NSColor {
        let base = NSColor(hex: hex).usingColorSpace(.sRGB) ?? NSColor(hex: hex)
        let hue = base.hueComponent, saturation = base.saturationComponent, brightness = base.brightnessComponent
        func shade(_ turn: CGFloat, _ saturation: CGFloat, _ brightness: CGFloat, _ alpha: CGFloat) -> NSColor {
            NSColor(colorSpace: .sRGB, hue: (hue + turn + 1).truncatingRemainder(dividingBy: 1), saturation: min(saturation, 1), brightness: min(brightness, 1), alpha: alpha)
        }
        switch glow {
        case .deep: return shade(-0.02, saturation * 1.3, brightness * (isLight ? 0.95 : 0.82), isLight ? 0.21 : 0.27)
        case .bright: return shade(0, saturation, brightness, isLight ? 0.20 : 0.18)
        case .neighbour: return shade(0.045, saturation, brightness, isLight ? 0.19 : 0.15)
        }
    }
}

/// The palette at the top of a chat: gives it a colour, or takes it away.
struct ChatColorMenu: View {
    @Environment(AppModel.self) private var app
    @State private var hovering = false

    var body: some View {
        let current = app.activeChatColor
        Menu {
            Section("Hintergrund dieses Chats") {
                ForEach(FolderColor.allCases, id: \.self) { color in
                    Toggle(isOn: choice(color)) {
                        Label { Text(color.name) } icon: { Image(nsImage: color.swatch) }
                    }
                }
            }
            Divider()
            Toggle("Keine Farbe", isOn: choice(nil))
        } label: {
            Image(systemName: current == nil ? "paintpalette" : "paintpalette.fill")
                .font(.system(size: 13))
                .foregroundStyle(current?.color ?? (hovering ? Theme.textPrimary : Theme.textSecondary))
                .frame(width: Theme.titleBarControlSize, height: Theme.titleBarControlSize)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Theme.hover : .clear))
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .help(current.map { "Hintergrundfarbe des Chats: \($0.name)" } ?? "Hintergrund des Chats einfärben")
        .accessibilityLabel("Hintergrundfarbe des Chats")
    }

    private func choice(_ color: FolderColor?) -> Binding<Bool> {
        Binding(get: { app.activeChatColor == color }, set: { _ in app.setChatColor(color) })
    }
}
