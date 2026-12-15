import SwiftUI

/// The voice chat's avatar: the app's pixel robot (`AgentAvatar`), larger and with more to say. It listens with glowing
/// ears and sound waves, thinks with dots (or a light bulb when clever), moves its mouth with the loudness of the voice,
/// shows how the person's words land (`VoiceEmotion`), works with a prop while an agent acts (`VoiceActivity`) and
/// wears a bow for a female voice and a cap for a male one. The personality shows too: glasses when clever, a raised
/// brow, a smirk and a wink when cheeky, blushing and bowing when humble. Drawn on a grid of 24 × 19, not an image.
struct VoiceAvatar: View {
    enum Base: Equatable {
        case idle, listening, thinking, speaking, muted
    }

    var base: Base
    var emotion: VoiceEmotion?
    var activity: VoiceActivity?
    /// Loudness of the voice now, 0…1: opens the mouth.
    var level: Float = 0
    var gender: VoiceGender = .unknown
    var personality: VoicePersonality = .preset(nil)
    var bowing = false
    /// About twelve a second.
    let frame: Int

    private static func color(_ hex: UInt32) -> Color { Color(nsColor: NSColor(hex: hex)) }
    private static let head = AgentAvatar.violetHead
    private static let shade = AgentAvatar.violetShade
    private static let face = AgentAvatar.face
    private static let eye = AgentAvatar.eye
    private static let pupil = AgentAvatar.pupil
    private static let gold = color(0xF2C14C)
    private static let green = color(0x3FD68F)
    private static let cyan = color(0x5CC8E8)
    private static let pink = color(0xFF6FAE)
    private static let pinkShade = color(0xD9478A)
    private static let blush = color(0xFF8FB1)
    private static let cap = color(0x3B82F6)
    private static let capShade = color(0x2A5DB8)
    private static let paper = color(0xF4F1E8)
    private static let ink = color(0x6F6F7A)
    private static let red = color(0xFF6B6B)
    private static let wood = color(0xE8B67A)

    var body: some View {
        Canvas { context, size in draw(context, size: size) }
            .accessibilityElement()
            .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = ["Avatar \(personality.name)"]
        if let emotion { parts.append(emotion.label) }
        if let activity { parts.append(activity.label) }
        switch base {
        case .listening: parts.append("hört zu")
        case .thinking: parts.append("denkt nach")
        case .speaking: parts.append("spricht")
        case .muted: parts.append("Mikrofon aus")
        case .idle: break
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Drawing

    /// Pixels on the avatar's grid.
    private struct Pen {
        var context: GraphicsContext
        let unit: CGFloat
        let origin: CGPoint
        var dy: CGFloat = 0

        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * unit, y: origin.y + (y + dy) * unit)
        }

        func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(origin: point(x, y), size: CGSize(width: width * unit, height: height * unit))
        }

        func fill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
            context.fill(Path(rect(x, y, width, height)), with: .color(color))
        }

        func oval(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
            context.fill(Path(ellipseIn: rect(x, y, width, height)), with: .color(color))
        }

        func ring(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color, line: CGFloat) {
            context.stroke(Path(ellipseIn: rect(x, y, width, height)), with: .color(color), lineWidth: line * unit)
        }

        func text(_ string: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, _ color: Color, weight: Font.Weight = .heavy) {
            let text = Text(string).font(.system(size: size * unit, weight: weight, design: .rounded)).foregroundColor(color)
            context.draw(text, at: point(x, y))
        }

        /// A small pixel heart with its top left at (x, y), `size` grid units wide.
        func heart(_ x: CGFloat, _ y: CGFloat, size: CGFloat, _ color: Color) {
            let s = size / 2
            fill(x, y, s * 0.9, s * 0.9, color)
            fill(x + s * 1.1, y, s * 0.9, s * 0.9, color)
            fill(x + s * 0.2, y + s * 0.6, s * 1.6, s * 0.7, color)
            fill(x + s * 0.6, y + s * 1.2, s * 0.8, s * 0.5, color)
        }
    }

    private enum Eyes {
        case open(x: CGFloat, y: CGFloat), wide, closed, happy, star, heart, droopy, half, wink
    }

    private func draw(_ context: GraphicsContext, size: CGSize) {
        let unit = min(size.width / 24, size.height / 19)
        let origin = CGPoint(x: (size.width - 24 * unit) / 2, y: (size.height - 19 * unit) / 2)
        let f = Double(frame)
        let hasCap = gender == .male
        let hasBow = gender == .female

        // Bobbing: jumps when excited, bounces when glad, sinks when sad, nods with the voice.
        var bob: CGFloat = switch (emotion, base) {
        case (.excited?, _): -CGFloat(abs(sin(f / 2.2))) * 1.4
        case (.proud?, _), (.happy?, _), (.greeting?, _): -CGFloat(abs(sin(f / 3))) * 0.7
        case (.sad?, _), (.sorry?, _): 0.4
        case (_, .speaking): -CGFloat(level) * 0.4
        case (_, .listening): frame % 20 < 10 ? 0 : -0.2
        case (_, .muted): 0.25
        default: CGFloat(sin(f / 6)) * 0.25
        }
        if bowing { bob += 1 }
        var tilt: Double = switch (emotion, base) {
        case (.curious?, _): sin(f / 7) * 7
        case (.sad?, _): -3
        case (_, .thinking): -5
        default: personality.isCheeky ? 4 : 0
        }
        if bowing { tilt = 0 }

        let still = Pen(context: context, unit: unit, origin: origin)
        var headContext = context
        let centre = still.point(12, 12.5 + bob)
        headContext.translateBy(x: centre.x, y: centre.y)
        headContext.rotate(by: .degrees(tilt))
        headContext.translateBy(x: -centre.x, y: -centre.y)
        let pen = Pen(context: headContext, unit: unit, origin: origin, dy: bob)

        if base == .listening, emotion == nil { drawWaves(still, bob: bob, f: f) }
        if activity == .presenting || activity == .organizing { drawProp(still, f: f) }
        drawHead(pen, f: f, hasCap: hasCap, hasBow: hasBow)
        if let activity, activity != .presenting, activity != .organizing, emotion != .greeting { drawProp(still, f: f) }
        drawEmote(still, f: f)
    }

    private func drawHead(_ pen: Pen, f: Double, hasCap: Bool, hasBow: Bool) {
        // Antenna with its light.
        let light: Color = switch (emotion, base) {
        case (.love?, _): Self.pink
        case (.sad?, _): Self.cyan.opacity(0.5)
        case (.sorry?, _): Self.red
        case (.proud?, _), (.excited?, _): AgentAvatar.glow[(frame / 2) % AgentAvatar.glow.count]
        case (_, .listening): Self.green.opacity(frame % 10 < 5 ? 1 : 0.6)
        case (_, .thinking): AgentAvatar.glow[(frame / 4) % AgentAvatar.glow.count]
        case (_, .speaking): level > 0.3 ? Self.cyan : Self.head
        case (_, .muted): Self.shade
        default: Self.head
        }
        let antennaTop: CGFloat = hasCap ? 5.1 : 5.5
        if base != .idle, base != .muted || emotion != nil {
            pen.oval(10.5, antennaTop - 1, 3, 3, light.opacity(frame % 4 < 2 ? 0.35 : 0.18))
        }
        pen.fill(11.75, antennaTop + 1, 0.5, 8.5 - antennaTop - 1, Self.shade)
        pen.fill(11.5, antennaTop, 1, 1, light)

        // Head with cut corners, ears and a dark face, as the agents' mascot.
        pen.fill(8, 8.5, 8, 1, Self.head)
        pen.fill(7, 9.5, 10, 6, Self.head)
        pen.fill(8, 15.5, 8, 1, Self.head)
        let ear = base == .listening ? Self.green.opacity(frame % 10 < 5 ? 0.95 : 0.65) : Self.shade
        pen.fill(6, 11.5, 1, 2, ear)
        pen.fill(17, 11.5, 1, 2, ear)
        pen.fill(8, 10.5, 8, 4, Self.face)

        if hasCap { drawCap(pen) }
        if hasBow { drawBow(pen) }

        drawEyes(pen, f: f)
        if personality.hasGlasses { drawGlasses(pen) }
        drawBrows(pen)
        if personality.isHumble || emotion == .love || bowing {
            pen.fill(8.2, 13.8, 1.2, 0.5, Self.blush.opacity(0.7))
            pen.fill(14.6, 13.8, 1.2, 0.5, Self.blush.opacity(0.7))
        }
        drawMouth(pen)
    }

    private func drawCap(_ pen: Pen) {
        pen.fill(8, 7.2, 8, 0.7, Self.cap)
        pen.fill(7, 7.8, 10, 1.6, Self.cap)
        pen.fill(11.9, 7.2, 0.2, 2.2, Self.capShade)
        pen.fill(9.1, 8.1, 1.4, 0.7, Self.eye.opacity(0.9))
        // The brim: forward, or to the side on a cheeky avatar.
        if personality.isCheeky {
            pen.fill(15.6, 8.9, 4, 0.6, Self.capShade)
        } else {
            pen.fill(6.2, 9.2, 11.6, 0.55, Self.capShade)
        }
    }

    private func drawBow(_ pen: Pen) {
        pen.fill(14.1, 7.6, 0.6, 2.0, Self.pink)
        pen.fill(14.7, 7.9, 0.7, 1.4, Self.pink)
        pen.fill(16.2, 7.9, 0.7, 1.4, Self.pink)
        pen.fill(16.9, 7.6, 0.6, 2.0, Self.pink)
        pen.fill(15.4, 8.1, 0.8, 1.0, Self.pinkShade)
        pen.fill(15.2, 9.0, 0.35, 0.8, Self.pinkShade)
        pen.fill(16.05, 9.0, 0.35, 0.8, Self.pinkShade)
        pen.fill(14.2, 7.7, 0.3, 0.3, Color.white.opacity(0.6))
    }

    private static let lookAround: [CGFloat] = [0, 0, 0.5, 0.5, 0, 0, -0.5, -0.5]

    private var eyes: (left: Eyes, right: Eyes) {
        if bowing { return (.closed, .closed) }
        switch emotion {
        case .happy?, .proud?, .greeting?: return (.happy, .happy)
        case .excited?: return (.star, .star)
        case .love?: return (.heart, .heart)
        case .sad?: return (.droopy, .droopy)
        case .surprised?: return (.wide, .wide)
        case .sorry?: return (.open(x: 0, y: 0.5), .open(x: 0, y: 0.5))
        case .curious?: return (.open(x: 0.5, y: -0.5), .wide)
        case nil: break
        }
        let blink = frame % 46 < 2
        if blink, base != .muted { return (.closed, .closed) }
        switch base {
        case .thinking: return (.open(x: 0.5, y: -0.5), .open(x: 0.5, y: -0.5))
        case .muted: return (.half, .half)
        case .listening: return (.open(x: 0, y: personality.isHumble ? 0.25 : 0), .open(x: 0, y: personality.isHumble ? 0.25 : 0))
        case .speaking, .idle: break
        }
        // A cheeky avatar winks now and then.
        if personality.isCheeky, frame % 80 < 6, base == .idle { return (.open(x: 0, y: 0), .wink) }
        let look: (CGFloat, CGFloat) = switch activity {
        case .writing?: (0.5, 0.5)
        case .presenting?, .organizing?: (-0.5, 0.2)
        case .searching?: (CGFloat(cos(Double(frame) / 5)) * 0.5, 0.3)
        case .calculating?: (0.5, -0.3)
        case .working?: (0.5, 0.2)
        case nil: base == .speaking ? (0, 0) : (Self.lookAround[(frame / 6) % Self.lookAround.count], personality.isHumble ? 0.25 : 0)
        }
        return (.open(x: look.0, y: look.1), .open(x: look.0, y: look.1))
    }

    private func drawEyes(_ pen: Pen, f: Double) {
        let (left, right) = eyes
        drawEye(pen, left, at: 9, f: f)
        drawEye(pen, right, at: 13, f: f)
    }

    private func drawEye(_ pen: Pen, _ style: Eyes, at x: CGFloat, f: Double) {
        switch style {
        case .open(let lx, let ly):
            pen.fill(x, 11.5, 2, 2, Self.eye)
            pen.fill(x + 0.5 + lx, 12 + ly, 1, 1, Self.pupil)
        case .wide:
            pen.fill(x - 0.25, 11.0, 2.5, 2.6, Self.eye)
            pen.fill(x + 0.62, 11.9, 0.75, 0.75, Self.pupil)
        case .closed:
            pen.fill(x, 12.3, 2, 0.4, Self.eye)
        case .happy:
            pen.fill(x, 12.5, 0.6, 0.6, Self.eye)
            pen.fill(x + 0.5, 11.9, 1.0, 0.6, Self.eye)
            pen.fill(x + 1.4, 12.5, 0.6, 0.6, Self.eye)
        case .star:
            let big = frame % 4 < 2
            pen.fill(x + 0.75, big ? 11.1 : 11.4, 0.5, big ? 2.8 : 2.2, Self.gold)
            pen.fill(big ? x - 0.4 : x - 0.1, 12.25, big ? 2.8 : 2.2, 0.5, Self.gold)
            pen.fill(x + 0.45, 11.95, 1.1, 1.1, Self.gold)
        case .heart:
            let beat: CGFloat = frame % 6 < 3 ? 2.2 : 1.9
            pen.heart(x + 1 - beat / 2, 11.4, size: beat, Self.pink)
        case .droopy:
            pen.fill(x, 12.4, 2, 1.0, Self.eye)
            pen.fill(x + 0.5, 12.7, 1, 0.7, Self.pupil)
        case .half:
            pen.fill(x, 12.3, 2, 0.9, Self.eye)
            pen.fill(x + 0.5, 12.5, 1, 0.6, Self.pupil.opacity(0.7))
        case .wink:
            pen.fill(x, 12.3, 2, 0.35, Self.eye)
            pen.fill(x + 1.6, 12.0, 0.4, 0.35, Self.eye)
        }
    }

    private func drawGlasses(_ pen: Pen) {
        let line: CGFloat = 0.28
        pen.context.stroke(Path(roundedRect: pen.rect(8.55, 11.05, 2.9, 2.9), cornerRadius: pen.unit * 0.5), with: .color(Self.gold), lineWidth: line * pen.unit)
        pen.context.stroke(Path(roundedRect: pen.rect(12.55, 11.05, 2.9, 2.9), cornerRadius: pen.unit * 0.5), with: .color(Self.gold), lineWidth: line * pen.unit)
        pen.fill(11.45, 12.15, 1.1, 0.28, Self.gold)
        // A glint now and then.
        if frame % 50 < 5 {
            pen.fill(8.9 + CGFloat(frame % 50) * 0.3, 11.3, 0.35, 0.35, Color.white.opacity(0.9))
        }
    }

    private func drawBrows(_ pen: Pen) {
        let top: CGFloat = personality.hasGlasses ? 10.55 : 10.85
        switch emotion {
        case .sad?, .sorry?:
            // Inner ends up: worried.
            pen.fill(9, top + 0.3, 1, 0.28, Self.eye.opacity(0.85))
            pen.fill(10, top, 1, 0.28, Self.eye.opacity(0.85))
            pen.fill(13, top, 1, 0.28, Self.eye.opacity(0.85))
            pen.fill(14, top + 0.3, 1, 0.28, Self.eye.opacity(0.85))
        case .surprised?, .curious?:
            pen.fill(9, top - 0.25, 2, 0.28, Self.eye.opacity(0.85))
            pen.fill(13, top - 0.25, 2, 0.28, Self.eye.opacity(0.85))
        default:
            if personality.isCheeky {
                // One brow up, the other level: a cheeky look.
                pen.fill(9, top + 0.15, 2, 0.28, Self.eye.opacity(0.85))
                pen.fill(13, top - (frame % 30 < 15 ? 0.35 : 0.2), 2, 0.28, Self.eye.opacity(0.85))
            } else if personality.isHumble {
                pen.fill(9, top + 0.15, 1, 0.28, Self.eye.opacity(0.6))
                pen.fill(10, top, 1, 0.28, Self.eye.opacity(0.6))
                pen.fill(13, top, 1, 0.28, Self.eye.opacity(0.6))
                pen.fill(14, top + 0.15, 1, 0.28, Self.eye.opacity(0.6))
            }
        }
    }

    private func drawMouth(_ pen: Pen) {
        if base == .speaking, !bowing {
            // The mouth opens with the loudness of the voice.
            let level = CGFloat(min(1, max(0, self.level)))
            let height = 0.3 + level * 1.0
            let width = 2 + level * 0.6
            let top = min(14.45 - height, 13.95 - height / 2)
            pen.fill(12 - width / 2, top, width, height, Self.eye)
            if height > 0.75 {
                pen.fill(12 - width / 2 + 0.3, top + 0.25, width - 0.6, height - 0.5, Self.face.opacity(0.8))
                pen.fill(12 - width / 4, top + height - 0.45, width / 2, 0.2, Self.pink.opacity(0.8))
            }
            return
        }
        switch emotion {
        case .happy?, .proud?, .excited?, .greeting?, .love?:
            pen.fill(10.6, 13.45, 0.5, 0.5, Self.eye)
            pen.fill(11.1, 13.95, 1.8, 0.45, Self.eye)
            pen.fill(12.9, 13.45, 0.5, 0.5, Self.eye)
        case .sad?, .sorry?:
            pen.fill(10.8, 14.1, 0.5, 0.35, Self.eye)
            pen.fill(11.3, 13.75, 1.4, 0.35, Self.eye)
            pen.fill(12.7, 14.1, 0.5, 0.35, Self.eye)
        case .surprised?:
            pen.ring(11.4, 13.3, 1.2, 1.1, Self.eye, line: 0.28)
        case .curious?:
            pen.fill(11.6, 13.75, 0.8, 0.6, Self.eye)
        case nil:
            if base == .thinking {
                pen.fill(12, 13.95, 1.3, 0.3, Self.eye)
            } else if personality.isCheeky {
                pen.fill(11.2, 13.95, 1.5, 0.32, Self.eye)
                pen.fill(12.6, 13.7, 0.5, 0.32, Self.eye)
            } else if personality.isHumble {
                pen.fill(11.3, 13.95, 1.4, 0.3, Self.eye)
                pen.fill(10.9, 13.75, 0.45, 0.3, Self.eye)
                pen.fill(12.65, 13.75, 0.45, 0.3, Self.eye)
            } else {
                pen.fill(11, 13.95, 2, 0.3, Self.eye)
            }
        }
    }

    // MARK: Around the head

    private func drawWaves(_ pen: Pen, bob: CGFloat, f: Double) {
        for index in 0..<2 {
            let phase = CGFloat((f / 10).truncatingRemainder(dividingBy: 1))
            let radius = (1.0 + CGFloat(index) * 0.9 + phase * 0.6) * pen.unit
            let opacity = Double(1 - phase) * (index == 0 ? 0.9 : 0.55)
            for (centre, start) in [(pen.point(18.3, 12.5 + bob), -45.0), (pen.point(5.7, 12.5 + bob), 135.0)] {
                var arc = Path()
                arc.addArc(center: centre, radius: radius, startAngle: .degrees(start), endAngle: .degrees(start + 90), clockwise: false)
                pen.context.stroke(arc, with: .color(Self.green.opacity(opacity)), style: StrokeStyle(lineWidth: pen.unit * 0.3, lineCap: .round))
            }
        }
    }

    private func drawProp(_ pen: Pen, f: Double) {
        switch activity {
        case .writing?:
            // A sheet in Writer Studio filling line by line, the pencil running along.
            pen.fill(18.5, 12.9, 4.6, 5.6, Color.black.opacity(0.35))
            pen.fill(18.3, 12.6, 4.6, 5.6, Self.paper)
            let lines = (frame / 8) % 5 + 1
            let progress = CGFloat(frame % 8) / 8 * 3.4
            for line in 0..<lines {
                pen.fill(18.9, 13.4 + CGFloat(line) * 0.95, line == lines - 1 ? max(0.3, progress) : 3.4, 0.3, Self.ink)
            }
            var pencil = pen.context
            let tip = pen.point(18.9 + progress, 13.5 + CGFloat(lines - 1) * 0.95)
            pencil.translateBy(x: tip.x, y: tip.y)
            pencil.rotate(by: .degrees(-50))
            let u = pen.unit
            pencil.fill(Path(CGRect(x: 0, y: -0.3 * u, width: 0.6 * u, height: 0.6 * u)), with: .color(Self.pupil))
            pencil.fill(Path(CGRect(x: 0.6 * u, y: -0.3 * u, width: 0.5 * u, height: 0.6 * u)), with: .color(Self.wood))
            pencil.fill(Path(CGRect(x: 1.1 * u, y: -0.3 * u, width: 2.3 * u, height: 0.6 * u)), with: .color(Self.gold))
            pencil.fill(Path(CGRect(x: 3.4 * u, y: -0.3 * u, width: 0.6 * u, height: 0.6 * u)), with: .color(Self.blush))
        case .presenting?:
            // A slide on an easel, its bars growing.
            pen.fill(1.4, 12.4, 0.3, 3.2, Self.wood)
            pen.fill(4.5, 12.4, 0.3, 3.2, Self.wood)
            pen.fill(0.6, 8.8, 5, 3.7, Self.paper)
            pen.fill(1.0, 9.2, 2.4, 0.4, Self.ink)
            let grow = CGFloat(frame % 24) / 24
            for (index, height) in [1.0, 1.7, 1.3].enumerated() {
                let bar = min(height, grow * 2.4)
                pen.fill(1.2 + CGFloat(index) * 1.3, 12.1 - bar, 0.9, bar, AgentAvatar.glow[index])
            }
        case .searching?:
            // A magnifying glass going round.
            let angle = f / 5
            let x = 19.6 + CGFloat(cos(angle)) * 0.9
            let y = 13.6 + CGFloat(sin(angle)) * 0.9
            pen.oval(x - 1.2, y - 1.2, 2.4, 2.4, Self.cyan.opacity(0.25))
            pen.ring(x - 1.2, y - 1.2, 2.4, 2.4, Self.eye, line: 0.35)
            var handle = pen.context
            let start = pen.point(x + 0.85, y + 0.85)
            handle.translateBy(x: start.x, y: start.y)
            handle.rotate(by: .degrees(45))
            handle.fill(Path(CGRect(x: 0, y: -0.25 * pen.unit, width: 1.8 * pen.unit, height: 0.5 * pen.unit)), with: .color(Self.wood))
        case .calculating?:
            // Digits rising beside the head.
            let signs = ["1", "+", "7", "=", "3", "%", "9", "×"]
            for index in 0..<3 {
                let rise = CGFloat((f * 0.12 + Double(index) * 2).truncatingRemainder(dividingBy: 6))
                pen.text(signs[(frame / 6 + index) % signs.count], 19.4 + CGFloat(index) * 1.4, 17.5 - rise, size: 1.7,
                         Self.green.opacity(Double(1 - rise / 6)), weight: .bold)
            }
        case .organizing?:
            // A calendar sheet turning its days.
            pen.fill(0.8, 10.5, 4.2, 4.6, Self.paper)
            pen.fill(0.8, 10.5, 4.2, 1.1, Self.red)
            pen.fill(1.6, 10.1, 0.3, 0.8, Self.ink)
            pen.fill(3.9, 10.1, 0.3, 0.8, Self.ink)
            pen.text("\((frame / 10) % 28 + 1)", 2.9, 13.3, size: 1.9, Self.pupil, weight: .bold)
        case .working?:
            // Gears turning.
            for (x, y, size, speed) in [(20.0, 14.6, 3.2, 1.0), (21.9, 12.0, 1.9, -1.6)] as [(CGFloat, CGFloat, CGFloat, Double)] {
                var gear = pen.context
                let centre = pen.point(x, y)
                gear.translateBy(x: centre.x, y: centre.y)
                gear.rotate(by: .degrees(f * 9 * speed))
                var symbol = gear.resolve(Image(systemName: "gearshape.fill"))
                symbol.shading = .color(Self.eye.opacity(0.75))
                gear.draw(symbol, in: CGRect(x: -size / 2 * pen.unit, y: -size / 2 * pen.unit, width: size * pen.unit, height: size * pen.unit))
            }
        case nil:
            break
        }
    }

    private func drawEmote(_ pen: Pen, f: Double) {
        let hover: CGFloat = frame % 16 < 8 ? 0 : -0.35
        switch emotion {
        case .curious?:
            pen.text("?", 17.6, 3.6 + hover, size: 3.6, Self.gold)
        case .surprised?:
            pen.text("!", 17.4, 3.6 + hover, size: 3.6, Self.gold)
        case .love?:
            for (index, x) in [CGFloat(16.6), 6.0].enumerated() {
                let rise = CGFloat((f / 14 + Double(index) * 0.5).truncatingRemainder(dividingBy: 1))
                pen.heart(x, 5.5 - rise * 4.5, size: 1.4, Self.pink.opacity(Double(1 - rise)))
            }
        case .excited?:
            for (index, spot) in [(4.5, 4.5), (19.0, 3.5), (3.0, 10.0), (20.5, 9.0)].enumerated() where (frame / 3 + index) % 2 == 0 {
                pen.text("✦", CGFloat(spot.0), CGFloat(spot.1), size: 1.6, AgentAvatar.glow[index % AgentAvatar.glow.count])
            }
        case .proud?:
            // Confetti.
            for index in 0..<14 {
                let x = CGFloat((index * 37) % 23) + 0.5
                let y = CGFloat((f * 0.35 + Double(index * 13)).truncatingRemainder(dividingBy: 19))
                pen.fill(x, y, 0.45, 0.45, AgentAvatar.glow[index % AgentAvatar.glow.count])
            }
        case .sad?:
            // A small rain cloud.
            pen.oval(14.3, 1.5, 2.2, 1.6, Self.ink)
            pen.oval(15.6, 1.0, 2.4, 2.0, Self.ink)
            pen.oval(17.0, 1.6, 2.0, 1.5, Self.ink)
            for index in 0..<3 {
                let drop = CGFloat((f / 4 + Double(index) * 0.33).truncatingRemainder(dividingBy: 1))
                pen.fill(15.2 + CGFloat(index) * 1.2, 3.2 + drop * 2.5, 0.25, 0.5, Self.cyan.opacity(Double(1 - drop)))
            }
        case .sorry?:
            let slide = CGFloat((f / 16).truncatingRemainder(dividingBy: 1))
            pen.oval(17.7, 9.2 + slide * 1.5, 0.7, 1.0, Self.cyan.opacity(0.85))
        case .greeting?:
            // A waving hand.
            var hand = pen.context
            let wrist = pen.point(19.8, 13)
            hand.translateBy(x: wrist.x, y: wrist.y)
            hand.rotate(by: .degrees(sin(f / 1.6) * 22))
            let u = pen.unit
            for rect in [CGRect(x: -0.9, y: -2.4, width: 1.8, height: 1.6), CGRect(x: -0.9, y: -3.4, width: 0.35, height: 1.1),
                         CGRect(x: -0.4, y: -3.7, width: 0.35, height: 1.4), CGRect(x: 0.1, y: -3.6, width: 0.35, height: 1.3),
                         CGRect(x: 0.55, y: -3.3, width: 0.35, height: 1.0), CGRect(x: -1.4, y: -2.0, width: 0.6, height: 0.35),
                         CGRect(x: -0.35, y: -0.8, width: 0.7, height: 0.9)] {
                hand.fill(Path(CGRect(x: rect.minX * u, y: rect.minY * u, width: rect.width * u, height: rect.height * u)), with: .color(Self.head))
            }
        case .happy?:
            if frame % 6 < 3 { pen.text("✦", 18.2, 4.2, size: 1.5, Self.gold) }
        case nil:
            if base == .thinking {
                if personality.hasGlasses {
                    // A clever avatar gets an idea.
                    let on = frame % 8 < 5
                    pen.oval(16.6, 1.2, 2.4, 2.4, Self.gold.opacity(on ? 1 : 0.45))
                    if on { pen.oval(16.0, 0.6, 3.6, 3.6, Self.gold.opacity(0.2)) }
                    pen.fill(17.3, 3.5, 1.0, 0.8, Self.ink)
                } else {
                    for index in 0..<3 where (frame / 4) % 4 > index {
                        pen.oval(14.2 + CGFloat(index) * 1.5, 3.4 - CGFloat(index) * 0.5, 0.9, 0.9, Self.eye.opacity(0.85))
                    }
                }
            }
        }
    }
}
