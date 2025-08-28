// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "EduVPNCommon",
    platforms: [
        .macOS(.v12),
        .iOS(.v15)
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "EduVPNCommon",
            targets: ["EduVPNCommon"]),
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "EduVPNCommon",
            dependencies: ["CEduVPNCommon"],
            sources: ["EduVPNCommon.swift", "Crypto.swift", "InstituteAccessBaseURLs.swift"]),
        .target(
            name: "CEduVPNCommon",
            dependencies: [],
            sources: ["shim.c"],
            publicHeadersPath: ".",
            linkerSettings: [.linkedLibrary("eduvpn_common")]),
    ]
)
