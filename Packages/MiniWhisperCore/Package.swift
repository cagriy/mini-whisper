// swift-tools-version: 6.0
import PackageDescription

/// Module dependency edges follow design §5.2: everything flows downwards and
/// nothing depends on MWPipeline or MWMeetingPipeline.
let package = Package(
    name: "MiniWhisperCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MWSupport", targets: ["MWSupport"]),
        .library(name: "MWConfig", targets: ["MWConfig"]),
        .library(name: "MWCorrections", targets: ["MWCorrections"]),
        .library(name: "MWHotkeys", targets: ["MWHotkeys"]),
        .library(name: "MWAudio", targets: ["MWAudio"]),
        .library(name: "MWStreaming", targets: ["MWStreaming"]),
        .library(name: "MWTranscription", targets: ["MWTranscription"]),
        .library(name: "MWUsage", targets: ["MWUsage"]),
        .library(name: "MWHistory", targets: ["MWHistory"]),
        .library(name: "MWProfiles", targets: ["MWProfiles"]),
        .library(name: "MWPaste", targets: ["MWPaste"]),
        .library(name: "MWOverlaySim", targets: ["MWOverlaySim"]),
        .library(name: "MWPipeline", targets: ["MWPipeline"]),
        .library(name: "MWMeetings", targets: ["MWMeetings"]),
        .library(name: "MWMeetingPipeline", targets: ["MWMeetingPipeline"]),
        .library(name: "MWAgentAccess", targets: ["MWAgentAccess"]),
        .library(name: "MWTestCall", targets: ["MWTestCall"]),
        .library(name: "MWVoices", targets: ["MWVoices"]),
        .library(name: "MWNaming", targets: ["MWNaming"]),
        .library(name: "MWStats", targets: ["MWStats"]),
        .library(name: "MWGraph", targets: ["MWGraph"]),
    ],
    targets: [
        .target(name: "MWSupport"),
        .target(name: "MWConfig", dependencies: ["MWSupport", "MWOverlaySim"]),
        .target(name: "MWCorrections", dependencies: ["MWConfig"]),
        .target(name: "MWHotkeys"),
        .target(name: "MWAudio", dependencies: ["MWSupport"]),
        .target(
            name: "MWStreaming",
            dependencies: ["MWAudio", "MWConfig", "MWCorrections", "MWSupport"]
        ),
        .target(name: "MWTranscription", dependencies: ["MWSupport"]),
        .target(name: "MWUsage", dependencies: ["MWConfig", "MWSupport"]),
        .target(name: "MWHistory", dependencies: ["MWSupport"]),
        .target(name: "MWProfiles", dependencies: ["MWConfig", "MWCorrections"]),
        .target(name: "MWPaste", dependencies: ["MWConfig", "MWSupport"]),
        .target(name: "MWOverlaySim"),
        .target(
            name: "MWPipeline",
            dependencies: [
                "MWSupport", "MWConfig", "MWCorrections", "MWHotkeys", "MWAudio",
                "MWStreaming", "MWTranscription", "MWUsage", "MWHistory", "MWProfiles",
                "MWPaste", "MWOverlaySim", "MWStats",
            ]
        ),
        .target(name: "MWMeetings", dependencies: ["MWConfig", "MWSupport"]),
        .target(
            name: "MWMeetingPipeline",
            dependencies: [
                "MWMeetings", "MWStreaming", "MWAudio", "MWConfig", "MWCorrections", "MWUsage",
                "MWTranscription", "MWSupport", "MWTestCall", "MWVoices", "MWNaming", "MWStats",
            ]
        ),
        // Read-only meeting access for the CLI and MCP server: no audio, streaming or pipeline.
        .target(name: "MWAgentAccess", dependencies: ["MWMeetings", "MWGraph", "MWSupport"]),
        .target(name: "MWTestCall", dependencies: ["MWMeetings", "MWConfig", "MWSupport"]),
        .target(name: "MWVoices", dependencies: ["MWMeetings", "MWConfig", "MWSupport"]),
        .target(name: "MWNaming", dependencies: ["MWMeetings", "MWSupport", "MWTranscription"]),
        .target(name: "MWStats", dependencies: ["MWMeetings", "MWUsage", "MWHistory", "MWConfig", "MWSupport"]),
        .target(name: "MWGraph", dependencies: ["MWMeetings", "MWVoices", "MWNaming", "MWSupport"]),
        .target(
            name: "MWTestSupport",
            dependencies: [
                "MWSupport", "MWConfig", "MWCorrections", "MWHotkeys", "MWAudio",
                "MWStreaming", "MWTranscription", "MWUsage", "MWHistory", "MWProfiles",
                "MWPaste", "MWOverlaySim", "MWPipeline", "MWMeetings", "MWVoices", "MWStats",
                "MWGraph",
            ],
            // The WAV fixtures several test targets share, reached through
            // `TestFixtures.wav(_:)`.
            resources: [.copy("Fixtures")]
        ),

        .testTarget(name: "MWSupportTests", dependencies: ["MWSupport", "MWTestSupport"]),
        .testTarget(name: "MWConfigTests", dependencies: ["MWConfig", "MWTestSupport"]),
        .testTarget(name: "MWCorrectionsTests", dependencies: ["MWCorrections", "MWTestSupport"]),
        .testTarget(name: "MWHotkeysTests", dependencies: ["MWHotkeys", "MWTestSupport"]),
        .testTarget(name: "MWAudioTests", dependencies: ["MWAudio", "MWTestSupport"]),
        .testTarget(
            name: "MWStreamingTests",
            dependencies: ["MWStreaming", "MWTestSupport"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "MWTranscriptionTests", dependencies: ["MWTranscription", "MWTestSupport"]),
        .testTarget(name: "MWUsageTests", dependencies: ["MWUsage", "MWTestSupport"]),
        .testTarget(name: "MWHistoryTests", dependencies: ["MWHistory", "MWTestSupport"]),
        .testTarget(name: "MWProfilesTests", dependencies: ["MWProfiles", "MWTestSupport"]),
        .testTarget(name: "MWPasteTests", dependencies: ["MWPaste", "MWTestSupport"]),
        .testTarget(name: "MWOverlaySimTests", dependencies: ["MWOverlaySim", "MWTestSupport"]),
        .testTarget(name: "MWPipelineTests", dependencies: ["MWPipeline", "MWTestSupport"]),
        .testTarget(
            name: "MWMeetingsTests",
            dependencies: ["MWMeetings", "MWTestSupport"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "MWMeetingPipelineTests", dependencies: ["MWMeetingPipeline", "MWTestSupport"]),
        .testTarget(name: "MWAgentAccessTests", dependencies: ["MWAgentAccess", "MWTestSupport"]),
        // MWOverlaySim for `SeededRandom`, the repo's seeded RNG.
        .testTarget(
            name: "MWTestCallTests",
            dependencies: ["MWTestCall", "MWTestSupport", "MWOverlaySim"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "MWVoicesTests", dependencies: ["MWVoices", "MWTestSupport"]),
        .testTarget(name: "MWNamingTests", dependencies: ["MWNaming", "MWTestSupport"]),
        .testTarget(
            name: "MWStatsTests",
            dependencies: ["MWStats", "MWTestSupport"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "MWGraphTests", dependencies: ["MWGraph", "MWTestSupport"]),
    ],
    swiftLanguageModes: [.v6]
)
