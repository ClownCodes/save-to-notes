// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SaveToNotes",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SaveToNotesKit", targets: ["SaveToNotesKit"]),
        .executable(name: "SaveToNotes", targets: ["SaveToNotes"]),
        .executable(name: "SaveToNotesTests", targets: ["SaveToNotesTests"])
    ],
    targets: [
        .target(
            name: "SaveToNotesKit",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("PDFKit")
            ]
        ),
        .executableTarget(
            name: "SaveToNotes",
            dependencies: ["SaveToNotesKit"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("PDFKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreMedia")
            ]
        ),
        .executableTarget(
            name: "SaveToNotesTests",
            dependencies: ["SaveToNotesKit"],
            path: "Tests/SaveToNotesKitTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
