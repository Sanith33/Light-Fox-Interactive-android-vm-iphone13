// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-2.0-or-later

import PackageDescription

let package = Package(
    name: "FoxCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "FoxCore",
            targets: ["FoxCore"]
        ),
    ],
    targets: [
        .target(
            name: "FoxCore"
        ),
        .testTarget(
            name: "FoxCoreTests",
            dependencies: ["FoxCore"]
        ),
    ]
)
