// swift-tools-version: 5.9
import Foundation
import PackageDescription

private let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
private let hasTestsDir = FileManager.default.fileExists(
    atPath: packageDir.appendingPathComponent("Tests/XiaoXiangTingCoreTests").path
)

var packageTargets: [Target] = [
    .target(
        name: "XiaoXiangTingCore",
        dependencies: [],
        path: "Sources/XiaoXiangTingCore",
        linkerSettings: [
            .linkedLibrary("sqlite3")
        ]
    )
]

if hasTestsDir {
    packageTargets.append(
        .testTarget(
            name: "XiaoXiangTingCoreTests",
            dependencies: ["XiaoXiangTingCore"],
            path: "Tests/XiaoXiangTingCoreTests"
        )
    )
}

let package = Package(
    name: "XiaoXiangTingCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "XiaoXiangTingCore",
            targets: ["XiaoXiangTingCore"]
        )
    ],
    dependencies: [],
    targets: packageTargets
)
