// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Vellum",
    platforms: [.macOS("15.0")],
    targets: [
        .executableTarget(
            name: "Vellum",
            path: "Sources/Vellum"
        )
    ]
)
