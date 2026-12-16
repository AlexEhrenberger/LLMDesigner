import AppKit
import Observation

/// The Dock icon comes alive while agents work: the robot of the app icon (`AppIconArt`) bobs, looks about and its
/// antenna light runs through the colours, orange while an orchestrator plans. Paused agents leave it standing with
/// an amber light; with no agent at work the Dock shows the bundle's icon again. It follows the open library's
/// `AIActivity` through observation, so nothing runs while no agent works.
@MainActor
final class DockIcon {
    static let shared = DockIcon()

    /// About eight steps a second, as the mascot in the terminal; the Dock needs no more.
    private static let tick: TimeInterval = 0.12
    /// Large enough for the Dock's magnification, small enough to draw eight times a second.
    private static let side = 256

    private var shown: AppIconArt.Pose?
    private var timer: Timer?
    private var frame = 0

    func start() {
        observe()
    }

    /// What the Dock shows for these agents; nil is the bundle's icon.
    static func pose(for jobs: [AIJob]) -> AppIconArt.Pose? {
        guard !jobs.isEmpty else { return nil }
        let orchestrator = jobs.contains(where: \.isOrchestrator)
        let mood: AppIconArt.Pose.Mood = jobs.allSatisfy(\.isPaused) ? .paused : .working
        return AppIconArt.Pose(mood: mood, orchestrator: orchestrator)
    }

    private func observe() {
        let pose = withObservationTracking {
            // Reading the session's `app` too: another library brings another `AIActivity`.
            Self.pose(for: LibrarySession.shared?.app.aiActivity.jobs ?? [])
        } onChange: {
            Task { @MainActor in DockIcon.shared.observe() }
        }
        show(pose)
    }

    private func show(_ pose: AppIconArt.Pose?) {
        guard pose != shown else { return }
        shown = pose
        timer?.invalidate()
        timer = nil
        guard let pose else {
            // Back to the icon of the bundle.
            NSApp.applicationIconImage = nil
            return
        }
        draw(pose)
        // With "Bewegung reduzieren" the robot stays on its first frame; the light still says that agents work.
        guard pose.mood == .working, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let timer = Timer(timeInterval: Self.tick, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let shown = DockIcon.shared.shown else { return }
                DockIcon.shared.frame += 1
                DockIcon.shared.draw(shown)
            }
        }
        // Common modes: the icon keeps moving while a menu is open or a window is dragged.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func draw(_ pose: AppIconArt.Pose) {
        var pose = pose
        pose.frame = frame
        NSApp.applicationIconImage = AppIconArt.image(side: Self.side, pose: pose)
    }
}
