import AppKit
import Testing
@testable import LLMDesigner

/// The Dock icon: the robot of the app icon, moving while agents work.
@MainActor
@Suite("Dock-Symbol")
struct DockIconTests {
    private func job(paused: Bool = false, orchestrator: Bool = false) -> AIJob {
        let job = AIJob(title: "Test", symbol: "sparkles", isSingleRequest: false)
        job.isPaused = paused
        job.isOrchestrator = orchestrator
        return job
    }

    @Test func withoutAgentsTheBundleIconShows() {
        #expect(DockIcon.pose(for: []) == nil)
    }

    @Test func aWorkingAgentMovesTheRobot() {
        let pose = DockIcon.pose(for: [job(paused: true), job()])
        #expect(pose?.mood == .working)
        #expect(pose?.orchestrator == false)
    }

    @Test func pausedAgentsLeaveItStanding() {
        #expect(DockIcon.pose(for: [job(paused: true), job(paused: true)])?.mood == .paused)
    }

    @Test func anOrchestratorMakesItOrange() {
        #expect(DockIcon.pose(for: [job(), job(orchestrator: true)])?.orchestrator == true)
    }

    @Test func everyPoseDraws() throws {
        for mood in [AppIconArt.Pose.Mood.resting, .working, .paused] {
            let image = try #require(AppIconArt.bitmap(side: 64, pose: .init(mood: mood, frame: 3)))
            #expect(image.pixelsWide == 64)
            // The body is drawn: the middle is opaque, the corner of the canvas is not.
            #expect(image.colorAt(x: 32, y: 32)?.alphaComponent == 1)
            #expect((image.colorAt(x: 0, y: 0)?.alphaComponent ?? 0) < 0.5)
        }
    }
}
