// swift-tools-version: 6.4
import CompilerPluginSupport
import PackageDescription

let package = Package(
    name: "AppVersionKit",
    platforms: [.macOS(.v12), .iOS("15.1")],
    products: [
        .library(name: "AppVersionKit", targets: ["AppVersionKit"]),
        .executable(name: "app-availability-check", targets: ["AppAvailabilityCheck"])
    ],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "604.0.0")],
    targets: [
        .target(name: "AppVersionModel"),
        .target(name: "AppVersionRuntime", dependencies: ["AppVersionModel"]),
        .target(name: "AppAvailabilityCheckCore", dependencies: [
            "AppVersionModel",
            .product(name: "SwiftParser", package: "swift-syntax"),
            .product(name: "SwiftSyntax", package: "swift-syntax")
        ]),
        .executableTarget(name: "AppAvailabilityCheck", dependencies: ["AppAvailabilityCheckCore", "AppVersionModel"]),
        .testTarget(name: "AppAvailabilityCheckCoreTests", dependencies: ["AppAvailabilityCheckCore", "AppVersionModel"]),
        .macro(name: "AppVersionMacros", dependencies: [
            "AppVersionModel",
            .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            .product(name: "SwiftIfConfig", package: "swift-syntax"),
            .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
            .product(name: "SwiftParser", package: "swift-syntax")
        ]),
        .target(name: "AppVersionKit", dependencies: ["AppVersionModel", "AppVersionRuntime", "AppVersionMacros"]),
        .testTarget(name: "AppVersionRuntimeTests", dependencies: ["AppVersionKit", "AppVersionRuntime"]),
        .testTarget(name: "AppVersionMacrosTests", dependencies: [
            "AppVersionKit", "AppVersionMacros",
            .product(name: "SwiftSyntaxMacrosTestSupport", package: "swift-syntax")
        ])
    ]
)
