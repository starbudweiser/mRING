// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "mRING",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "mRING", targets: ["mRING"])
    ],
    targets: [
        .executableTarget(
            name: "mRING",
            path: "Sources/mRING"
        ),
        .testTarget(
            name: "mRINGTests",
            dependencies: ["mRING"],
            path: "Tests/mRINGTests"
        )
    ]
)
