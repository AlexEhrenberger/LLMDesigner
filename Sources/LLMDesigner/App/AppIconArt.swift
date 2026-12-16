import AppKit

/// The app icon: the agents' pixel robot (`AgentAvatar`) on the dark icon body. One drawing serves both the icon in
/// the bundle (`scripts/make-icon.swift` compiles this file alone and renders it at 1024 px) and the Dock while agents
/// work (`DockIcon`), so the animated Dock icon starts and ends exactly on the static one. Only AppKit, nothing of the
/// app, because the script builds it without the rest.
enum AppIconArt {
    struct Pose: Equatable {
        enum Mood: Equatable {
            /// The bundle icon: awake and friendly, the antenna lit in violet.
            case resting
            /// Agents at work: the antenna light runs through the colours, the eyes look about, the mouth talks.
            case working
            /// Every agent paused: amber light, heavy eyes.
            case paused
        }

        var mood: Mood = .resting
        /// The animation's step, about eight a second.
        var frame = 0
        /// An orchestrator works: orange instead of violet, as the mascot in the terminal.
        var orchestrator = false
    }

    static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    // The mascot's colours (see `AgentAvatar`).
    private static let violetHead: UInt32 = 0xA996FF
    private static let violetShade: UInt32 = 0x7C69D6
    private static let orangeHead: UInt32 = 0xFF9A3C
    private static let orangeShade: UInt32 = 0xD06F1E
    private static let face: UInt32 = 0x17142A
    private static let eye: UInt32 = 0xEDEDF5
    private static let pupil: UInt32 = 0x0B0B0E
    private static let amber: UInt32 = 0xF2C14C
    private static let glow: [UInt32] = [0xA996FF, 0x5CC8E8, 0x3FD68F, 0xF2C14C]

    /// A square picture `side` pixels wide.
    static func bitmap(side: Int, pose: Pose = Pose()) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let context = graphics.cgContext
        // Drawn on a 1024 grid with y going down, as the mascot's pixels are noted.
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: CGFloat(side) / 1024, y: -CGFloat(side) / 1024)
        drawBody(context)
        drawRobot(context, pose: pose)
        context.flush()
        return rep
    }

    static func image(side: Int, pose: Pose = Pose()) -> NSImage? {
        guard let rep = bitmap(side: side, pose: pose) else { return nil }
        let image = NSImage(size: NSSize(width: side, height: side))
        image.addRepresentation(rep)
        return image
    }

    // MARK: Body

    /// macOS icon grid: an 824 px body centered in the 1024 canvas.
    private static let body = CGRect(x: 100, y: 100, width: 824, height: 824)

    private static func drawBody(_ context: CGContext) {
        let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!

        context.saveGState()
        // Shadow offsets are in device space, where y goes up whatever the CTM says.
        context.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: color(0x000000, 0.45))
        context.addPath(shape)
        context.setFillColor(color(0x0A0A0C))
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(shape)
        context.clip()
        let dark = CGGradient(colorsSpace: space, colors: [color(0x221D3A), color(0x0B0B0E)] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(dark, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
        // Soft violet glow behind the robot.
        let halo = CGGradient(colorsSpace: space, colors: [color(0x8B76FF, 0.38), color(0x8B76FF, 0)] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(halo, startCenter: CGPoint(x: 512, y: 540), startRadius: 0,
                                   endCenter: CGPoint(x: 512, y: 540), endRadius: 400, options: [])
        context.restoreGState()

        context.addPath(shape)
        context.setStrokeColor(color(0xFFFFFF, 0.09))
        context.setLineWidth(4)
        context.strokePath()
    }

    // MARK: Robot

    /// Pixels of the mascot's 14 × 12 grid.
    private struct Pen {
        let context: CGContext
        static let unit: CGFloat = 52
        static let origin = CGPoint(x: 512 - 7 * unit, y: 548 - 6.5 * unit)
        var dy: CGFloat = 0

        func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: Self.origin.x + x * Self.unit, y: Self.origin.y + (y + dy) * Self.unit,
                   width: width * Self.unit, height: height * Self.unit)
        }

        func fill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ hex: UInt32, _ alpha: CGFloat = 1) {
            context.setFillColor(AppIconArt.color(hex, alpha))
            context.fill(rect(x, y, width, height))
        }

        func oval(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ hex: UInt32, _ alpha: CGFloat) {
            context.setFillColor(AppIconArt.color(hex, alpha))
            context.fillEllipse(in: rect(x, y, width, height))
        }
    }

    private static func drawRobot(_ context: CGContext, pose: Pose) {
        let frame = pose.frame
        let head = pose.orchestrator ? orangeHead : violetHead
        let shade = pose.orchestrator ? orangeShade : violetShade
        // Working it bobs quickly; at rest and paused it stands still, so the static icon is one of its frames.
        let bob: CGFloat = pose.mood == .working && frame % 6 >= 3 ? -0.35 : 0
        let pen = Pen(context: context, dy: bob)

        // A shadow on the ground, smaller while it bobs up.
        let ground = Pen(context: context)
        ground.oval(3.2 - bob * 0.6, 12.1, 7.6 + bob * 1.2, 0.7, 0x000000, 0.35)

        // Antenna with its light.
        let light: UInt32 = switch pose.mood {
        case .resting: head
        case .working: glow[(frame / 4) % glow.count]
        case .paused: amber
        }
        let halo: CGFloat = switch pose.mood {
        case .resting: 0.22
        case .working: frame % 4 < 2 ? 0.4 : 0.2
        case .paused: 0.18
        }
        pen.oval(5.25, -0.75, 3.5, 3.5, light, halo)
        pen.fill(6.75, 1.5, 0.5, 2, shade)
        pen.fill(6.5, 0.5, 1, 1, light)

        // Head with cut corners, ears and a dark face.
        pen.fill(3, 3.5, 8, 1, head)
        pen.fill(2, 4.5, 10, 6, head)
        pen.fill(3, 10.5, 8, 1, head)
        pen.fill(1, 6.5, 1, 2, shade)
        pen.fill(12, 6.5, 1, 2, shade)
        // A lighter edge on top gives the flat pixels some volume at icon size.
        pen.fill(3, 3.5, 8, 0.25, 0xFFFFFF, 0.22)
        pen.fill(2, 10.25, 10, 0.25, shade, 0.6)
        pen.fill(3, 5.5, 8, 4, face)

        switch pose.mood {
        case .resting:
            pen.fill(4, 6.5, 2, 2, eye)
            pen.fill(8, 6.5, 2, 2, eye)
            pen.fill(4.5, 7, 1, 1, pupil)
            pen.fill(8.5, 7, 1, 1, pupil)
            // A small smile.
            pen.fill(5.5, 8.5, 0.5, 0.4, eye, 0.9)
            pen.fill(6, 8.8, 2, 0.4, eye, 0.9)
            pen.fill(8, 8.5, 0.5, 0.4, eye, 0.9)
        case .working:
            if frame % 40 < 2 {
                pen.fill(4, 7.25, 2, 0.5, eye)
                pen.fill(8, 7.25, 2, 0.5, eye)
            } else {
                let look: CGFloat = [0, 0, 1, 1, 0, 0, -1, -1][(frame / 5) % 8] * 0.5
                pen.fill(4, 6.5, 2, 2, eye)
                pen.fill(8, 6.5, 2, 2, eye)
                pen.fill(4.5 + look, 7, 1, 1, pupil)
                pen.fill(8.5 + look, 7, 1, 1, pupil)
            }
            // Talking.
            pen.fill(6, 8.75, 2, frame % 4 < 2 ? 0.5 : 0.25, eye, 0.85)
        case .paused:
            pen.fill(4, 7, 2, 1, eye)
            pen.fill(8, 7, 2, 1, eye)
            pen.fill(4, 7, 2, 0.4, pupil, 0.6)
            pen.fill(8, 7, 2, 0.4, pupil, 0.6)
            pen.fill(6, 8.75, 2, 0.25, eye, 0.6)
        }
    }
}
