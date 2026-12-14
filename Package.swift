// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CalendarAutopilot",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "CalendarAutopilot", path: "Sources/CalendarAutopilot"),
        .testTarget(name: "CalendarAutopilotTests", dependencies: ["CalendarAutopilot"]),
    ]
)
