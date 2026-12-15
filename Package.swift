// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CalendarAutopilot",
    platforms: [.macOS(.v13)],
    dependencies: [
        // Silent auto-updates (AutoUpdate.swift). On only in public release builds.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .executableTarget(
            name: "CalendarAutopilot",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/CalendarAutopilot",
            // Sparkle.framework is embedded in Contents/Frameworks by build.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "CalendarAutopilotTests", dependencies: ["CalendarAutopilot"]),
    ]
)
