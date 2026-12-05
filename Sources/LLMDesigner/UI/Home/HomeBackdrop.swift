import SwiftUI

/// The start page's background: soft violet light that drifts slowly over the window's glass, so the page stands out
/// from the studios. Only radial gradients with translucent colours (`Theme.homeGlow…`), so the desktop still shows
/// through and the light and dark design each get their own shade. Stands still when "Bewegung reduzieren" is on.
struct HomeBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One patch of light: where it rests, how far and how slowly it wanders. Periods are long and do not share a
    /// divisor, so the picture never visibly repeats.
    private struct Glow {
        let color: Color
        let center: (x: Double, y: Double)
        let sway: (x: Double, y: Double)
        let period: (x: Double, y: Double)
        let phase: Double
        /// Radius as a share of the longer side.
        let size: Double
        /// How much the radius breathes, as a share of it.
        let breath: Double
    }

    private static let glows: [Glow] = [
        Glow(color: Theme.homeGlowDeep, center: (0.18, 0.12), sway: (0.14, 0.10), period: (37, 29), phase: 0, size: 0.78, breath: 0.08),
        Glow(color: Theme.homeGlowBright, center: (0.82, 0.30), sway: (0.12, 0.16), period: (31, 43), phase: 1.7, size: 0.62, breath: 0.10),
        Glow(color: Theme.homeGlowRose, center: (0.55, 0.88), sway: (0.20, 0.08), period: (47, 34), phase: 3.1, size: 0.70, breath: 0.07),
        Glow(color: Theme.homeGlowDeep, center: (0.92, 0.95), sway: (0.08, 0.10), period: (41, 53), phase: 4.4, size: 0.50, breath: 0.12),
    ]

    var body: some View {
        // 30 frames a second are plenty for light that moves this slowly, and spare the battery.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            GeometryReader { geometry in
                let longer = max(geometry.size.width, geometry.size.height)
                ZStack {
                    ForEach(Self.glows.indices, id: \.self) { index in
                        let glow = Self.glows[index]
                        RadialGradient(
                            colors: [glow.color, glow.color.opacity(0)],
                            center: Self.center(of: glow, at: time),
                            startRadius: 0,
                            endRadius: longer * glow.size * (1 + glow.breath * sin(time * 2 * .pi / glow.period.y + glow.phase * 2))
                        )
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func center(of glow: Glow, at time: Double) -> UnitPoint {
        UnitPoint(
            x: glow.center.x + glow.sway.x * sin(time * 2 * .pi / glow.period.x + glow.phase),
            y: glow.center.y + glow.sway.y * cos(time * 2 * .pi / glow.period.y + glow.phase)
        )
    }
}
