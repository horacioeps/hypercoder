// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Hypercoder",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.2.0")
    ],
    targets: [
        .executableTarget(
            name: "Hypercoder",
            dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")],
            path: "Sources/Hypercoder"
        ),
        .testTarget(name: "HypercoderTests", dependencies: ["Hypercoder"], path: "Tests/HypercoderTests")
    ]
)
