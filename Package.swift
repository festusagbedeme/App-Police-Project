// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AppPolice",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "AppPolice", targets: ["AppPolice"])
    ],
    targets: [
        .target(
            name: "PoliceCore",
            path: "Sources/PoliceCore",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "AppPolice",
            dependencies: ["PoliceCore"],
            path: "Sources/AppPolice"
        )
    ]
)
