// Renders the 1024×1024 master app icon from Sources/LLMDesigner/App/AppIconArt.swift, the same drawing the Dock
// animates while agents work. Built by build-app.sh:
//   swiftc -parse-as-library scripts/make-icon.swift Sources/LLMDesigner/App/AppIconArt.swift -o make-icon
//   ./make-icon <output.png> [working|paused] [frame]
import AppKit

@main
enum MakeIcon {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count > 1 else { fatalError("Aufruf: make-icon <ausgabe.png> [working|paused] [frame]") }
        var pose = AppIconArt.Pose()
        if arguments.count > 2 { pose.mood = arguments[2] == "paused" ? .paused : .working }
        if arguments.count > 3 { pose.frame = Int(arguments[3]) ?? 0 }
        guard let png = AppIconArt.bitmap(side: 1024, pose: pose)?.representation(using: .png, properties: [:]) else {
            fatalError("PNG-Export fehlgeschlagen")
        }
        try png.write(to: URL(fileURLWithPath: arguments[1]))
    }
}
