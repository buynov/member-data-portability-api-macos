// swift-tools-version: 6.0
// Run the app with: swift run --build-system native MemberData
// Or build a double-clickable app with: ./scripts/package-app.sh

import PackageDescription

let package = Package(
    name: "MemberData",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MemberData", targets: ["MemberData"])
    ],
    targets: [
        .target(name: "MemberDataCore"),
        .target(
            name: "MemberDataApp",
            dependencies: ["MemberDataCore"],
            path: "Sources/MemberData"
        ),
        .executableTarget(
            name: "MemberData",
            dependencies: ["MemberDataApp"],
            path: "Sources/MemberDataMain"
        ),
        .executableTarget(
            name: "MemberDataChecks",
            dependencies: ["MemberDataCore", "MemberDataApp"]
        ),
    ]
)
